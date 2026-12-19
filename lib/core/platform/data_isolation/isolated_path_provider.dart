import 'dart:io';

import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:submersion/core/platform/data_isolation/data_isolation_config.dart';

/// Answers every app-owned folder from [isolation]. Downloads and Android
/// external storage belong to the user, so they come from [delegate].
class IsolatedPathProvider extends PathProviderPlatform {
  IsolatedPathProvider({required this.isolation, required this.delegate});

  final DataIsolation isolation;
  final PathProviderPlatform delegate;

  @override
  Future<String?> getApplicationSupportPath() async =>
      _created(isolation.supportPath);

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      _created(isolation.documentsPath);

  @override
  Future<String?> getTemporaryPath() async => _created(isolation.tempPath);

  @override
  Future<String?> getApplicationCachePath() async =>
      _created(isolation.cachePath);

  @override
  Future<String?> getLibraryPath() async => _created(isolation.libraryPath);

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

  static String _created(String path) {
    Directory(path).createSync(recursive: true);
    return path;
  }
}
