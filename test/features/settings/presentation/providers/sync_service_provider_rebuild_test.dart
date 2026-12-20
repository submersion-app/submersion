import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

import '../../../../helpers/test_database.dart';

/// Issue #5971: a sync runs on the service it started with, and the provider
/// rebuilds under it whenever a dependency changes (the cloud provider
/// settling at launch). The service's callbacks must keep working after
/// that, or the first sync after every launch fails with "Cannot use the Ref
/// of `Provider<SyncService>` after it has been disposed".
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    await setUpTestDatabase();
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() => DatabaseService.instance.resetForTesting());

  test('a service keeps resolving its strings after the provider rebuilt '
      'under it', () async {
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        cloudStorageProviderProvider.overrideWithValue(null),
      ],
    );
    addTearDown(container.dispose);

    final started = container.read(syncServiceProvider);
    container.invalidate(syncServiceProvider);
    final rebuilt = container.read(syncServiceProvider);
    expect(rebuilt, isNot(same(started)));

    // With no cloud provider the run's first act is to word that result,
    // through the localizations callback of the now-disposed provider.
    final result = await started.performSync();

    expect(result.status, SyncResultStatus.error);
    expect(
      result.message,
      l10nForLocaleTag(
        container.read(localeProvider),
      ).settings_cloudSync_result_noProvider,
    );
  });
}
