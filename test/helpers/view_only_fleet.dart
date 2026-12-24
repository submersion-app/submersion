import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/changeset_log/changeset_codec.dart';
import 'package:submersion/core/services/sync/changeset_log/changeset_writer.dart';
import 'package:submersion/core/services/sync/changeset_log/publish_state_store.dart';
import 'package:submersion/core/services/sync/library_epoch_store.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';

import '../support/fake_cloud_storage_provider.dart';
import 'global_test_defaults.dart';
import 'mock_providers.dart';
import 'test_database.dart';
import 'view_only_database.dart';

/// Switches the mode for this isolate, until the running test ends at most.
void _setViewOnly(bool active) {
  ViewOnlyMode.instance.debugActive = active;
  addTearDown(applyGlobalTestDefaults);
}

/// Devices that share one store, each with its own database (issue #4165).
/// Call [ViewOnlyFleet.close] when done; it closes them all.
class ViewOnlyFleet {
  final store = FakeCloudStorageProvider();
  final _databases = <AppDatabase>[];

  Future<FleetDevice> device() async => _add(await setUpTestDatabase(), false);

  /// With [memory], what the browser remembers between two updates.
  Future<FleetDevice> browser({LibraryEpochStore? memory}) async =>
      _add(await setUpViewOnlyTestDatabase(), true, memory: memory);

  FleetDevice _add(AppDatabase db, bool viewOnly, {LibraryEpochStore? memory}) {
    _databases.add(db);
    return FleetDevice(store, db, viewOnly: viewOnly, memory: memory);
  }

  Future<void> close() async {
    applyGlobalTestDefaults();
    SyncClock.instance.reset();
    for (final db in _databases) {
      await db.close();
    }
    DatabaseService.instance.resetForTesting();
  }
}

class FleetDevice {
  FleetDevice(this.store, this.db, {required this.viewOnly, this.memory});

  final FakeCloudStorageProvider store;
  final AppDatabase db;
  final bool viewOnly;
  final LibraryEpochStore? memory;

  /// Runs [body] as this device, its clock set to [at] when given.
  Future<T> run<T>(Future<T> Function() body, {DateTime? at}) async {
    DatabaseService.instance.setTestDatabase(db);
    SyncClock.instance.reset();
    if (at != null) {
      final node = await SyncRepository().getDeviceId();
      SyncClock.instance.configure(
        nodeId: node,
        now: () => at.millisecondsSinceEpoch,
      );
    }
    _setViewOnly(viewOnly);
    try {
      return await body();
    } finally {
      _setViewOnly(false);
    }
  }

  /// Makes this the running device until another one runs or the fleet
  /// closes, for a test that drives providers.
  void enter() {
    DatabaseService.instance.setTestDatabase(db);
    SyncClock.instance.reset();
    _setViewOnly(viewOnly);
  }

  SyncService get service => SyncService(
    syncRepository: SyncRepository(),
    serializer: SyncDataSerializer(),
    cloudProvider: store,
    epochStore: memory,
  );

  Future<SyncResult> sync() async {
    final writes = store.uploadCount;
    final names = await _names();
    final result = await run(() => service.performSync());
    if (viewOnly) {
      expect(store.uploadCount, writes, reason: 'view only uploads nothing');
      expect(await _names(), names, reason: 'view only deletes nothing');
    }
    return result;
  }

  Future<Set<String>> _names() async => {
    for (final f in await store.listFiles()) f.name,
  };

  Future<void> addDive(String id, {DateTime? at}) => run(
    () => DiveRepository().createDive(
      createTestDiveWithBottomTime(id: id, diveNumber: id.hashCode & 0xfff),
    ),
    at: at,
  );

  Future<void> deleteDive(String id, {DateTime? at}) =>
      run(() => DiveRepository().deleteDive(id), at: at);

  Future<void> note(String id, String notes, {DateTime? at}) => run(() async {
    await db.customStatement('UPDATE dives SET notes = ? WHERE id = ?', [
      notes,
      id,
    ]);
    await SyncRepository().markRecordPending(
      entityType: 'dives',
      recordId: id,
      localUpdatedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }, at: at);

  /// Publishes this device's library as a new full copy.
  Future<void> publishFullCopy({String? epochId}) => run(() async {
    final sync = SyncRepository();
    await ChangesetWriter(
      SyncDataSerializer(),
      const ChangesetCodec(),
      PublishStateStore(db),
    ).publish(
      provider: store,
      deviceId: await sync.getDeviceId(),
      folderId: await store.getOrCreateSyncFolder(),
      deletions: await sync.getAllDeletions(),
      epochId: epochId,
      forceBase: true,
    );
  });

  /// A dive in this database alone, written behind the lock's back: only
  /// reading the whole library again removes it.
  Future<void> leaveStrayDive() async {
    _setViewOnly(false);
    await addDiveHere('stray');
  }

  Future<void> addDiveHere(String id) async {
    DatabaseService.instance.setTestDatabase(db);
    SyncClock.instance.reset();
    _setViewOnly(false);
    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: id, diveNumber: 900),
    );
  }

  Future<Set<String>> dives() async => {
    for (final r in await db.customSelect('SELECT id FROM dives').get())
      r.read<String>('id'),
  };

  Future<String?> notesOf(String id) async =>
      (await db
              .customSelect("SELECT notes FROM dives WHERE id = '$id'")
              .getSingle())
          .readNullable<String>('notes');

  Future<DateTime?> lastComplete() => run(
    () => SyncRepository().getLastSyncTime(forProvider: store.providerId),
  );

  Future<String> id() => run(() => SyncRepository().getDeviceId());
}
