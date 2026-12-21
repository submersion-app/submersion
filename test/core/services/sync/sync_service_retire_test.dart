import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/core/services/cloud_storage/deferred_write_provider.dart';
import 'package:submersion/core/services/sync/changeset_log/changeset_log_layout.dart';
import 'package:submersion/core/services/sync/library_epoch.dart';
import 'package:submersion/core/services/sync/library_epoch_store.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';

import '../../../helpers/fake_cloud_storage_provider.dart';
import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_database.dart';

/// Calls [onUploaded] after each upload lands, and counts deferred-write
/// flushes, as a Git backend has them.
class _WatchingCloud extends FakeCloudStorageProvider
    implements DeferredWriteProvider {
  void Function(String filename)? onUploaded;
  int flushes = 0;

  @override
  Future<UploadResult> uploadFile(
    Uint8List data,
    String filename, {
    String? folderId,
  }) async {
    final result = await super.uploadFile(data, filename, folderId: folderId);
    onUploaded?.call(filename);
    return result;
  }

  @override
  Future<void> flush({Duration? timeout}) async => flushes++;
}

/// Issue #5971: a settings change (encryption turned on, a sign-out, another
/// backend) rebuilds the sync service while a run is in flight. The stale run
/// holds the old cloud provider, so it must stop before it pulls or publishes
/// through it rather than carry on.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeCloudStorageProvider cloud;

  setUp(() async {
    await setUpTestDatabase();
    SharedPreferences.setMockInitialValues({});
    cloud = FakeCloudStorageProvider();
    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: 'd1', diveNumber: 1),
    );
  });
  tearDown(() => tearDownTestDatabase());

  SyncService service() => SyncService(
    syncRepository: SyncRepository(),
    serializer: SyncDataSerializer(),
    cloudProvider: cloud,
  );

  test('a live service publishes the local dive (control)', () async {
    final result = await service().performSync();

    expect(result.superseded, isFalse);
    expect(cloud.uploadAttempts, greaterThan(0));
  });

  test('a service retired before its run stops before the pull and '
      'publishes nothing', () async {
    final stale = service()..retire();

    final result = await stale.performSync();

    expect(result.superseded, isTrue);
    expect(result.isSuccess, isFalse);
    expect(cloud.uploadAttempts, 0);
  });

  test('a service retired during its pull stops before it publishes', () async {
    final stale = service();
    stale.setProgressCallback((progress) {
      // The pull is about to start: a settings change lands now.
      if (progress.phase == SyncPhase.downloading) stale.retire();
    });

    final result = await stale.performSync();

    expect(result.superseded, isTrue);
    expect(cloud.uploadAttempts, 0);
  });

  test('a service retired after the pull, before the publish, uploads '
      'nothing', () async {
    final stale = service();
    stale.setProgressCallback((progress) {
      // The publish phase is announced; the upload has not started.
      if (progress.phase == SyncPhase.uploading && progress.progress == 0.8) {
        stale.retire();
      }
    });

    final result = await stale.performSync();

    expect(result.superseded, isTrue);
    expect(cloud.uploadAttempts, 0);
  });

  test('a service retired while its base uploads stops after that part, '
      'before the manifest', () async {
    final stale = service();
    var parts = 0;
    stale.setProgressCallback((progress) {
      if (progress.phase == SyncPhase.uploading && progress.progress > 0.8) {
        parts++;
        stale.retire();
      }
    });

    final result = await stale.performSync();

    expect(parts, 1, reason: 'the run must stop after the first part');
    expect(result.superseded, isTrue);
    // The part landed; the manifest that would publish it did not.
    expect(cloud.uploadAttempts, 1);
  });

  test('a run that fails on a replaced service is reported superseded, not '
      'as its failure', () async {
    final stale = service();
    stale.setProgressCallback((progress) {
      if (progress.phase == SyncPhase.preparing) {
        // A sign-out replaces the provider; the old one is no longer
        // signed in.
        stale.retire();
        cloud.authenticated = false;
      }
    });

    final result = await stale.performSync();

    expect(result.superseded, isTrue);
    expect(result.status, SyncResultStatus.error);
  });

  test(
    'keepSyncRecords keeps the conflicts an earlier attempt recorded',
    () async {
      Future<void> markConflict() => SyncRepository().markRecordConflict(
        entityType: 'dives',
        recordId: 'd1',
        conflictDataJson: '{}',
        localUpdatedAt: 0,
      );

      // Control: a run that finds no conflicts of its own clears them.
      await markConflict();
      await service().performSync();
      expect(await SyncRepository().getConflictCount(), 0);

      await markConflict();
      await service().performSync(keepSyncRecords: true);
      expect(await SyncRepository().getConflictCount(), 1);
    },
  );

  group('withEarlierPulls', () {
    test('adds the counts and marks a clean success as having conflicts', () {
      const rerun = SyncResult(
        status: SyncResultStatus.success,
        recordsSynced: 2,
      );

      final merged = rerun.withEarlierPulls(
        recordsSynced: 5,
        conflictsFound: 3,
      );

      expect(merged.status, SyncResultStatus.hasConflicts);
      expect(merged.recordsSynced, 7);
      expect(merged.conflictsFound, 3);
    });

    test('leaves a result alone when nothing was pulled before', () {
      const rerun = SyncResult(status: SyncResultStatus.success);

      expect(
        rerun.withEarlierPulls(recordsSynced: 0, conflictsFound: 0),
        same(rerun),
      );
    });

    test('keeps a failure a failure', () {
      const rerun = SyncResult(status: SyncResultStatus.networkError);

      final merged = rerun.withEarlierPulls(
        recordsSynced: 1,
        conflictsFound: 1,
      );

      expect(merged.status, SyncResultStatus.networkError);
      expect(merged.conflictsFound, 1);
    });
  });

  test('a service retired while its changeset uploads does not commit it '
      'with a manifest', () async {
    final watching = _WatchingCloud();
    SyncService make() => SyncService(
      syncRepository: SyncRepository(),
      serializer: SyncDataSerializer(),
      cloudProvider: watching,
    );
    // The first sync publishes the base; the next change goes out as a
    // changeset.
    expect((await make().performSync()).isSuccess, isTrue);
    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: 'd2', diveNumber: 2),
    );
    final stale = make();
    var changesetLanded = false;
    watching.onUploaded = (name) {
      // The settings change lands while the changeset is on its way.
      if (name.contains('.cs.')) {
        changesetLanded = true;
        stale.retire();
      }
    };
    watching.operationLog.clear();

    final result = await stale.performSync();

    expect(changesetLanded, isTrue);
    expect(result.superseded, isTrue);
    final manifest = ChangesetLogLayout.manifestName(
      await SyncRepository().getDeviceId(),
    );
    expect(watching.operationLog, isNot(contains('upload:$manifest')));
  });

  test('a replaced service leaves its deferred writes unpushed', () async {
    final watching = _WatchingCloud();
    SyncService make() => SyncService(
      syncRepository: SyncRepository(),
      serializer: SyncDataSerializer(),
      cloudProvider: watching,
    );
    await make().performSync();
    expect(watching.flushes, greaterThan(0), reason: 'a live run flushes');
    watching.flushes = 0;

    await (make()..retire()).performSync();

    expect(watching.flushes, 0);
  });

  group(
    'a pending library replace (minted by turning encryption on or off)',
    () {
      const marker = LibraryEpochMarker(
        epochId: 'e-new',
        replacedAt: 1764000000000,
        deviceId: 'this-device',
      );

      Future<LibraryEpochStore> armedStore() async {
        final store = LibraryEpochStore(await SharedPreferences.getInstance());
        await store.setPendingReplace(marker);
        return store;
      }

      test('is not run by a service retired before the epoch gate', () async {
        final store = await armedStore();
        final stale = SyncService(
          syncRepository: SyncRepository(),
          serializer: SyncDataSerializer(),
          cloudProvider: cloud,
          epochStore: store,
        );
        stale.setProgressCallback((progress) {
          // The toggle replaces the provider while the run prepares.
          if (progress.phase == SyncPhase.preparing) stale.retire();
        });

        final result = await stale.performSync();

        expect(result.superseded, isTrue);
        expect(cloud.uploadAttempts, 0);
        expect(store.pendingReplace?.epochId, 'e-new');
      });

      test('a service retired before the epoch gate does not re-write a '
          'missing epoch marker either', () async {
        // On this epoch, but its cloud marker is gone: the gate writes it back
        // from the local copy.
        final store = LibraryEpochStore(await SharedPreferences.getInstance());
        await store.setLastAccepted(marker);
        final stale = SyncService(
          syncRepository: SyncRepository(),
          serializer: SyncDataSerializer(),
          cloudProvider: cloud,
          epochStore: store,
        );
        stale.setProgressCallback((progress) {
          if (progress.phase == SyncPhase.preparing) stale.retire();
        });

        final result = await stale.performSync();

        expect(result.superseded, isTrue);
        expect(cloud.uploadAttempts, 0);
      });

      test('stops between base parts when the service is retired mid-replace, '
          'keeping the intent', () async {
        final store = await armedStore();
        final watching = _WatchingCloud();
        final stale = SyncService(
          syncRepository: SyncRepository(),
          serializer: SyncDataSerializer(),
          cloudProvider: watching,
          epochStore: store,
        );
        watching.onUploaded = (name) {
          if (name.contains('.base.')) stale.retire();
        };

        final result = await stale.performSync();

        expect(result.superseded, isTrue);
        expect(store.pendingReplace?.epochId, 'e-new');
        final manifest = ChangesetLogLayout.manifestName(
          await SyncRepository().getDeviceId(),
        );
        expect(
          watching.operationLog,
          isNot(contains('upload:$manifest')),
          reason: 'the replaced library must not be committed',
        );
      });
    },
  );
}
