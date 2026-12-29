import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/google_web_client_id_provider.dart';
import 'package:submersion/core/services/cloud_storage/google_drive/google_web_client_id_store.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/providers/synced_google_project_provider.dart';

import '../../../../support/fake_keychain_storage.dart';

/// Which Google Cloud project a page's sync records are filed under
/// (issue #4167): the one Google sign-in uses, or would use, on this page.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const page = '111111111111-abc.apps.googleusercontent.com';
  const builtIn = '222222222222-abc.apps.googleusercontent.com';
  const stored = '333333333333-abc.apps.googleusercontent.com';

  Future<String?> project({
    String? pageId,
    String? builtInId,
    String? storedId,
    DeviceCapabilities capabilities = DeviceCapabilities.web,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final keychain = InMemoryKeychain();
    if (storedId != null) {
      keychain.values[GoogleWebClientIdStore.key] = storedId;
    }
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        deviceCapabilitiesProvider.overrideWithValue(capabilities),
        googlePageClientIdProvider.overrideWithValue(() => pageId),
        googleBuiltInWebClientIdProvider.overrideWithValue(builtInId),
        googleWebClientIdStoreProvider.overrideWithValue(
          GoogleWebClientIdStore(storage: keychain),
        ),
      ],
    );
    addTearDown(container.dispose);
    return container.read(syncedGoogleProjectProvider).currentProject();
  }

  test('the id Google started with on this page comes first', () async {
    expect(
      await project(pageId: page, builtInId: builtIn, storedId: stored),
      '111111111111',
    );
  });

  test('before sign-in the built-in id wins over a stored one', () async {
    expect(await project(builtInId: builtIn, storedId: stored), '222222222222');
  });

  test('without a built-in id the stored one counts', () async {
    expect(await project(storedId: stored), '333333333333');
  });

  test('no id entered yet means no project', () async {
    expect(await project(), isNull);
  });
}
