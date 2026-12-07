import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media_store/data/offline_copy_candidates.dart';

const _store = 'store-1';
const _me = 'device-me';
const _peer = 'device-peer';

class _SelectCounter extends QueryInterceptor {
  int selects = 0;

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    selects++;
    return super.runSelect(executor, statement, args);
  }
}

void main() {
  late AppDatabase db;
  late _SelectCounter counter;
  late OfflineCopyCandidates candidates;

  setUp(() {
    counter = _SelectCounter();
    db = AppDatabase(
      NativeDatabase.memory(
        setup: registerAppSqlFunctions,
      ).interceptWith(counter),
    );
    candidates = OfflineCopyCandidates(db: db);
  });

  tearDown(() => db.close());

  var serial = 0;

  Future<void> row({
    String? id,
    String type = 'video',
    String? hash,
    int? uploaded = 1000,
    int? compressed,
    int? thumb,
    String? storeId,
    String? origin = _peer,
    String source = 'platformGallery',
    bool orphaned = false,
    int? takenAt,
    int createdAt = 0,
    String? filename = 'clip.mov',
    int? size,
    int? compressedSize,
  }) {
    final n = serial++;
    return db
        .into(db.media)
        .insert(
          MediaCompanion.insert(
            id: id ?? 'm$n',
            filePath: '/m$n',
            fileType: Value(type),
            contentHash: Value(hash ?? 'hash$n'),
            remoteUploadedAt: Value(uploaded),
            remoteCompressedUploadedAt: Value(compressed),
            remoteThumbUploadedAt: Value(thumb),
            remoteStoreId: Value(storeId),
            originDeviceId: Value(origin),
            sourceType: Value(source),
            isOrphaned: Value(orphaned),
            takenAt: Value(takenAt),
            originalFilename: Value(filename),
            contentSizeBytes: Value(size),
            compressedSizeBytes: Value(compressedSize),
            createdAt: createdAt,
            updatedAt: 0,
          ),
        );
  }

  Future<List<KeepCandidate>> wanted({
    bool videos = true,
    bool photos = false,
  }) => candidates.wanted(
    videos: videos,
    photos: photos,
    storeId: _store,
    deviceId: _me,
  );

  test(
    'a video uploaded from another device is wanted as an original',
    () async {
      await row(id: 'v', hash: 'aa11', thumb: 5);

      final found = await wanted();

      expect(found.single.mediaId, 'v');
      expect(found.single.contentHash, 'aa11');
      expect(found.single.type, MediaType.video);
      expect(found.single.rendition, isFalse);
      expect(
        found.single.storeStamp,
        DateTime.fromMillisecondsSinceEpoch(1000),
      );
      expect(found.single.hasThumb, isTrue);
      expect(found.single.originalFilename, 'clip.mov');
    },
  );

  test('a row with only a compressed copy is wanted as a rendition', () async {
    await row(uploaded: null, compressed: 2000);

    final found = await wanted();

    expect(found.single.rendition, isTrue);
    expect(found.single.storeStamp, DateTime.fromMillisecondsSinceEpoch(2000));
  });

  test(
    'nothing in the store, no hash, or a document is never wanted',
    () async {
      await row(uploaded: null);
      await db
          .into(db.media)
          .insert(
            MediaCompanion.insert(
              id: 'nohash',
              filePath: '/x',
              fileType: const Value('video'),
              remoteUploadedAt: const Value(1),
              createdAt: 0,
              updatedAt: 0,
            ),
          );
      await row(type: 'document');

      expect(await wanted(photos: true), isEmpty);
    },
  );

  test(
    'a copy stamped by another store is not wanted, an unstamped one is',
    () async {
      await row(id: 'other', storeId: 'other-store');
      await row(id: 'mine', storeId: _store);
      await row(id: 'legacy');

      expect((await wanted()).map((c) => c.mediaId).toSet(), {
        'mine',
        'legacy',
      });
    },
  );

  test("this device's own file is not wanted until it is orphaned", () async {
    await row(id: 'local', origin: _me, source: 'localFile');
    await row(id: 'gallery', origin: _me);
    await row(id: 'orphan', origin: _me, source: 'localFile', orphaned: true);
    await row(id: 'legacy', origin: null, source: 'localFile');
    await row(id: 'store', origin: _me, source: 'mediaStore');

    expect((await wanted()).map((c) => c.mediaId).toSet(), {
      'orphan',
      'legacy',
      'store',
    });
  });

  test(
    'a hash this device holds locally is not wanted through another row',
    () async {
      await row(id: 'local', hash: 'same', origin: _me);
      await row(id: 'peer', hash: 'same');

      expect(await wanted(), isEmpty);
    },
  );

  test('rows sharing a hash are one candidate, the newest row', () async {
    await row(id: 'older', hash: 'same', takenAt: 10);
    await row(id: 'newer', hash: 'same', takenAt: 20);

    final found = await wanted();

    expect(found.single.mediaId, 'newer');
  });

  test('photos only when asked, and each type by its switch', () async {
    await row(id: 'v');
    await row(id: 'p', type: 'photo', filename: 'a.jpg');

    expect((await wanted()).map((c) => c.mediaId), ['v']);
    expect((await wanted(videos: false, photos: true)).map((c) => c.type), [
      MediaType.photo,
    ]);
    expect(await wanted(videos: false), isEmpty);
  });

  test('newest taken first, falling back to when it was added', () async {
    await row(id: 'old', takenAt: 100);
    await row(id: 'new', takenAt: 300);
    await row(id: 'undated', createdAt: 200);

    expect((await wanted()).map((c) => c.mediaId), ['new', 'undated', 'old']);
  });

  test('typesOfHashes covers every photo and video with a hash', () async {
    await row(hash: 'v1');
    await row(hash: 'p1', type: 'photo');
    await row(hash: 'd1', type: 'document');

    expect(await candidates.typesOfHashes(), {
      'v1': MediaType.video,
      'p1': MediaType.photo,
    });
  });

  test('eligibleHashes lists distinct wanted hashes per type', () async {
    await row(hash: 'v1');
    await row(hash: 'v1');
    await row(hash: 'v2');
    await row(hash: 'p1', type: 'photo');
    await row(hash: 'v3', storeId: 'other');

    final hashes = await candidates.eligibleHashes(
      storeId: _store,
      deviceId: _me,
    );

    expect(hashes.videos, {'v1', 'v2'});
    expect(hashes.photos, {'p1'});
  });

  test('15,000 items cost one statement', () async {
    await db.batch((batch) {
      for (var i = 0; i < 15000; i++) {
        batch.insert(
          db.media,
          MediaCompanion.insert(
            id: 'bulk$i',
            filePath: '/b$i',
            fileType: Value(i.isEven ? 'video' : 'photo'),
            contentHash: Value('bulkhash$i'),
            remoteUploadedAt: const Value(1),
            originDeviceId: const Value(_peer),
            takenAt: Value(i),
            createdAt: 0,
            updatedAt: 0,
          ),
        );
      }
    });
    counter.selects = 0;

    final found = await wanted(photos: true);

    expect(found, hasLength(15000));
    expect(found.first.mediaId, 'bulk14999');
    expect(counter.selects, 1);
  });

  test('changes emits when a thumbnail arrives on an existing row', () async {
    await row(id: 'r1');
    final events = <void>[];
    final sub = candidates.changes().listen(events.add);
    addTearDown(sub.cancel);
    await pumpEventQueue();
    final before = events.length;

    await (db.update(db.media)..where((t) => t.id.equals('r1'))).write(
      const MediaCompanion(remoteThumbUploadedAt: Value(77)),
    );
    await pumpEventQueue();

    expect(events.length, greaterThan(before));
  });

  test('changes emits when a row arrives', () async {
    final events = <void>[];
    final sub = candidates.changes().listen(events.add);
    addTearDown(sub.cancel);
    await pumpEventQueue();
    final before = events.length;

    await row();
    await pumpEventQueue();

    expect(events.length, greaterThan(before));
  });

  test(
    'keepable covers rows any store stamped, or none, but not local ones',
    () async {
      await row(hash: 'other', storeId: 'old-store');
      await row(hash: 'unstamped', uploaded: null);
      await row(hash: 'mine', origin: _me, source: 'localFile');
      await row(hash: 'photo', type: 'photo');

      expect(
        await candidates.keepable(videos: true, photos: false, deviceId: _me),
        {'other', 'unstamped'},
      );
    },
  );

  test('changes emits when a row is relinked to this device', () async {
    await row(id: 'r1');
    final events = <void>[];
    final sub = candidates.changes().listen(events.add);
    addTearDown(sub.cancel);
    await pumpEventQueue();
    final before = events.length;

    await (db.update(db.media)..where((t) => t.id.equals('r1'))).write(
      const MediaCompanion(
        sourceType: Value('localFile'),
        originDeviceId: Value(_me),
        updatedAt: Value(5),
      ),
    );
    await pumpEventQueue();

    expect(events.length, greaterThan(before));
  });

  test(
    "a row with no filename takes another row's for the store key",
    () async {
      await row(id: 'older', hash: 'same', takenAt: 1, filename: 'clip.mov');
      await row(id: 'newer', hash: 'same', takenAt: 2, filename: null);

      final found = (await wanted()).single;

      expect(found.mediaId, 'newer');
      expect(found.originalFilename, 'clip.mov');
    },
  );

  group('storage limit (review follow-up)', () {
    test('a candidate carries the size of what the store holds', () async {
      await row(hash: 'orig', size: 500, compressedSize: 90);
      await row(
        hash: 'rend',
        uploaded: null,
        compressed: 2000,
        size: 800,
        compressedSize: 120,
      );
      await row(hash: 'unsized');

      final wanted = {
        for (final c in await candidates.wanted(
          videos: true,
          photos: false,
          storeId: _store,
          deviceId: _me,
        ))
          c.contentHash: c.sizeBytes,
      };

      expect(wanted, {'orig': 500, 'rend': 120, 'unsized': null});
    });

    test('a hash takes a size another of its rows knows', () async {
      await row(hash: 'h', takenAt: 2);
      await row(hash: 'h', takenAt: 1, size: 700);

      final wanted = await candidates.wanted(
        videos: true,
        photos: false,
        storeId: _store,
        deviceId: _me,
      );

      expect(wanted.single.sizeBytes, 700);
    });

    test('a taken time reads as the wall clock it was stored as', () async {
      final taken = DateTime.utc(2025, 3, 3, 23, 30);
      await row(hash: 'h', takenAt: taken.millisecondsSinceEpoch);

      final ranked = await candidates.keepableNewestFirst(
        videos: true,
        photos: false,
        deviceId: _me,
      );

      expect(ranked.single.at, taken);
      expect(ranked.single.at.isUtc, isTrue);
    });

    test('keepable hashes iterate newest first', () async {
      await row(hash: 'old', takenAt: 1);
      await row(hash: 'new', takenAt: 3);
      await row(hash: 'mid', takenAt: 2, storeId: 'another-store');
      await row(hash: 'undated', createdAt: 0);

      final keepable = await candidates.keepable(
        videos: true,
        photos: false,
        deviceId: _me,
      );

      expect(keepable.toList(), ['new', 'mid', 'old', 'undated']);
    });
  });
}
