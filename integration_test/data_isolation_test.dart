import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

import 'package:submersion/core/platform/data_isolation/data_isolation.dart';
import 'package:submersion/core/platform/data_isolation/isolated_google_sign_in.dart';
import 'package:submersion/core/platform/data_isolation/prefixed_secure_storage.dart';
import 'package:submersion/core/platform/data_isolation/release_library_guard.dart';
import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/services/database_location_service.dart';
import 'package:submersion/core/services/secure_storage/fallback_secure_storage.dart';
import 'package:submersion/core/services/security_scoped_bookmark_service.dart';
import 'package:submersion/features/agent_access/data/agent_access_preferences.dart';
import 'package:submersion/features/agent_access/domain/agent_access_settings.dart';

/// Proves on each desktop, with the real plugins, that a dev build keeps
/// every store apart from the release app's (isolated-dev-data.md): the
/// folders, the preferences, the keychain or Secret Service, the agent port
/// and, on macOS, Google sign-in. The unit tests cover each piece with
/// fakes; only a real build shows that the platform plugins take the swap.
///
/// Single testWidgets body on purpose: a second app launch in one
/// integration-test file hangs on macOS.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a dev desktop build keeps its data apart from the release app', (
    tester,
  ) async {
    final releasePaths = PathProviderPlatform.instance;
    final releasePrefs = SharedPreferencesStorePlatform.instance;
    final releaseSecure = FlutterSecureStoragePlatform.instance;
    final releaseSignIn = GoogleSignInPlatform.instance;
    final releaseOverrides = IOOverrides.current;
    final releaseSupport = await releasePaths.getApplicationSupportPath();
    addTearDown(() {
      PathProviderPlatform.instance = releasePaths;
      SharedPreferencesStorePlatform.instance = releasePrefs;
      FlutterSecureStoragePlatform.instance = releaseSecure;
      GoogleSignInPlatform.instance = releaseSignIn;
      IOOverrides.global = releaseOverrides;
      setReleaseLibraries(const []);
      setActiveDataIsolation(null);
    });

    final report = await installDataIsolation();
    expect(report, isNotNull, reason: 'a debug desktop build is isolated');
    final isolation = report!.isolation;
    // The folder stays: on a developer's machine it is their dev data.
    // SUBMERSION_DATA_DIR names the folder on a developer's machine; CI
    // leaves it unset and checks the default.
    final explicit = firstSetting(HostPlatform.environment[kDataDirVariable]);
    expect(
      isolation.root,
      explicit.isEmpty
          ? devDefaultDataRoot(releaseSupport!)
          : DataIsolation(expandHome(explicit, HostPlatform.environment)).root,
    );
    expect(p.isWithin(releaseSupport!, isolation.root), isFalse);

    // 1. Folders: every app-owned path_provider folder, and so the library.
    expect(
      (await getApplicationSupportDirectory()).path,
      isolation.supportPath,
    );
    expect(
      (await getApplicationDocumentsDirectory()).path,
      isolation.documentsPath,
    );
    expect((await getTemporaryDirectory()).path, isolation.tempPath);
    expect(Directory.systemTemp.path, isolation.tempPath);
    expect((await getApplicationCacheDirectory()).path, isolation.cachePath);

    // A release library whose custom folder moved is found through its
    // bookmark, which leaves the folder's access alone.
    if (HostPlatform.isMacOS) {
      final folder = Directory(isolation.tempPath).createTempSync('library_');
      final bookmark = await SecurityScopedBookmarkService.createBookmark(
        folder.path,
      );
      final moved = folder.renameSync('${folder.path}_moved');
      addTearDown(() => moved.deleteSync(recursive: true));
      if (bookmark == null) {
        debugPrint('No bookmark check: this build cannot make one.');
      } else {
        final found = await SecurityScopedBookmarkService.locateBookmark(
          bookmark,
        );
        expect(
          Directory(found!).resolveSymbolicLinksSync(),
          moved.resolveSymbolicLinksSync(),
        );
      }
    }

    // 2. Preferences: written to the folder's file, never the platform store.
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('data_isolation_probe', 'dev');
    addTearDown(() => prefs.remove('data_isolation_probe'));
    expect(
      File(isolation.sharedPreferencesPath).readAsStringSync(),
      contains('data_isolation_probe'),
    );
    final releaseValues = await releasePrefs.getAllWithParameters(
      GetAllParameters(filter: PreferencesFilter(prefix: 'flutter.')),
    );
    expect(releaseValues, isNot(contains('flutter.data_isolation_probe')));
    expect(
      p.isWithin(
        isolation.root,
        await DatabaseLocationService(prefs).getDatabasePath(),
      ),
      isTrue,
    );

    // 3. Secure storage: the key lands prefixed in the shared store. Through
    //    FallbackSecureStorage, as the app writes: CI's unsigned macOS build
    //    has no data-protection keychain and takes the legacy one.
    final storage = FallbackSecureStorage(const FlutterSecureStorage());
    final secureKeyPrefix = await secureKeyPrefixOf(isolation.root);
    await storage.write(key: 'data_isolation_probe', value: 'dev');
    addTearDown(() => storage.delete(key: 'data_isolation_probe'));
    FlutterSecureStoragePlatform.instance = releaseSecure;
    try {
      expect(await storage.read(key: 'data_isolation_probe'), isNull);
      expect(
        await storage.read(key: '${secureKeyPrefix}data_isolation_probe'),
        'dev',
      );
    } finally {
      FlutterSecureStoragePlatform.instance = PrefixedSecureStorage(
        prefix: secureKeyPrefix,
        delegate: releaseSecure,
      );
    }

    // 4. Agent access: a port of the folder's own, not the release default.
    expect(
      AgentAccessPreferences(prefs).read().port,
      isNot(kAgentAccessDefaultPort),
    );

    // 5. Google sign-in: on macOS the SDK's shared keychain item is off
    //    limits; elsewhere Drive signs in through the browser anyway.
    if (HostPlatform.isMacOS) {
      expect(GoogleSignInPlatform.instance, isA<IsolatedGoogleSignIn>());
    } else {
      expect(GoogleSignInPlatform.instance, same(releaseSignIn));
    }
  });
}
