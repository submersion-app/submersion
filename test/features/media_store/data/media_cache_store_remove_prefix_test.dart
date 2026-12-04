import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';

/// Every entry under a key prefix, removed at once (issue #5332): a Photos
/// row's tile thumbnails are kept one per size, under its row's prefix, and
/// deleting the row has to reach all of them.
void main() {
  late LocalCacheDatabase db;
  late Directory root;
  late MediaCacheStore cache;

  setUp(() async {
    db = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    root = await Directory.systemTemp.createTemp('cache_remove_prefix');
    cache = MediaCacheStore(database: db, root: root);
  });

  tearDown(() async {
    await db.close();
    await root.delete(recursive: true);
  });

  Future<void> putThumb(String key) async {
    final source = File(p.join(root.path, 'src-$key'));
    await source.writeAsBytes([1, 2, 3]);
    await cache.put(
      key,
      MediaCacheKind.thumb,
      source,
      extension: MediaCacheStore.thumbExtension,
    );
  }

  test('removes every entry under the prefix and only those', () async {
    await putThumb('ab12400x400');
    await putThumb('ab12800x800');
    await putThumb('ab34800x800');

    await cache.removeWithPrefix('ab12', MediaCacheKind.thumb);

    expect(await cache.peekThumb('ab12400x400'), isNull);
    expect(await cache.peekThumb('ab12800x800'), isNull);
    expect(await cache.peekThumb('ab34800x800'), isNotNull);
    expect(await cache.totalBytes(MediaCacheKind.thumb), 3);
  });

  test('leaves other kinds alone', () async {
    final source = File(p.join(root.path, 'src-original'));
    await source.writeAsBytes([1, 2, 3]);
    await cache.put('ab12original', MediaCacheKind.original, source);

    await cache.removeWithPrefix('ab12', MediaCacheKind.thumb);

    expect(
      await cache.contains('ab12original', MediaCacheKind.original),
      isTrue,
    );
  });

  test('takes a prefix literally, not as a pattern', () async {
    await putThumb('ab12800x800');

    await cache.removeWithPrefix('a%', MediaCacheKind.thumb);
    await cache.removeWithPrefix('a_', MediaCacheKind.thumb);

    expect(await cache.peekThumb('ab12800x800'), isNotNull);
  });
}
