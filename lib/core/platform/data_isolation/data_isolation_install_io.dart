import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'package:submersion/core/platform/data_isolation/data_isolation_config.dart';
import 'package:submersion/core/platform/data_isolation/file_shared_preferences_store.dart';
import 'package:submersion/core/platform/data_isolation/isolated_path_provider.dart';
import 'package:submersion/core/platform/host_platform.dart';

/// Decides whether this process keeps its data apart from the release app
/// and, if so, routes every app-owned location to its root.
///
/// Must be the first thing every entry point does (the app, a pop-out
/// window's engine, a background task), before anything reads a directory,
/// shared preferences or secure storage: whatever ran earlier would have
/// used the release app's live data. Returns the isolation it installed, or
/// null when the run uses the normal locations.
///
/// Startup wiring that never runs under test; the parts it wires are tested
/// on their own.
// coverage:ignore-start
Future<DataIsolation?> installDataIsolation() async {
  final existing = activeDataIsolation;
  if (existing != null) return existing;

  // The release folder below comes over a platform channel on some
  // platforms. Registering the platform's path_provider and
  // shared_preferences classes first means the ones installed below replace
  // them rather than the other way round.
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();

  final delegate = PathProviderPlatform.instance;
  String? devDefaultRoot;
  if (!kReleaseMode && HostPlatform.isDesktop) {
    final releaseSupport = await delegate.getApplicationSupportPath();
    if (releaseSupport != null) {
      devDefaultRoot = devDefaultDataRoot(releaseSupport);
    }
  }

  final isolation = resolveDataIsolation(
    environment: HostPlatform.environment,
    define: dataDirDefine,
    liveDataDefine: liveDataDefine,
    releaseMode: kReleaseMode,
    desktop: HostPlatform.isDesktop,
    devDefaultRoot: devDefaultRoot,
  );
  if (isolation == null) return null;

  PathProviderPlatform.instance = IsolatedPathProvider(
    isolation: isolation,
    delegate: delegate,
  );
  SharedPreferencesStorePlatform.instance =
      await FileSharedPreferencesStore.open(isolation.sharedPreferencesPath);
  setActiveDataIsolation(isolation);
  return isolation;
}

// coverage:ignore-end
