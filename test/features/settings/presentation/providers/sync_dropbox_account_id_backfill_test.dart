import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/providers/account_providers.dart';
import 'package:submersion/core/services/accounts/dropbox_account_id_backfill.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/equipment/data/services/sensor_summary_scheduler.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';

import '../../../../helpers/fake_cloud_storage_provider.dart';
import '../../../../helpers/global_test_defaults.dart';
import '../../../../helpers/test_database.dart';

/// The Dropbox account id backfill runs after a sync has pulled the peers'
/// edits, never at launch: a write to the roster before the pull stamps a
/// fresh clock on a stale row, which would undo a rename made elsewhere.
/// Once per app run, so a sync every few minutes asks nothing more.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _CountingBackfill backfill;

  setUp(() async {
    await setUpTestDatabase();
    SharedPreferences.setMockInitialValues({});
    backfill = _CountingBackfill();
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
        dropboxAccountIdBackfillProvider.overrideWithValue(backfill),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('reading the sync state at launch runs no backfill', () async {
    final container = await makeContainer();

    await container.read(syncStateProvider.notifier).refreshState();

    expect(backfill.runs, 0);
  });

  test('the first completed sync runs it, and later ones do not', () async {
    final container = await makeContainer();
    final sync = container.read(syncStateProvider.notifier);
    await sync.refreshState();

    await sync.performSync();
    await sync.performSync();

    expect(backfill.runs, 1);
  });
}

class _CountingBackfill extends DropboxAccountIdBackfill {
  int runs = 0;

  @override
  Future<void> run() async => runs++;
}
