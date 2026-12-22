import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/media_store/data/kept_copy_store.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';

const _hash = 'ab12cd34ef';
const _other = 'cd99ee00ff';

void main() {
  late Directory temp;
  late LocalCacheDatabase db;
  late Directory root;
  late KeptCopyStore store;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('kept_copy_store_test');
    db = LocalCacheDatabase(NativeDatabase.memory());
    root = Directory(p.join(temp.path, 'media_kept'));
    store = KeptCopyStore(database: db, root: root);
  });

  tearDown(() async {
    await db.close();
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  Future<File> source(String name, [String contents = 'bytes']) async {
    final file = File(p.join(temp.path, 'src', name));
    await file.parent.create(recursive: true);
    return file.writeAsString(contents);
  }

  test('put then find returns the file under the kept root', () async {
    final put = await store.put(
      _hash,
      await source('a'),
      thumb: false,
      extension: 'mp4',
    );

    final found = await store.find(_hash, thumb: false);

    expect(found?.path, put.path);
    expect(p.isWithin(root.path, found!.path), isTrue);
    expect(found.path, endsWith('$_hash.mp4'));
    expect(await found.readAsString(), 'bytes');
  });

  test('anyKept answers from the index alone', () async {
    expect(await KeptCopyStore.anyKept(db), isFalse);

    await store.put(_hash, await source('a'), thumb: true);

    expect(await KeptCopyStore.anyKept(db), isTrue);
  });

  test('a thumb is kept apart from the full copy', () async {
    await store.put(_hash, await source('a', 'full'), thumb: false);
    await store.put(_hash, await source('t', 'thumb'), thumb: true);

    expect(
      await (await store.find(_hash, thumb: true))!.readAsString(),
      'thumb',
    );
    expect(
      await (await store.find(_hash, thumb: false))!.readAsString(),
      'full',
    );
    expect(await store.keptHashes(), {_hash});
    expect(await store.keptThumbHashes(), {_hash});
  });

  test("a thumb's upload stamp reads back apart from the copy's", () async {
    await store.put(_hash, await source('a', 'full'), thumb: false);
    await store.put(
      _hash,
      await source('t', 'thumb'),
      thumb: true,
      sourceVersion: 2000,
    );

    expect(await store.keptThumbVersions(), {_hash: 2000});
    expect(await store.keptVersions(), {_hash: null});
  });

  test('a dangling row reads as missing and is dropped', () async {
    final file = await store.put(_hash, await source('a'), thumb: false);
    await file.delete();

    expect(await store.find(_hash, thumb: false), isNull);
    expect(await store.keptHashes(), isEmpty);
  });

  test('a copy older than freshAfter reads as missing and stays', () async {
    await store.put(_hash, await source('a'), thumb: false, sourceVersion: 100);

    final stale = await store.find(
      _hash,
      thumb: false,
      freshAfter: DateTime.fromMillisecondsSinceEpoch(200),
    );
    final fresh = await store.find(
      _hash,
      thumb: false,
      freshAfter: DateTime.fromMillisecondsSinceEpoch(100),
    );

    expect(stale, isNull);
    expect(fresh, isNotNull);
    expect(await store.keptVersions(), {_hash: 100});
  });

  test('remove deletes both kinds, files and rows', () async {
    final full = await store.put(_hash, await source('a'), thumb: false);
    final thumb = await store.put(_hash, await source('t'), thumb: true);
    await store.put(_other, await source('b'), thumb: false);

    await store.remove(_hash);

    expect(full.existsSync(), isFalse);
    expect(thumb.existsSync(), isFalse);
    expect(await store.keptHashes(), {_other});
    expect((await store.sizes()).keys, [_other]);
  });

  test('sizes and totalBytes sum both kinds', () async {
    await store.put(_hash, await source('a', '12345'), thumb: false);
    await store.put(_hash, await source('t', '12'), thumb: true);
    await store.put(_other, await source('b', '1'), thumb: false);

    expect(await store.sizes(), {_hash: 7, _other: 1});
    expect(await store.totalBytes(), 8);
  });

  test('a partial lives under the root, and discarding deletes it', () async {
    final partial = await store.partialFile(_hash);
    await partial.writeAsString('half');

    expect(p.isWithin(root.path, partial.path), isTrue);
    expect(await store.partialHashes(), {_hash});

    await store.discardPartial(_hash);

    expect(partial.existsSync(), isFalse);
    expect(await store.partialHashes(), isEmpty);
  });

  test(
    'clearAll removes copies, rows and partials but keeps the root',
    () async {
      await store.put(_hash, await source('a'), thumb: false);
      await (await store.partialFile(_other)).writeAsString('half');

      await store.clearAll();

      expect(await store.keptHashes(), isEmpty);
      expect(await store.partialHashes(), isEmpty);
      expect(root.existsSync(), isTrue);
      expect(root.listSync(), isEmpty);
    },
  );

  test('dropMissing removes rows whose file has gone', () async {
    final gone = await store.put(_hash, await source('a'), thumb: false);
    await store.put(_other, await source('b'), thumb: false);
    await gone.delete();

    expect(await store.dropMissing(), 1);
    expect(await store.keptHashes(), {_other});
  });

  group('promoteFrom', () {
    late MediaCacheStore cache;

    setUp(() {
      cache = MediaCacheStore(
        database: db,
        root: Directory(p.join(temp.path, 'media_cache')),
      );
    });

    test('moves a cached original into the pool', () async {
      await cache.put(
        _hash,
        MediaCacheKind.original,
        await source('o'),
        extension: 'mov',
      );

      final moved = await store.promoteFrom(
        cache,
        _hash,
        rendition: false,
        extension: 'mov',
      );

      expect(moved, isTrue);
      expect(await cache.contains(_hash, MediaCacheKind.original), isFalse);
      expect(await cache.totalBytes(MediaCacheKind.original), 0);
      final kept = await store.find(_hash, thumb: false);
      expect(kept?.path, endsWith('$_hash.mov'));
    });

    test('a stale cached rendition is not promoted', () async {
      await cache.put(
        _hash,
        MediaCacheKind.rendition,
        await source('r'),
        sourceVersion: 100,
      );

      final moved = await store.promoteFrom(
        cache,
        _hash,
        rendition: true,
        sourceVersion: 200,
      );

      expect(moved, isFalse);
      expect(await store.keptHashes(), isEmpty);
    });

    test('nothing cached promotes nothing', () async {
      expect(await store.promoteFrom(cache, _hash, rendition: false), isFalse);
    });
  });

  group('the media cache leaves kept rows alone', () {
    test('eviction under a tiny originals cap', () async {
      final cache = MediaCacheStore(
        database: db,
        root: Directory(p.join(temp.path, 'media_cache')),
        originalsCapBytes: 1,
      );
      await store.put(_hash, await source('k', 'kept bytes'), thumb: false);

      await cache.put(
        _other,
        MediaCacheKind.original,
        await source('o', 'original bytes'),
      );

      expect(await store.find(_hash, thumb: false), isNotNull);
    });

    test('clearing and sweeping the cache', () async {
      final cache = MediaCacheStore(
        database: db,
        root: Directory(p.join(temp.path, 'media_cache')),
      );
      await store.put(_hash, await source('k'), thumb: false);
      await store.put(_hash, await source('t'), thumb: true);

      for (final kind in MediaCacheKind.values) {
        await cache.clear(kind);
      }
      await cache.dropMissingEntries();

      expect(await store.find(_hash, thumb: false), isNotNull);
      expect(await store.find(_hash, thumb: true), isNotNull);
    });
  });
}
