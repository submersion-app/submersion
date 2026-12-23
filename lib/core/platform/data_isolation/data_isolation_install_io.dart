import 'dart:io' show IOOverrides;
import 'dart:typed_data';
import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/foundation.dart' show debugPrint, kReleaseMode;
import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'package:submersion/core/platform/data_isolation/data_isolation_config.dart';
import 'package:submersion/core/platform/data_isolation/data_isolation_seed_io.dart';
import 'package:submersion/core/platform/data_isolation/file_shared_preferences_store.dart';
import 'package:submersion/core/platform/data_isolation/isolated_agent_port.dart';
import 'package:submersion/core/platform/data_isolation/isolated_google_sign_in.dart';
import 'package:submersion/core/platform/data_isolation/isolated_path_provider.dart';
import 'package:submersion/core/platform/data_isolation/prefixed_secure_storage.dart';
import 'package:submersion/core/platform/data_isolation/release_data_guard_io.dart';
import 'package:submersion/core/platform/data_isolation/release_library_guard.dart';
import 'package:submersion/core/platform/data_isolation/release_preferences_io.dart';
import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/services/database_location_service.dart';
import 'package:submersion/core/services/same_folder_probe.dart';
import 'package:submersion/core/services/security_scoped_bookmark_service.dart';

/// Routes folders, `Directory.systemTemp`, preferences, secure storage and (on
/// macOS) Google sign-in to the isolated folder, if this run has one. Every
/// entry point calls it before it touches any storage.
///
/// Fails closed: a dev desktop build that cannot set up its folder throws
/// [DataIsolationException] instead of running on the release app's data.
// coverage:ignore-start
Future<DataIsolationReport?> installDataIsolation() async {
  if (activeDataIsolation case final active?) {
    return DataIsolationReport(active);
  }

  // Register the platform plugins first, so ours replace them.
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();

  final paths = PathProviderPlatform.instance;
  final environment = HostPlatform.environment;

  final isolation = await resolveDataIsolation(
    environment: environment,
    define: dataDirDefine,
    liveDataDefine: liveDataDefine,
    releaseMode: kReleaseMode,
    desktop: HostPlatform.isDesktop,
    devDefaultRoot: () async {
      final releaseSupport = await paths.getApplicationSupportPath();
      return releaseSupport == null ? null : devDefaultDataRoot(releaseSupport);
    },
  );
  final seed = firstSetting(
    environment[kSeedFromLiveVariable],
    seedFromLiveDefine,
  );
  if (releaseIgnoresDataDir(
    environment: environment,
    define: dataDirDefine,
    releaseMode: kReleaseMode,
  )) {
    debugPrint(
      '$kDataDirVariable ignored: a release build always uses the normal '
      'locations. Use a debug or profile build for isolated data.',
    );
  }
  if (isolation == null) {
    if (!isOff(seed)) {
      debugPrint(
        '$kSeedFromLiveVariable ignored: this run uses the release '
        "app's data.",
      );
    }
    return null;
  }

  final releaseStore = SharedPreferencesStorePlatform.instance;
  final releasePrefsFile = await _releasePrefsFile(paths);
  Future<Map<String, Object>> releasePrefs() =>
      readReleasePreferences(store: releaseStore, file: releasePrefsFile);

  final List<String> notes;
  try {
    final release = await _releaseLocations(
      paths,
      await _orNull(releasePrefs) ?? const {},
    );
    // Before anything is written there.
    await refuseReleaseData(
      isolation: isolation,
      release: release,
      environment: environment,
    );
    refuseForeignFolder(isolation: isolation, release: release);
    final libraries = releaseLibrariesOf(release, environment);
    setReleaseLibraries(libraries);
    final prefs = await FileSharedPreferencesStore.open(
      isolation.sharedPreferencesPath,
    );
    await refuseChosenReleaseLibrary(
      isolation: isolation,
      isolatedPrefs: await prefs.getAll(),
    );
    // Only from here on: startup has just looked.
    setReleaseLibraries(
      libraries,
      lookUpAgain: () async => releaseLibrariesOf(
        await _releaseLocations(paths, await releasePrefs()),
        environment,
      ),
    );
    // Before the swap below: the copy reads the release app's locations.
    final seedNote = await seedLibrary(
      seed: seed,
      isolation: isolation,
      isolatedPrefs: prefs,
      environment: environment,
      releasePrefs: releasePrefs,
      releaseDocuments: paths.getApplicationDocumentsPath,
      openBookmark: SecurityScopedBookmarkService.isSupported
          ? (bookmark) async =>
                (await SecurityScopedBookmarkService.resolveBookmark(
                  Uint8List.fromList(bookmark),
                ))?.path
          : null,
      closeBookmark:
          SecurityScopedBookmarkService.stopAccessingSecurityScopedResource,
      locateBookmark: _locateBookmark,
    );
    final portNote = await seedAgentPort(prefs, isolation.root);
    final secureKeyPrefix = await secureKeyPrefixOf(isolation.root);
    notes = ['Using isolated data at ${isolation.root}', ?seedNote, portNote];

    PathProviderPlatform.instance = IsolatedPathProvider(
      isolation: isolation,
      delegate: paths,
    );
    IOOverrides.global = IsolatedTempOverrides(isolation.tempPath);
    SharedPreferencesStorePlatform.instance = prefs;
    FlutterSecureStoragePlatform.instance = PrefixedSecureStorage(
      prefix: secureKeyPrefix,
      delegate: FlutterSecureStoragePlatform.instance,
    );
    if (HostPlatform.isMacOS) {
      GoogleSignInPlatform.instance = IsolatedGoogleSignIn();
    }
  } on DataIsolationException {
    rethrow;
  } catch (e, stackTrace) {
    Error.throwWithStackTrace(
      DataIsolationException(
        'Could not set up the isolated data folder ${isolation.root}: $e',
      ),
      stackTrace,
    );
  }
  setActiveDataIsolation(isolation);
  return DataIsolationReport(isolation, notes);
}

Future<T?> _orNull<T>(Future<T?> Function() lookup) async {
  try {
    return await lookup();
  } catch (_) {
    return null;
  }
}

/// The file the release app's preferences are in, where they are in one.
Future<String?> _releasePrefsFile(PathProviderPlatform paths) async {
  if (!HostPlatform.isWindows && !HostPlatform.isLinux) return null;
  final support = await _orNull(paths.getApplicationSupportPath);
  return support == null ? null : p.join(support, 'shared_preferences.json');
}

Future<String?> _locateBookmark(List<int> bookmark) =>
    SecurityScopedBookmarkService.locateBookmark(Uint8List.fromList(bookmark));

/// The release app's library where the macOS bookmark in its [prefs] leads
/// now, if any.
Future<String?> _movedDatabase(Map<String, Object> prefs) => _orNull(() async {
  final bookmark = releaseFolderBookmark(prefs);
  if (bookmark == null) return null;
  final folder = await _locateBookmark(bookmark).timeout(folderProbeTimeout);
  return folder == null
      ? null
      : p.join(folder, DatabaseLocationService.databaseFilename);
});

/// The release app's folders and, by its preferences [prefs], its library. A
/// lookup that fails (no platform has them all) leaves its location out: a
/// named data folder has to work where the release app's cannot be found.
Future<ReleaseLocations> _releaseLocations(
  PathProviderPlatform paths,
  Map<String, Object> prefs,
) async {
  final documents = await _orNull(paths.getApplicationDocumentsPath);
  return ReleaseLocations(
    support: await _orNull(paths.getApplicationSupportPath),
    documents: documents,
    temp: await _orNull(paths.getTemporaryPath),
    cache: await _orNull(paths.getApplicationCachePath),
    library: await _orNull(paths.getLibraryPath),
    database: documents == null
        ? null
        : releaseDatabasePath(
            releasePrefs: prefs,
            releaseDocumentsPath: documents,
          ),
    movedDatabase: await _movedDatabase(prefs),
  );
}

// coverage:ignore-end
