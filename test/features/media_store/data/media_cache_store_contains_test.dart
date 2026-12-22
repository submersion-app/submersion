import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';

/// Whether an entry is cached, asked without touching it (issue #5127): a
/// Find species run that downloads only to look notes what was there.
void main() {
  late LocalCacheDatabase db;
  late Directory root;
  late MediaCacheStore cache;

  setUp(() async {
    db = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    root = await Directory.systemTemp.createTemp('cache_contains');
    cache = MediaCacheStore(database: db, root: root);
  });

  tearDown(() async {
    await db.close();
    await root.delete(recursive: true);
  });

  Future<void> put(String hash, MediaCacheKind kind) async {
    final source = File(p.join(root.path, 'src-$hash-${kind.name}'));
    await source.writeAsBytes([1, 2, 3]);
    await cache.put(hash, kind, source);
  }

  test('says what is cached, by hash and kind', () async {
    expect(await cache.contains('h1', MediaCacheKind.original), isFalse);

    await put('h1', MediaCacheKind.original);

    expect(await cache.contains('h1', MediaCacheKind.original), isTrue);
    expect(await cache.contains('h1', MediaCacheKind.rendition), isFalse);
    expect(await cache.contains('h2', MediaCacheKind.original), isFalse);
  });

  test('an entry whose file the system evicted is not there', () async {
    await put('h1', MediaCacheKind.original);
    final file = await cache.get('h1', MediaCacheKind.original);
    await file!.delete();

    expect(await cache.contains('h1', MediaCacheKind.original), isFalse);
  });

  test('a removed entry is no longer there', () async {
    await put('h1', MediaCacheKind.rendition);

    await cache.remove('h1', MediaCacheKind.rendition);

    expect(await cache.contains('h1', MediaCacheKind.rendition), isFalse);
  });
}
