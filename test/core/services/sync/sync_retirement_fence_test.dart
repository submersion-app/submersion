import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/services/sync/peer_device_name_store.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/core/services/sync/changeset_log/changeset_log_layout.dart';
import 'package:submersion/core/services/sync/changeset_log/retirement_marker.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/l10n/l10n_extension.dart';

import '../../../helpers/changeset_test_helpers.dart';
import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_database.dart';
import '../../../support/fake_cloud_storage_provider.dart';

void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(() => tearDownTestDatabase());

  Future<bool> hasDive(String id) async =>
      (await DatabaseService.instance.database
          .customSelect("SELECT id FROM dives WHERE id = '$id'")
          .getSingleOrNull()) !=
      null;

  test('retired device rejoins: cloud wins, pending records survive', () async {
    final cloud = FakeCloudStorageProvider();
    final folder = await cloud.getOrCreateSyncFolder();

    // The current cloud library: peer-1 holds ONLY 'keep-1'. ('stale-1' was
    // deleted fleet-wide long ago; its tombstone is GC'd -- absent here.)
    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: 'keep-1', diveNumber: 1),
    );
    await seedPeerLog(cloud, 'peer-1'); // resets the local DB afterwards

    // The returning device's local state, built AFTER the reset:
    // - 'stale-1': previously synced (published), deleted elsewhere since.
    // - 'mine-offline': created while offline, never published (pending).
    final svc = SyncService(
      syncRepository: SyncRepository(),
      serializer: SyncDataSerializer(),
      cloudProvider: cloud,
    );
    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: 'stale-1', diveNumber: 2),
    );
    expect((await svc.performSync()).status, SyncResultStatus.success);
    // Now go "offline": log a dive that never syncs before the retirement.
    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: 'mine-offline', diveNumber: 3),
    );

    // The fleet retires this device while it is away. (deleteDeviceSyncFile
    // wipes every file carrying the device id including markers, so the
    // marker is written after it here; production's sweep skips markers.)
    final deviceId = await SyncRepository().getDeviceId();
    await svc.deleteDeviceSyncFile(deviceId);
    await cloud.uploadFile(
      RetirementMarker(
        deviceId: deviceId,
        retiredAt: DateTime.now().millisecondsSinceEpoch,
      ).toBytes(),
      ChangesetLogLayout.retiredMarkerName(deviceId),
      folderId: folder,
    );

    // The device comes back and syncs: the fence rebuilds from the cloud.
    final result = await svc.performSync();
    expect(result.status, SyncResultStatus.success);

    expect(await hasDive('keep-1'), isTrue, reason: 'cloud library adopted');
    expect(
      await hasDive('stale-1'),
      isFalse,
      reason: 'deleted-elsewhere record removed (silent cloud-wins)',
    );
    expect(
      await hasDive('mine-offline'),
      isTrue,
      reason: 'offline-created pending record must survive the fence',
    );

    // The marker is gone and the device published again (live once more).
    final names = (await cloud.listFiles(
      folderId: folder,
      namePattern: ChangesetLogLayout.prefix,
    )).map((f) => f.name).toList();
    expect(
      names,
      isNot(contains(ChangesetLogLayout.retiredMarkerName(deviceId))),
    );
    expect(
      names.where((n) => ChangesetLogLayout.deviceIdOf(n) == deviceId),
      isNotEmpty,
      reason: 'the rejoined device must publish its pending records',
    );

    // And the pending record actually reaches the cloud: a fresh device
    // adopting now must see mine-offline but not stale-1.
    await tearDownTestDatabase();
    await setUpTestDatabase();
    final svc2 = SyncService(
      syncRepository: SyncRepository(),
      serializer: SyncDataSerializer(),
      cloudProvider: cloud,
    );
    expect((await svc2.performSync()).status, SyncResultStatus.success);
    expect(await hasDive('mine-offline'), isTrue);
    expect(await hasDive('stale-1'), isFalse);
  });

  test('a failing name store does not abort the adoption', () async {
    // The adopt scan has no per-peer catch, so an unguarded write into the
    // peer name store threw all the way out of the rebuild and the returning
    // device adopted nothing, over optional metadata.
    SharedPreferences.setMockInitialValues({});
    final cloud = FakeCloudStorageProvider();
    final folder = await cloud.getOrCreateSyncFolder();

    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: 'keep-1', diveNumber: 1),
    );
    await seedPeerLog(cloud, 'peer-1');

    final failing = _FailingNameStore(await SharedPreferences.getInstance());
    addTearDown(failing.dispose);
    final svc = SyncService(
      syncRepository: SyncRepository(),
      serializer: SyncDataSerializer(),
      cloudProvider: cloud,
      peerNames: failing,
    );
    expect((await svc.performSync()).status, SyncResultStatus.success);

    final deviceId = await SyncRepository().getDeviceId();
    await svc.deleteDeviceSyncFile(deviceId);
    await cloud.uploadFile(
      RetirementMarker(
        deviceId: deviceId,
        retiredAt: DateTime.now().millisecondsSinceEpoch,
      ).toBytes(),
      ChangesetLogLayout.retiredMarkerName(deviceId),
      folderId: folder,
    );

    expect((await svc.performSync()).status, SyncResultStatus.success);
    expect(
      await hasDive('keep-1'),
      isTrue,
      reason: 'the cloud library is adopted even when no name can be stored',
    );
  });

  // Where this device stood with the account went with the switch away from
  // it, so nothing says which dives that library has never seen.
  test('a device back from another account keeps its dives', () async {
    final cloud = FakeCloudStorageProvider();
    final folder = await cloud.getOrCreateSyncFolder();
    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: 'keep-1', diveNumber: 1),
    );
    await seedPeerLog(cloud, 'peer-1');
    SyncService serviceOn(FakeCloudStorageProvider account) => SyncService(
      syncRepository: SyncRepository(),
      serializer: SyncDataSerializer(),
      cloudProvider: account,
    );
    final svc = serviceOn(cloud);
    expect((await svc.performSync()).status, SyncResultStatus.success);

    // Sync moves to another account of the same kind, and a dive goes there.
    final elsewhere = FakeCloudStorageProvider();
    await SyncRepository().retireCursor(cloud.providerId);
    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: 'sent-elsewhere', diveNumber: 2),
    );
    expect(
      (await serviceOn(elsewhere).performSync()).status,
      SyncResultStatus.success,
    );
    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: 'never-sent', diveNumber: 3),
    );

    // The first account's other devices retire this one, then it is back.
    final deviceId = await SyncRepository().getDeviceId();
    await svc.deleteDeviceSyncFile(deviceId);
    final marker = ChangesetLogLayout.retiredMarkerName(deviceId);
    await cloud.uploadFile(
      RetirementMarker(deviceId: deviceId, retiredAt: 1).toBytes(),
      marker,
      folderId: folder,
    );
    await SyncRepository().retireCursor(cloud.providerId);
    final back = await serviceOn(cloud).performSync();

    expect(back.status, SyncResultStatus.success);
    for (final id in ['keep-1', 'sent-elsewhere', 'never-sent']) {
      expect(await hasDive(id), isTrue, reason: id);
    }
    final names = (await cloud.listFiles(folderId: folder)).map((f) => f.name);
    expect(names, isNot(contains(marker)));

    // And the account has them: a device new to it finds all three.
    await tearDownTestDatabase();
    await setUpTestDatabase();
    expect(
      (await serviceOn(cloud).performSync()).status,
      SyncResultStatus.success,
    );
    for (final id in ['keep-1', 'sent-elsewhere', 'never-sent']) {
      expect(await hasDive(id), isTrue, reason: id);
    }
  });

  // A restore or a reset clears the sync time along with the position, so it
  // is not taken for a change of account.
  test('a device with no sync history left still takes the cloud', () async {
    final cloud = FakeCloudStorageProvider();
    final folder = await cloud.getOrCreateSyncFolder();
    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: 'keep-1', diveNumber: 1),
    );
    await seedPeerLog(cloud, 'peer-1');
    final svc = SyncService(
      syncRepository: SyncRepository(),
      serializer: SyncDataSerializer(),
      cloudProvider: cloud,
    );
    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: 'stale-1', diveNumber: 2),
    );
    expect((await svc.performSync()).status, SyncResultStatus.success);
    final deviceId = await SyncRepository().getDeviceId();
    await svc.deleteDeviceSyncFile(deviceId);
    await cloud.uploadFile(
      RetirementMarker(deviceId: deviceId, retiredAt: 1).toBytes(),
      ChangesetLogLayout.retiredMarkerName(deviceId),
      folderId: folder,
    );
    await SyncRepository().resetSyncState(clearDeletionLog: false);

    expect((await svc.performSync()).status, SyncResultStatus.success);
    expect(await hasDive('keep-1'), isTrue);
    expect(await hasDive('stale-1'), isFalse);
  });

  test(
    'a dropped connection leaves the fence up and the next sync rejoins',
    () async {
      final cloud = FakeCloudStorageProvider();
      final folder = await cloud.getOrCreateSyncFolder();
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'keep-1', diveNumber: 1),
      );
      await seedPeerLog(cloud, 'peer-1');
      final svc = SyncService(
        syncRepository: SyncRepository(),
        serializer: SyncDataSerializer(),
        cloudProvider: cloud,
      );
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'stale-1', diveNumber: 2),
      );
      expect((await svc.performSync()).status, SyncResultStatus.success);
      final deviceId = await SyncRepository().getDeviceId();
      await svc.deleteDeviceSyncFile(deviceId);
      await cloud.uploadFile(
        RetirementMarker(deviceId: deviceId, retiredAt: 1).toBytes(),
        ChangesetLogLayout.retiredMarkerName(deviceId),
        folderId: folder,
      );
      Future<List<String>> ownFiles() async => [
        for (final f in await cloud.listFiles(
          folderId: folder,
          namePattern: ChangesetLogLayout.prefix,
        ))
          if (ChangesetLogLayout.deviceIdOf(f.name) == deviceId) f.name,
      ];

      cloud.failDownloadsWhere = (id) => id.contains('.base.');
      final interrupted = await svc.performSync();

      expect(interrupted.status, isNot(SyncResultStatus.success));
      expect(
        await ownFiles(),
        [ChangesetLogLayout.retiredMarkerName(deviceId)],
        reason:
            'the marker stays and nothing is republished: the cloud library '
            'is still there, this device just could not read it',
      );
      expect(await hasDive('stale-1'), isTrue);

      cloud.failDownloadsWhere = null;
      final retried = await svc.performSync();

      expect(retried.status, SyncResultStatus.success);
      expect(await hasDive('keep-1'), isTrue);
      expect(await hasDive('stale-1'), isFalse);
    },
  );

  test('a refused base leaves the fence up and names the account', () async {
    final cloud = FakeCloudStorageProvider();
    final folder = await cloud.getOrCreateSyncFolder();
    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: 'keep-1', diveNumber: 1),
    );
    await seedPeerLog(cloud, 'peer-1');
    final svc = SyncService(
      syncRepository: SyncRepository(),
      serializer: SyncDataSerializer(),
      cloudProvider: cloud,
    );
    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: 'stale-1', diveNumber: 2),
    );
    expect((await svc.performSync()).status, SyncResultStatus.success);
    final deviceId = await SyncRepository().getDeviceId();
    await svc.deleteDeviceSyncFile(deviceId);
    final marker = ChangesetLogLayout.retiredMarkerName(deviceId);
    await cloud.uploadFile(
      RetirementMarker(deviceId: deviceId, retiredAt: 1).toBytes(),
      marker,
      folderId: folder,
    );

    cloud.matchedDownloadFailure = const CloudAccessRefusedException('refused');
    cloud.failDownloadsWhere = (id) => id.contains('.base.');
    final refused = await svc.performSync();

    expect(refused.status, SyncResultStatus.authError);
    expect(refused.accessRefused, isTrue);
    final names = (await cloud.listFiles(folderId: folder)).map((f) => f.name);
    expect(names, contains(marker));
    expect(await hasDive('stale-1'), isTrue);
  });

  test(
    'fence with no readable cloud library re-establishes from local',
    () async {
      final cloud = FakeCloudStorageProvider();
      final folder = await cloud.getOrCreateSyncFolder();
      final svc = SyncService(
        syncRepository: SyncRepository(),
        serializer: SyncDataSerializer(),
        cloudProvider: cloud,
      );
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'd1', diveNumber: 1),
      );
      expect((await svc.performSync()).status, SyncResultStatus.success);
      final deviceId = await SyncRepository().getDeviceId();
      // Retired (marker present, own files gone) but NO peer library exists.
      await svc.deleteDeviceSyncFile(deviceId);
      await cloud.uploadFile(
        RetirementMarker(deviceId: deviceId, retiredAt: 1).toBytes(),
        ChangesetLogLayout.retiredMarkerName(deviceId),
        folderId: folder,
      );

      final result = await svc.performSync();
      expect(result.status, SyncResultStatus.success);
      expect(
        await hasDive('d1'),
        isTrue,
        reason: 'local data must never be wiped',
      );
      final names = (await cloud.listFiles(
        folderId: folder,
        namePattern: ChangesetLogLayout.prefix,
      )).map((f) => f.name).toList();
      expect(
        names,
        isNot(contains(ChangesetLogLayout.retiredMarkerName(deviceId))),
      );
      expect(
        names.where((n) => ChangesetLogLayout.deviceIdOf(n) == deviceId),
        isNotEmpty,
        reason: 'device republishes its library',
      );
    },
  );

  test(
    'fence stays closed when the cloud library is from a newer schema (#1341)',
    () async {
      final cloud = FakeCloudStorageProvider();
      final folder = await cloud.getOrCreateSyncFolder();
      // The current cloud library: peer-1 holds 'keep-1'.
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'keep-1', diveNumber: 1),
      );
      await seedPeerLog(cloud, 'peer-1'); // resets the local DB afterwards
      final svc = SyncService(
        syncRepository: SyncRepository(),
        serializer: SyncDataSerializer(),
        cloudProvider: cloud,
      );
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'stale-1', diveNumber: 2),
      );
      expect((await svc.performSync()).status, SyncResultStatus.success);

      // Retired while away; meanwhile peer-1 moved to a newer build whose
      // compatibility floor this build does not meet.
      final deviceId = await SyncRepository().getDeviceId();
      await svc.deleteDeviceSyncFile(deviceId);
      await cloud.uploadFile(
        RetirementMarker(deviceId: deviceId, retiredAt: 1).toBytes(),
        ChangesetLogLayout.retiredMarkerName(deviceId),
        folderId: folder,
      );
      await restampPeerSchemaVersion(
        cloud,
        'peer-1',
        schemaVersion: AppDatabase.currentSchemaVersion + 1,
      );

      final result = await svc.performSync();

      expect(result.status, SyncResultStatus.error);
      expect(
        result.message,
        l10nForLocaleTag(
          'en',
        ).settings_cloudSync_result_cloudLibraryNewerSchema,
      );
      expect(result.newerSchemaPeerDeviceIds, {'peer-1'});
      // Neither rebuilt from the held library nor re-established from local:
      // rows untouched, the marker still fences us, nothing republished.
      expect(await hasDive('keep-1'), isTrue);
      expect(await hasDive('stale-1'), isTrue);
      final names = (await cloud.listFiles(
        folderId: folder,
        namePattern: ChangesetLogLayout.prefix,
      )).map((f) => f.name).toList();
      expect(names, contains(ChangesetLogLayout.retiredMarkerName(deviceId)));
      expect(
        names.where(
          (n) =>
              ChangesetLogLayout.deviceIdOf(n) == deviceId &&
              !ChangesetLogLayout.isRetiredMarker(n),
        ),
        isEmpty,
        reason: 'a fenced device must not republish its stale library',
      );
    },
  );
}

/// A store whose write always fails, standing in for a preferences backend
/// that is full, locked or unavailable.
class _FailingNameStore extends PeerDeviceNameStore {
  _FailingNameStore(super.prefs);

  @override
  Future<void> record(String deviceId, String? name) async {
    throw StateError('preferences unavailable');
  }
}
