import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/media/data/services/gallery_disk_thumbnails.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';

/// Photos thumbnails kept in the media cache's thumbnail pool (issue #5332),
/// so a tile scrolled back into view, or shown again after a restart, is a
/// file read rather than another photo library request.
void main() {
  late LocalCacheDatabase db;
  late Directory root;
  late MediaCacheStore store;
  late GalleryDiskThumbnails thumbs;

  setUp(() async {
    db = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    root = await Directory.systemTemp.createTemp('gallery_disk_thumbs');
    store = MediaCacheStore(database: db, root: root);
    thumbs = GalleryDiskThumbnails(store: () async => store);
  });

  tearDown(() async {
    await db.close();
    await root.delete(recursive: true);
  });

  MediaItem item({String id = 'm1', String assetId = 'asset-1'}) => MediaItem(
    id: id,
    mediaType: MediaType.photo,
    sourceType: MediaSourceType.platformGallery,
    platformAssetId: assetId,
    takenAt: DateTime(2026),
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  final jpeg = Uint8List.fromList([0xFF, 0xD8, 1, 2, 3, 0xFF, 0xD9]);

  group('keyFor', () {
    test('is 64 hex characters, the same for the same request', () {
      final key = GalleryDiskThumbnails.keyFor(item(), 800, 800);
      expect(key, matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(GalleryDiskThumbnails.keyFor(item(), 800, 800), key);
    });

    test('differs by size, row and asset', () {
      final key = GalleryDiskThumbnails.keyFor(item(), 800, 800);
      expect(GalleryDiskThumbnails.keyFor(item(), 400, 400), isNot(key));
      expect(
        GalleryDiskThumbnails.keyFor(item(id: 'm2'), 800, 800),
        isNot(key),
      );
      // A relinked row points at another photo: its old picture must not
      // be found.
      expect(
        GalleryDiskThumbnails.keyFor(item(assetId: 'asset-2'), 800, 800),
        isNot(key),
      );
    });
  });

  test('a stored thumbnail is found again with its bytes', () async {
    expect(await thumbs.cached(item(), 800, 800), isNull);

    final written = await thumbs.put(item(), 800, 800, jpeg);

    expect(written, isNotNull);
    final found = await thumbs.cached(item(), 800, 800);
    expect(found, isNotNull);
    expect(found!.path, written!.path);
    expect(await found.readAsBytes(), jpeg);
    // Counted against the diver's disk cache size like every thumbnail.
    expect(await store.totalBytes(MediaCacheKind.thumb), jpeg.length);
  });

  test('a thumbnail at one size is not served for another', () async {
    await thumbs.put(item(), 800, 800, jpeg);

    expect(await thumbs.cached(item(), 1600, 1600), isNull);
  });

  test('is found by a fresh instance, as after a restart', () async {
    await thumbs.put(item(), 800, 800, jpeg);

    final later = GalleryDiskThumbnails(store: () async => store);

    expect(await later.cached(item(), 800, 800), isNotNull);
  });

  test('remove deletes every size this session stored or found', () async {
    await thumbs.put(item(), 400, 400, jpeg);
    await thumbs.put(item(), 800, 800, jpeg);
    await thumbs.put(item(id: 'm2'), 800, 800, jpeg);

    await thumbs.remove(item());

    expect(await thumbs.cached(item(), 400, 400), isNull);
    expect(await thumbs.cached(item(), 800, 800), isNull);
    expect(await thumbs.cached(item(id: 'm2'), 800, 800), isNotNull);
  });

  test('remove reaches a thumbnail a fresh instance only found', () async {
    await thumbs.put(item(), 800, 800, jpeg);
    final later = GalleryDiskThumbnails(store: () async => store);
    await later.cached(item(), 800, 800);

    await later.remove(item());

    expect(await later.cached(item(), 800, 800), isNull);
  });

  group('never throws', () {
    late GalleryDiskThumbnails broken;

    setUp(() {
      broken = GalleryDiskThumbnails(
        store: () async => throw StateError('no cache database'),
      );
    });

    test('a lookup is a miss', () async {
      expect(await broken.cached(item(), 800, 800), isNull);
    });

    test('a write is null', () async {
      expect(await broken.put(item(), 800, 800, jpeg), isNull);
    });

    test('a removal does nothing', () async {
      await broken.remove(item());
    });
  });

  test('empty bytes are not stored', () async {
    expect(await thumbs.put(item(), 800, 800, Uint8List(0)), isNull);
    expect(await thumbs.cached(item(), 800, 800), isNull);
  });
}
