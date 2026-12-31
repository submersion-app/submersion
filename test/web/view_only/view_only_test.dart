@TestOn('browser')
library;

import 'package:drift/drift.dart' show ApplyInterceptorConnection;
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/background_database_connection.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/view_only_write_guard.dart';
import 'package:submersion/core/platform/compute/compute_worker_client.dart';
import 'package:submersion/core/services/cloud_storage/s3/s3_config.dart';
import 'package:submersion/core/services/cloud_storage/s3_storage_provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/marine_life/data/services/species_seed_service.dart';
import 'package:submersion/features/marine_life/domain/entities/bundled_species_catalog.dart';

import '../sync/minio_round_trip_support.dart';
import '../web_test_assets.dart';
import '../web_test_defaults.dart';

/// A view-only browser (issue #4165) on a key that can only read: it
/// connects, downloads the library, takes a later change, and leaves every
/// file of the store as it was.
///
/// It has a folder, and so a Chrome, of its own: the round trip in
/// `../sync` publishes to the same store.
///
/// Needs the store of `../sync/s3_round_trip_test.dart` and a second key
/// named by `MINIO_READ_ACCESS_KEY` and `MINIO_READ_SECRET_KEY`; it skips,
/// saying so, without them.
void main() {
  final full = minioConfigFromEnvironment();
  final readOnly = minioReadOnlyConfigFromEnvironment();
  final skip = full == null
      ? minioSkipReason
      : readOnly == null
      ? minioReadOnlySkipReason
      : null;

  final previousAssetBase = BackgroundDatabaseConnection.assetBase;
  final previousWorkerBase = ComputeWorkerClient.assetBase;
  setUpAll(() {
    BackgroundDatabaseConnection.assetBase = kWebTestAssetBase;
    ComputeWorkerClient.assetBase = kWebTestAssetBase;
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
    SharedPreferences.setMockInitialValues({});
    // A test page cannot load the app's assets; see the round trip.
    SpeciesSeedService.overrideCatalog(
      const BundledSpeciesCatalog(version: 1, species: []),
    );
    addTearDown(() {
      applyGlobalTestDefaults();
      SyncClock.instance.reset();
      DatabaseService.instance.resetForTesting();
      SpeciesSeedService.clearCache();
    });
  });

  S3StorageProvider storeWith(S3Config config) =>
      S3StorageProvider(store: FixedS3CredentialsStore(config));

  Future<AppDatabase> open(String name) async {
    final connection = await BackgroundDatabaseConnection.open(
      '/opfs/Submersion/$name.db',
    );
    // As DatabaseService opens it in a browser.
    final db = AppDatabase(
      connection.connection.interceptWith(ViewOnlyWriteGuard()),
    );
    addTearDown(db.close);
    return db;
  }

  /// Makes [db] the running device, one that may only read or one that edits.
  void enter(AppDatabase db, {required bool viewOnly}) {
    DatabaseService.instance.setTestDatabase(db);
    SyncClock.instance.reset();
    ViewOnlyMode.instance.debugActive = viewOnly;
  }

  Future<void> sync(S3Config config) async {
    final result = await SyncService(
      syncRepository: SyncRepository(),
      serializer: SyncDataSerializer(),
      cloudProvider: storeWith(config),
    ).performSync();
    expect(result.isSuccess, isTrue, reason: '${result.status}: $result');
    expect(result.behind, isNull);
  }

  /// Every file of the store, with what changes when one is written again.
  Future<Set<String>> files() async {
    final s3 = storeWith(full!);
    return {
      for (final file in await s3.listFiles(
        folderId: await s3.getOrCreateSyncFolder(),
      ))
        '${file.name} ${file.sizeBytes} ${file.modifiedTime}',
    };
  }

  test('the key is refused for editing and accepted for view only', () async {
    final s3 = storeWith(readOnly!);
    final before = await files();

    await expectLater(s3.testConnection(readOnly), throwsA(anything));
    expect(s3.lastProbeFailedOnWrite, isTrue);

    ViewOnlyMode.instance.debugActive = true;
    await s3.testConnection(readOnly);
    expect(await files(), before);
  }, skip: skip);

  test('downloads, takes a later change and writes nothing', () async {
    final clock = Stopwatch()..start();
    void stage(String name) => printOnFailure('[${clock.elapsed}] $name');

    final browser = await open('view-only');
    enter(browser, viewOnly: true);
    var before = await files();
    await sync(readOnly!);
    stage('download done');
    expect(await files(), before);
    final dives = await DiveRepository().getAllDives();
    expect(dives.map((dive) => dive.id), containsAll(kSeededDiveIds));

    // The lock holds in the database worker as it does on this side of it.
    await expectLater(
      DiveRepository().updateDive(dives.first.copyWith(notes: 'Not here')),
      throwsA(anything),
    );
    stage('edit refused');

    // Another device changes a dive.
    final phone = await open('view-only-phone');
    enter(phone, viewOnly: false);
    await sync(full!);
    final edited = (await DiveRepository().getDiveById(kSeededDiveIds.last))!;
    final note = 'Edited at ${DateTime.now().toUtc().toIso8601String()}';
    await DiveRepository().updateDive(edited.copyWith(notes: note));
    await sync(full);
    stage('other device published');

    enter(browser, viewOnly: true);
    before = await files();
    await sync(readOnly);
    stage('update done');
    expect(await files(), before);
    final arrived = await DiveRepository().getDiveById(kSeededDiveIds.last);
    expect(arrived?.notes, note);
    expect(arrived?.profile, isNotEmpty);
  }, skip: skip);
}
