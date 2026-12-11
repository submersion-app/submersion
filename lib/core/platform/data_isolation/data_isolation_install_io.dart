import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'package:submersion/core/platform/data_isolation/data_isolation_config.dart';
import 'package:submersion/core/platform/data_isolation/file_shared_preferences_store.dart';
import 'package:submersion/core/platform/data_isolation/isolated_path_provider.dart';
import 'package:submersion/core/platform/host_platform.dart';

/// Routes folders and preferences to the isolated folder, if this run has
/// one. Every entry point calls it before it touches any storage.
// coverage:ignore-start
Future<DataIsolation?> installDataIsolation() async {
  if (activeDataIsolation case final active?) return active;

  // Register the platform plugins first, so ours replace them.
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();

  final platform = PathProviderPlatform.instance;
  final devBuild = !kReleaseMode && HostPlatform.isDesktop;
  final releaseSupport = devBuild
      ? await platform.getApplicationSupportPath()
      : null;

  final isolation = resolveDataIsolation(
    environment: HostPlatform.environment,
    define: dataDirDefine,
    liveDataDefine: liveDataDefine,
    releaseMode: kReleaseMode,
    desktop: HostPlatform.isDesktop,
    devDefaultRoot: releaseSupport == null
        ? null
        : devDefaultDataRoot(releaseSupport),
  );
  if (isolation == null) return null;

  PathProviderPlatform.instance = IsolatedPathProvider(
    isolation: isolation,
    delegate: platform,
  );
  SharedPreferencesStorePlatform.instance =
      await FileSharedPreferencesStore.open(isolation.sharedPreferencesPath);
  setActiveDataIsolation(isolation);
  return isolation;
}

// coverage:ignore-end
