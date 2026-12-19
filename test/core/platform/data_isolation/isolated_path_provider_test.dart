import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:submersion/core/platform/data_isolation/data_isolation_config.dart';
import 'package:submersion/core/platform/data_isolation/isolated_path_provider.dart';

/// Stands in for the platform: every answer names the release app's folders.
class _ReleaseFolders extends PathProviderPlatform {
  _ReleaseFolders(this.root);

  final String root;

  @override
  Future<String?> getApplicationSupportPath() async => p.join(root, 'support');
  @override
  Future<String?> getApplicationDocumentsPath() async => p.join(root, 'docs');
  @override
  Future<String?> getTemporaryPath() async => p.join(root, 'tmp');
  @override
  Future<String?> getApplicationCachePath() async => p.join(root, 'cache');
  @override
  Future<String?> getLibraryPath() async => p.join(root, 'lib');
  @override
  Future<String?> getDownloadsPath() async => p.join(root, 'Downloads');
  @override
  Future<String?> getExternalStoragePath() async => p.join(root, 'external');
  @override
  Future<List<String>?> getExternalCachePaths() async => [
    p.join(root, 'external-cache'),
  ];
  @override
  Future<List<String>?> getExternalStoragePaths({
    StorageDirectory? type,
  }) async => [p.join(root, 'external-${type?.name}')];
}

void main() {
  late Directory sandbox;
  late DataIsolation isolation;
  late IsolatedPathProvider provider;
  late String releaseRoot;

  setUp(() async {
    sandbox = await Directory.systemTemp.createTemp('data_isolation_paths_');
    releaseRoot = p.join(sandbox.path, 'release');
    isolation = DataIsolation(p.join(sandbox.path, 'dev'));
    provider = IsolatedPathProvider(
      isolation: isolation,
      delegate: _ReleaseFolders(releaseRoot),
    );
  });

  tearDown(() async {
    if (sandbox.existsSync()) await sandbox.delete(recursive: true);
  });

  test('every app-owned folder comes from the isolated root', () async {
    final answers = {
      'support': await provider.getApplicationSupportPath(),
      'documents': await provider.getApplicationDocumentsPath(),
      'temp': await provider.getTemporaryPath(),
      'cache': await provider.getApplicationCachePath(),
      'library': await provider.getLibraryPath(),
    };
    expect(answers, {
      'support': isolation.supportPath,
      'documents': isolation.documentsPath,
      'temp': isolation.tempPath,
      'cache': isolation.cachePath,
      'library': isolation.libraryPath,
    });
    for (final path in answers.values) {
      expect(p.isWithin(releaseRoot, path!), isFalse, reason: path);
    }
  });

  test('each app-owned folder exists once it has been asked for', () async {
    final support = await provider.getApplicationSupportPath();
    final temp = await provider.getTemporaryPath();
    expect(Directory(support!).existsSync(), isTrue);
    expect(Directory(temp!).existsSync(), isTrue);
  });

  test('folders the user owns still come from the platform', () async {
    expect(await provider.getDownloadsPath(), p.join(releaseRoot, 'Downloads'));
    expect(
      await provider.getExternalStoragePath(),
      p.join(releaseRoot, 'external'),
    );
    expect(await provider.getExternalCachePaths(), [
      p.join(releaseRoot, 'external-cache'),
    ]);
    expect(
      await provider.getExternalStoragePaths(type: StorageDirectory.pictures),
      [p.join(releaseRoot, 'external-pictures')],
    );
  });
}
