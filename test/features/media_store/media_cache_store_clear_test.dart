import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';

/// A pool directory into which a thumbnail lands while it is being deleted,
/// which is what makes the recursive delete fail.
class _FileLandsDuringDelete implements Directory {
  _FileLandsDuringDelete(this._real, this._landing);

  final Directory _real;
  final File _landing;

  @override
  String get path => _real.path;

  @override
  Future<bool> exists() => _real.exists();

  @override
  Stream<FileSystemEntity> list({
    bool recursive = false,
    bool followLinks = true,
  }) => _real.list(recursive: recursive, followLinks: followLinks);

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) async {
    await _real.delete(recursive: recursive);
    // Outside the override, or the pool in the file's path is this class.
    await Zone.root.run(() async {
      await _landing.parent.create(recursive: true);
      await _landing.writeAsBytes([1, 2, 3]);
    });
    throw FileSystemException('Directory not empty', path);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A pool directory that cannot be deleted whole and whose [_blocked] folder
/// cannot be listed, the error naming [_errorPath].
class _FolderCannotBeListed implements Directory {
  _FolderCannotBeListed(this._real, this._blocked, this._errorPath);

  final Directory _real;
  final Directory _blocked;
  final String _errorPath;

  @override
  String get path => _real.path;

  @override
  Future<bool> exists() => _real.exists();

  @override
  Stream<FileSystemEntity> list({
    bool recursive = false,
    bool followLinks = true,
  }) => Stream.multi((controller) async {
    final entities = await _real
        .list(recursive: recursive, followLinks: followLinks)
        .where((entity) => !p.isWithin(_blocked.path, entity.path))
        .toList();
    entities.forEach(controller.add);
    controller.addError(
      FileSystemException('Directory listing failed', _errorPath),
    );
    await controller.close();
  });

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) async =>
      throw FileSystemException('Deletion failed', path);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Emptying a thumbnail pool that does not go quietly (issue #6008). File
/// permissions stand in for a file held open on Windows: both make a delete
/// fail while the file stays.
void main() {
  late LocalCacheDatabase db;
  late Directory root;
  late MediaCacheStore cache;

  String key(int shard) =>
      '${shard.toRadixString(16).padLeft(2, '0')}${'0' * 62}';
  Directory shardOf(int shard) =>
      Directory(p.join(root.path, 'thumbs', key(shard).substring(0, 2)));

  void chmod(String mode, Directory dir) {
    final result = Process.runSync('chmod', [mode, dir.path]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
  }

  /// Applies [mode] to [dir] and puts it back, so the folder can be removed.
  void restrict(String mode, Directory dir) {
    chmod(mode, dir);
    addTearDown(() => chmod('755', dir));
  }

  Future<File> putThumb(int shard, {int size = 10}) async {
    final staged = await cache.stagingFile();
    await staged.writeAsBytes(List.filled(size, 7), flush: true);
    return cache.put(
      key(shard),
      MediaCacheKind.thumb,
      staged,
      extension: 'jpg',
    );
  }

  setUp(() async {
    db = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    root = await Directory.systemTemp.createTemp('media_cache_clear_test');
    // Before the permission teardowns, which run last in, first out.
    addTearDown(() async {
      await db.close();
      await root.delete(recursive: true);
    });
    cache = MediaCacheStore(database: db, root: root, thumbsCapBytes: 1000);
  });

  group('with a file that cannot be removed', () {
    test('every other file still goes', () async {
      final files = [for (var i = 0; i < 20; i++) await putThumb(i)];
      restrict('555', shardOf(7));

      final result = await cache.clear(MediaCacheKind.thumb);

      expect(result.complete, isFalse);
      expect(
        [
          for (final f in files)
            if (f.existsSync()) f.path,
        ],
        [files[7].path],
      );
    });

    test('the survivor stays counted, and is not reported as freed', () async {
      for (var i = 0; i < 5; i++) {
        await putThumb(i);
      }
      restrict('555', shardOf(3));

      final result = await cache.clear(MediaCacheKind.thumb);

      expect(result.freedBytes, 40);
      expect(await cache.totalBytes(MediaCacheKind.thumb), 10);
      expect(await cache.get(key(3), MediaCacheKind.thumb), isNotNull);
    });

    test('a later clear takes it and frees its bytes', () async {
      await putThumb(3);
      chmod('555', shardOf(3));
      await cache.clear(MediaCacheKind.thumb);
      chmod('755', shardOf(3));

      final result = await cache.clear(MediaCacheKind.thumb);

      expect(result.complete, isTrue);
      expect(result.freedBytes, 10);
      expect(await cache.totalBytes(MediaCacheKind.thumb), 0);
    });

    test('eviction passes over it, and a new thumbnail is still '
        'stored', () async {
      final stuck = await putThumb(1);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final next = await putThumb(2);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      restrict('555', shardOf(1));
      final tight = MediaCacheStore(
        database: db,
        root: root,
        thumbsCapBytes: 20,
      );
      final staged = await tight.stagingFile();
      await staged.writeAsBytes(List.filled(10, 7));

      final added = await tight.put(
        key(3),
        MediaCacheKind.thumb,
        staged,
        extension: 'jpg',
      );

      expect(await added.exists(), isTrue);
      expect(await stuck.exists(), isTrue);
      expect(await next.exists(), isFalse);
      expect(await cache.totalBytes(MediaCacheKind.thumb), 20);
    });

    test('eviction past it never takes the file just stored', () async {
      await putThumb(1, size: 15);
      restrict('555', shardOf(1));
      final tight = MediaCacheStore(
        database: db,
        root: root,
        thumbsCapBytes: 20,
      );
      final staged = await tight.stagingFile();
      await staged.writeAsBytes(List.filled(10, 7));

      final added = await tight.put(
        key(2),
        MediaCacheKind.thumb,
        staged,
        extension: 'jpg',
      );

      expect(await added.exists(), isTrue);
      expect(await tight.get(key(2), MediaCacheKind.thumb), isNotNull);
    });
  }, skip: Platform.isWindows ? 'needs POSIX permissions' : false);

  /// Empties five ten-byte thumbnails with shard 2's folder unlistable, the
  /// listing error naming [errorPath].
  Future<PoolClearResult> clearWithUnlistedFolder(String errorPath) async {
    for (var i = 0; i < 5; i++) {
      await putThumb(i);
    }
    final poolPath = p.join(root.path, 'thumbs');
    final blocked = shardOf(2);
    return IOOverrides.runZoned(
      () => cache.clear(MediaCacheKind.thumb),
      createDirectory: (path) {
        final real = Zone.root.run(() => Directory(path));
        return path == poolPath
            ? _FolderCannotBeListed(real, blocked, errorPath)
            : real;
      },
    );
  }

  test('a folder named by its search pattern, as on Windows, keeps its '
      'files counted', () async {
    final result = await clearWithUnlistedFolder(p.join(shardOf(2).path, '*'));

    expect(result.complete, isFalse);
    expect(result.freedBytes, 40);
    expect(await cache.totalBytes(MediaCacheKind.thumb), 10);
  });

  test('a listing error that names no folder of the pool still keeps the '
      'files not seen counted', () async {
    final result = await clearWithUnlistedFolder('Invalid path');

    expect(result.complete, isFalse);
    expect(result.freedBytes, 40);
    expect(await cache.totalBytes(MediaCacheKind.thumb), 10);
  });

  test('a folder that cannot be read is not taken for an empty one', () async {
    for (var i = 0; i < 5; i++) {
      await putThumb(i);
    }
    restrict('000', shardOf(2));

    final result = await cache.clear(MediaCacheKind.thumb);

    expect(result.complete, isFalse);
    expect(result.freedBytes, 40);
    expect(await cache.totalBytes(MediaCacheKind.thumb), 10);
  }, skip: Platform.isWindows ? 'needs POSIX permissions' : false);

  test('a thumbnail that lands during the clear is not one that could not be '
      'removed', () async {
    await putThumb(1);
    final poolPath = p.join(root.path, 'thumbs');
    final landing = File(p.join(shardOf(2).path, '${key(2)}.jpg'));

    final result = await IOOverrides.runZoned(
      () => cache.clear(MediaCacheKind.thumb),
      createDirectory: (path) {
        final real = Zone.root.run(() => Directory(path));
        return path == poolPath ? _FileLandsDuringDelete(real, landing) : real;
      },
    );

    expect(result.complete, isTrue);
    expect(result.freedBytes, 10);
  });
}
