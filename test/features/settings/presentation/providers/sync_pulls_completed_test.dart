import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/equipment/data/services/sensor_summary_scheduler.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_success_provider.dart';

import '../../../../helpers/fake_cloud_storage_provider.dart';
import '../../../../helpers/global_test_defaults.dart';
import '../../../../helpers/test_database.dart';

/// The completed-pull count the catalogue catch-ups wait on (issue #5218):
/// a sync that finishes counts, whether or not it found conflicts; reading
/// the sync state at launch does not.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    await setUpTestDatabase();
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() async {
    await SensorSummaryScheduler.instance.idle;
    applyGlobalTestDefaults();
    DatabaseService.instance.resetForTesting();
  });

  Future<ProviderContainer> makeContainer() async {
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        cloudStorageProviderProvider.overrideWithValue(
          FakeCloudStorageProvider(),
        ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('reading the sync state counts no pull', () async {
    final container = await makeContainer();
    await container.read(syncStateProvider.notifier).refreshState();
    expect(container.read(syncRunsProvider), (started: 0, completed: 0));
  });

  test('a completed sync counts one pull', () async {
    final container = await makeContainer();
    await container.read(syncStateProvider.notifier).refreshState();
    await container.read(syncStateProvider.notifier).performSync();
    expect(container.read(syncRunsProvider), (started: 1, completed: 1));
  });
}
