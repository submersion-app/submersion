import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media_store/data/kept_copies_lookup.dart';
import 'package:submersion/features/media_store/data/kept_copy_store.dart';

const _hash = 'ab12cd34';

MediaItem _item({
  MediaType type = MediaType.video,
  String? hash = _hash,
  DateTime? uploaded,
  DateTime? compressed,
}) => MediaItem(
  id: 'm1',
  mediaType: type,
  sourceType: MediaSourceType.platformGallery,
  takenAt: DateTime(2026),
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
  contentHash: hash,
  remoteUploadedAt: uploaded,
  remoteCompressedUploadedAt: compressed,
);

void main() {
  late Directory temp;
  late LocalCacheDatabase db;
  late KeptCopyStore store;
  late KeptCopiesLookup lookup;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('kept_lookup_test');
    db = LocalCacheDatabase(NativeDatabase.memory());
    store = KeptCopyStore(
      database: db,
      root: Directory(p.join(temp.path, 'kept')),
    );
    lookup = KeptCopiesLookup(store: () async => store);
  });

  tearDown(() async {
    await db.close();
    await temp.delete(recursive: true);
  });

  Future<void> keep({bool thumb = false, int? version}) async {
    final file = File(p.join(temp.path, 'src${thumb ? 't' : 'f'}'));
    await file.writeAsString(thumb ? 'poster' : 'movie');
    await store.put(
      _hash,
      file,
      thumb: thumb,
      extension: 'mov',
      sourceVersion: version,
    );
  }

  test('an item with no hash is never kept', () async {
    await keep();

    expect(await lookup.find(_item(hash: null), thumbnail: false), isNull);
  });

  test('a kept original plays as the original, from this device', () async {
    await keep();

    final data = await lookup.find(
      _item(uploaded: DateTime(2026)),
      thumbnail: false,
    );

    expect(data, isA<FileData>());
    final file = data! as FileData;
    expect(await file.file.readAsString(), 'movie');
    expect(file.servedFrom, ServedFrom.storeCache);
    expect(file.servedTier, ServedTier.original);
  });

  test('a kept rendition is served as one while it is current', () async {
    await keep(version: 2000);

    final current = await lookup.find(
      _item(compressed: DateTime.fromMillisecondsSinceEpoch(2000)),
      thumbnail: false,
    );
    final stale = await lookup.find(
      _item(compressed: DateTime.fromMillisecondsSinceEpoch(3000)),
      thumbnail: false,
    );

    expect((current! as FileData).servedTier, ServedTier.rendition);
    expect(stale, isNull);
  });

  test(
    'a stale kept rendition is not served though an original exists',
    () async {
      await keep(version: 2000);

      final stale = await lookup.find(
        _item(
          uploaded: DateTime(2026),
          compressed: DateTime.fromMillisecondsSinceEpoch(3000),
        ),
        thumbnail: false,
      );

      expect(stale, isNull);
    },
  );

  test("a video's thumbnail is its kept poster", () async {
    await keep();
    await keep(thumb: true);

    final data = await lookup.find(_item(), thumbnail: true) as FileData?;

    expect(await data!.file.readAsString(), 'poster');
    expect(data.isPoster, isTrue);
    expect(data.servedTier, ServedTier.thumbnail);
  });

  test('a video with no kept poster has no thumbnail here', () async {
    await keep();

    expect(await lookup.find(_item(), thumbnail: true), isNull);
  });

  test('a photo with no kept thumbnail shows the kept photo', () async {
    await keep();

    final data =
        await lookup.find(
              _item(type: MediaType.photo, uploaded: DateTime(2026)),
              thumbnail: true,
            )
            as FileData?;

    expect(await data!.file.readAsString(), 'movie');
    expect(data.isPoster, isFalse);
  });

  test('no kept pool finds nothing', () async {
    final none = KeptCopiesLookup(store: () async => null);

    expect(await none.find(_item(), thumbnail: false), isNull);
  });
}
