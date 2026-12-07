import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/media/data/resolvers/disk_media_store_fetches.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media_store/data/kept_copy_store.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';

import '../../../../helpers/in_memory_media_object_store.dart';

const _hash = 'ab12cd34';

MediaItem _item({DateTime? compressed}) => MediaItem(
  id: 'm1',
  mediaType: MediaType.video,
  sourceType: MediaSourceType.platformGallery,
  originalFilename: 'clip.mov',
  takenAt: DateTime(2026),
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
  contentHash: _hash,
  remoteUploadedAt: DateTime(2026),
  remoteCompressedUploadedAt: compressed,
);

/// Kept copies are read before the media cache and the store (issue #5443).
void main() {
  late Directory temp;
  late LocalCacheDatabase db;
  late InMemoryMediaObjectStore store;
  late KeptCopyStore kept;
  late DiskMediaStoreFetches fetches;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('disk_fetches_test');
    db = LocalCacheDatabase(NativeDatabase.memory());
    store = InMemoryMediaObjectStore()
      ..failNextWith = Exception('the store must not be asked');
    kept = KeptCopyStore(database: db, root: Directory(p.join(temp.path, 'k')));
    fetches = DiskMediaStoreFetches(
      store: store,
      cache: MediaCacheStore(
        database: db,
        root: Directory(p.join(temp.path, 'c')),
      ),
      kept: () async => kept,
    );
  });

  tearDown(() async {
    await db.close();
    await temp.delete(recursive: true);
  });

  Future<void> keep(String contents, {bool thumb = false, int? version}) async {
    final file = File(p.join(temp.path, 'src$contents'));
    await file.writeAsString(contents);
    await kept.put(
      _hash,
      file,
      thumb: thumb,
      extension: 'mov',
      sourceVersion: version,
    );
  }

  test('original serves the kept copy without asking the store', () async {
    await keep('movie');

    final data = await fetches.original(_item(), _hash) as FileData?;

    expect(await data!.file.readAsString(), 'movie');
    expect(data.servedFrom, ServedFrom.storeCache);
    expect(store.getFileKeys, isEmpty);
  });

  test('a kept rendition is not served as the original', () async {
    await keep('small', version: 5);
    store.failNextWith = null;

    expect(await fetches.original(_item(), _hash), isNull);
    expect(store.getFileKeys, hasLength(1));
  });

  test('rendition serves a current kept rendition', () async {
    await keep('small', version: 5);

    final data =
        await fetches.rendition(
              _item(compressed: DateTime.fromMillisecondsSinceEpoch(5)),
              _hash,
            )
            as FileData?;

    expect(await data!.file.readAsString(), 'small');
    expect(data.servedTier, ServedTier.rendition);
  });

  test('thumb serves the kept poster', () async {
    await keep('poster', thumb: true);

    final data =
        await fetches.thumb(_item(), _hash, isPoster: true) as FileData?;

    expect(await data!.file.readAsString(), 'poster');
    expect(data.isPoster, isTrue);
  });

  test('thumb skips a kept poster older than the version asked for', () async {
    await keep('poster', thumb: true, version: 1000);

    await fetches.thumb(
      _item(),
      _hash,
      freshAfter: DateTime.fromMillisecondsSinceEpoch(2000),
      isPoster: true,
    );

    expect(store.getFileKeys, hasLength(1));
  });

  test('thumb serves a kept poster as new as the version asked for', () async {
    await keep('poster', thumb: true, version: 2000);

    final data =
        await fetches.thumb(
              _item(),
              _hash,
              freshAfter: DateTime.fromMillisecondsSinceEpoch(2000),
              isPoster: true,
            )
            as FileData?;

    expect(await data!.file.readAsString(), 'poster');
    expect(store.getFileKeys, isEmpty);
  });
}
