import 'dart:io';

import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:submersion/core/platform/data_isolation/data_isolation_config.dart';

/// A `path_provider` platform that answers every app-owned directory from a
/// [DataIsolation] root and passes the rest through to [delegate].
///
/// Installed as `PathProviderPlatform.instance`, it covers every
/// `getApplicationSupportDirectory()`, `getApplicationDocumentsDirectory()`,
/// `getTemporaryDirectory()`, `getApplicationCacheDirectory()` and
/// `getLibraryDirectory()` call in the app and in every plugin that goes
/// through `path_provider` (the Windows secure-storage file, the image and
/// tile caches). The user's Downloads folder and Android external storage are
/// not app-owned, so they still come from [delegate].
///
/// Each directory is created on first use, as the native platforms do.
class IsolatedPathProvider extends PathProviderPlatform {
  IsolatedPathProvider({required this.isolation, required this.delegate});

  final DataIsolation isolation;
  final PathProviderPlatform delegate;

  @override
  Future<String?> getApplicationSupportPath() async =>
      _ensure(isolation.supportPath);

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      _ensure(isolation.documentsPath);

  @override
  Future<String?> getTemporaryPath() async => _ensure(isolation.tempPath);

  @override
  Future<String?> getApplicationCachePath() async =>
      _ensure(isolation.cachePath);

  @override
  Future<String?> getLibraryPath() async => _ensure(isolation.libraryPath);

  @override
  Future<String?> getDownloadsPath() => delegate.getDownloadsPath();

  @override
  Future<String?> getExternalStoragePath() => delegate.getExternalStoragePath();

  @override
  Future<List<String>?> getExternalCachePaths() =>
      delegate.getExternalCachePaths();

  @override
  Future<List<String>?> getExternalStoragePaths({StorageDirectory? type}) =>
      delegate.getExternalStoragePaths(type: type);

  String _ensure(String path) {
    Directory(path).createSync(recursive: true);
    return path;
  }
}
