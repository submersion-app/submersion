import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';

import '../../../helpers/fake_cloud_storage_provider.dart';
import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_database.dart';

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
}
