@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/background_database_connection.dart';
import 'package:submersion/core/database/database.dart' show AppDatabase;
import 'package:submersion/core/platform/compute/compute_worker_client.dart';
import 'package:submersion/core/platform/web_database_status.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/library_epoch.dart';
import 'package:submersion/core/services/sync/library_epoch_store.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/marine_life/data/services/species_seed_service.dart';
import 'package:submersion/features/marine_life/domain/entities/bundled_species_catalog.dart';

import '../../helpers/fake_cloud_storage_provider.dart';
import '../web_test_assets.dart';

/// A browser adopts a library another device replaced (issue #5174): the
/// replace-only apply, which clears every synced table and refills it, run
/// on the real sqlite3.wasm in drift's worker, with the base read back
/// through the browser's temporary files. A plain pull never reaches it,
/// which is how wide change log triggers broke every web adopt unnoticed:
/// on that build this adopt fails with the engine stopped.
///
/// Both devices are browser databases in this page, over one in-memory
/// cloud, so it needs no store and runs wherever the browser suite runs.
void main() {
  const epochId = 'replace-epoch';
  const replacedDives = ['replaced-1', 'replaced-2', 'replaced-3'];

  final previousAssetBase = BackgroundDatabaseConnection.assetBase;
  final previousWorkerBase = ComputeWorkerClient.assetBase;
  setUpAll(() {
    BackgroundDatabaseConnection.assetBase = kWebTestAssetBase;
    ComputeWorkerClient.assetBase = kWebTestAssetBase;
    // A test page registers no plugins, and on a browser the version lookup
    // a publish makes for its manifest then never answers.
    PackageInfo.setMockInitialValues(
      appName: 'Submersion',
      packageName: 'app.submersion',
      version: '0.0.0',
      buildNumber: '0',
      buildSignature: '',
    );
  });
  tearDownAll(() {
    BackgroundDatabaseConnection.assetBase = previousAssetBase;
    ComputeWorkerClient.assetBase = previousWorkerBase;
  });
  setUp(() {
    // Adopt puts edited built-in species back from the bundled catalog, and
    // a test page cannot load the app's assets: the read never answers.
    SpeciesSeedService.overrideCatalog(
      const BundledSpeciesCatalog(version: 1, species: []),
    );
  });
  tearDown(() {
    SpeciesSeedService.clearCache();
    WebDatabaseHealth.reset();
    DatabaseService.instance.resetForTesting();
  });

  Future<AppDatabase> openWebDatabase(String path) async {
    final connection = await BackgroundDatabaseConnection.open(path);
    final db = AppDatabase(connection.connection);
    DatabaseService.instance.setTestDatabase(db);
    return db;
  }

  /// A device's sync service. Each device in this page has preferences of
  /// its own, so an epoch store of its own.
  Future<(SyncService, LibraryEpochStore)> deviceSync(
    FakeCloudStorageProvider cloud,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = LibraryEpochStore(await SharedPreferences.getInstance());
    return (
      SyncService(
        syncRepository: SyncRepository(),
        serializer: SyncDataSerializer(),
        cloudProvider: cloud,
        epochStore: store,
      ),
      store,
    );
  }

  /// What Replace library on another device leaves in [cloud]: the marker,
  /// every older sync file gone, and that device's base under the epoch.
  Future<void> replaceFromAnotherDevice(FakeCloudStorageProvider cloud) async {
    final (sync, _) = await deviceSync(cloud);
    final db = await openWebDatabase('/opfs/Submersion/adopt-replacer.db');
    final now = DateTime.now().toUtc();
    await DiverRepository().createDiver(
      Diver(id: 'diver', name: 'Replacer', createdAt: now, updatedAt: now),
    );
    final dives = DiveRepository();
    for (final (index, id) in replacedDives.indexed) {
      await dives.createDive(
        Dive(
          id: id,
          diverId: 'diver',
          diveNumber: index + 1,
          dateTime: DateTime.utc(2026, 2, index + 1, 9),
          notes: 'Replaced dive ${index + 1}',
          profile: [
            for (var second = 0; second <= 600; second += 60)
              DiveProfilePoint(timestamp: second, depth: 10),
          ],
        ),
      );
    }
    await SyncRepository().getDeviceId();
    await db.customStatement(
      "UPDATE sync_metadata SET device_id = 'replacer' WHERE id = 'global'",
    );
    final replaced = await sync.executeLibraryReplace(
      LibraryEpochMarker(
        epochId: epochId,
        replacedAt: now.millisecondsSinceEpoch,
        deviceId: 'replacer',
      ),
    );
    expect(replaced.isSuccess, isTrue, reason: '${replaced.message}');
    await db.close();
    DatabaseService.instance.resetForTesting();
  }

  test('adopts the replaced library in place of the dives here', () async {
    final cloud = FakeCloudStorageProvider();
    await replaceFromAnotherDevice(cloud);

    final (sync, epochStore) = await deviceSync(cloud);
    final db = await openWebDatabase('/opfs/Submersion/adopt-adopter.db');
    addTearDown(db.close);
    // A dive only this browser has: adopting replaces, so it goes.
    final dives = DiveRepository();
    await dives.createDive(
      Dive(id: 'browser-only', diveNumber: 1, dateTime: DateTime.utc(2026, 3)),
    );

    final gate = await sync.performSync();
    expect(gate.status, SyncResultStatus.awaitingAdoption, reason: '$gate');
    expect(gate.replaceMarker?.epochId, epochId);

    final adopted = await sync.adoptReplacedLibrary();
    expect(adopted.isSuccess, isTrue, reason: '${adopted.message}');
    expect(WebDatabaseHealth.stopped, isFalse, reason: 'no wasm trap');

    // The data, not only the status: an unreadable library also "adopts"
    // by keeping this device's own.
    final ids = {for (final dive in await dives.getAllDives()) dive.id};
    expect(ids, replacedDives.toSet());
    final first = await dives.getDiveById(replacedDives.first);
    expect(first?.notes, 'Replaced dive 1');
    expect(first?.profile, isNotEmpty);
    expect(await SyncRepository().getLastAcceptedEpochId(), epochId);
    expect(epochStore.lastAcceptedEpochId, epochId);

    final after = await sync.performSync();
    expect(after.isSuccess, isTrue, reason: '${after.message}');
  });
}
