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

  test("Directory.systemTemp is the isolated run's own folder", () {
    final shared = Directory.systemTemp.path;
    IOOverrides.runWithIOOverrides(() {
      expect(Directory.systemTemp.path, isolation.tempPath);
      // Callers make their files in it without making it first.
      final made = Directory.systemTemp.createTempSync('probe_');
      expect(p.isWithin(isolation.tempPath, made.path), isTrue);
    }, IsolatedTempOverrides(isolation.tempPath));
    expect(Directory.systemTemp.path, shared);
  });

  group('pruneStaleTemp', () {
    late Directory temp;

    setUp(() {
      temp = Directory(isolation.tempPath)..createSync(recursive: true);
    });

    test('removes files unchanged for longer than the limit, keeps the '
        'rest', () {
      final old = File(p.join(temp.path, 'old.bin'))..writeAsStringSync('o');
      final fresh = File(p.join(temp.path, 'fresh.bin'))
        ..writeAsStringSync('f');
      final now = DateTime.now();
      old.setLastModifiedSync(now.subtract(const Duration(days: 4)));

      // Only the modified time can be set from Dart; see the next test.
      pruneStaleTemp(temp.path, touchedAt: (stat) => stat.modified);

      expect(old.existsSync(), isFalse);
      expect(fresh.existsSync(), isTrue);
    });

    test('keeps a copy made just now of an old file', () {
      // File.copy keeps the source's modified time on Apple platforms and
      // Windows, so another run's copy can look as old as its source.
      final copy = File(p.join(temp.path, 'picked.db'))..writeAsStringSync('c');
      copy.setLastModifiedSync(
        DateTime.now().subtract(const Duration(days: 40)),
      );

      pruneStaleTemp(temp.path);
      expect(copy.existsSync(), isTrue);

      pruneStaleTemp(
        temp.path,
        now: DateTime.now().add(const Duration(days: 4)),
      );
      expect(copy.existsSync(), isFalse);
    });

    test('removes a stale folder with what is in it', () {
      final folder = Directory(p.join(temp.path, 'transcode'))..createSync();
      File(p.join(folder.path, 'part.mp4')).writeAsStringSync('x');

      // A folder's own time cannot be set from Dart: look from four days on.
      pruneStaleTemp(
        temp.path,
        now: DateTime.now().add(const Duration(days: 4)),
      );

      expect(folder.existsSync(), isFalse);
    });

    test('keeps a folder in which something deeper changed lately', () {
      // A folder's own times stay as they are when a file further down
      // changes, as when a document already opened once is opened again.
      final page = Directory(p.join(temp.path, 'documents', 'page'))
        ..createSync(recursive: true);
      final now = DateTime.now().add(const Duration(days: 4));
      final opened = File(p.join(page.path, 'manual.pdf'))
        ..writeAsStringSync('x')
        ..setLastModifiedSync(now);

      pruneStaleTemp(temp.path, now: now);
      expect(opened.existsSync(), isTrue);

      pruneStaleTemp(temp.path, now: now.add(const Duration(days: 4)));
      expect(temp.listSync(), isEmpty);
    });

    test('a missing folder is left alone', () {
      pruneStaleTemp(p.join(temp.path, 'missing'));
    });
  });
}
