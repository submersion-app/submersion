import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Size;

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/core/services/media_store/store_keys.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/library_photo_check.dart';
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/services/media_source_resolver.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/domain/value_objects/verify_result.dart';
import 'package:submersion/features/media_store/data/full_copy_removal_processor.dart';
import 'package:submersion/features/media_store/data/library_full_copies_repository.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';
import 'package:submersion/features/media_store/data/media_transfer_queue_repository.dart';
import 'package:submersion/features/media_store/data/thumbnail_generator.dart';
import 'package:submersion/features/media_store/domain/library_thumbnail_rule.dart';

import '../../helpers/in_memory_media_object_store.dart';
import '../../helpers/test_database.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR4nGNgAAIAAAUAAXpe'
  'qz8AAAAASUVORK5CYII=',
);

class _Gallery implements MediaSourceResolver {
  bool posterMissing = false;

  @override
  MediaSourceType get sourceType => MediaSourceType.platformGallery;

  @override
  bool canResolveOnThisDevice(MediaItem item) => true;

  @override
  Future<MediaSourceData> resolve(MediaItem item) =>
      throw StateError('a removal must not read an original');

  @override
  Future<MediaSourceData> resolveThumbnail(
    MediaItem item, {
    required Size target,
  }) async => posterMissing
      ? const UnavailableData(kind: UnavailableKind.notFound)
      : BytesData(bytes: _png);

  @override
  Future<VerifyResult> verify(MediaItem item) async => VerifyResult.available;
}

/// Deletes a cloud copy only when every check passes (issue #5815).
void main() {
  const hash = 'aabbccdd';
  final original = StoreKeys.objectKey(hash, extension: 'jpg');
  final rendition = StoreKeys.renditionKey(hash, ext: 'jpg');
  final thumb = StoreKeys.thumbKey(hash);

  late AppDatabase db;
  late LocalCacheDatabase cacheDb;
  late Directory root;
  late MediaRepository media;
  late MediaTransferQueueRepository queue;
  late InMemoryMediaObjectStore store;
  late _Gallery gallery;
  late LibraryThumbnailRule rule;
  late LibraryPresence presence;
  late bool takesOver;
  late bool agreed;
  late bool maySend;
  late bool mayDelete;
  var guardsTaken = 0;
  late FullCopyRemovalProcessor processor;
  late String me;
  final checked = <String>[];
  void Function()? whileChecking;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await setUpTestDatabase();
    me = await SyncRepository().getDeviceId();
    cacheDb = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    root = await Directory.systemTemp.createTemp('removal_test');
    media = MediaRepository();
    queue = MediaTransferQueueRepository(database: cacheDb);
    store = InMemoryMediaObjectStore();
    gallery = _Gallery();
    rule = LibraryThumbnailRule(
      apple: true,
      deviceId: me,
      library: PhotoLibraryKind.apple,
    );
    presence = LibraryPresence.present;
    takesOver = true;
    agreed = true;
    maySend = true;
    mayDelete = true;
    guardsTaken = 0;
    checked.clear();
    whileChecking = null;
    processor = FullCopyRemovalProcessor(
      queue: queue,
      store: store,
      storeId: 's1',
      mediaRepository: media,
      copies: LibraryFullCopiesRepository(),
      thumbnails: ThumbnailGenerator(
        registry: MediaSourceResolverRegistry({
          MediaSourceType.platformGallery: gallery,
        }),
        cache: MediaCacheStore(database: cacheDb, root: root),
      ),
      rule: () async => rule,
      presence: (item, rule) async {
        checked.add(item.id);
        whileChecking?.call();
        return presence;
      },
      takesOver: () async => takesOver,
      agreed: () async => agreed,
      maySendThumbnail: () async => maySend,
      deleteGuard: () async {
        guardsTaken++;
        return () => mayDelete;
      },
    );
    store.objects[original] = [1, 2, 3];
    store.objects[rendition] = [4, 5];
    store.objects[thumb] = [6];
  });

  tearDown(() async {
    await cacheDb.close();
    await root.delete(recursive: true);
    await tearDownTestDatabase();
  });

  Future<String> add({
    MediaSourceType source = MediaSourceType.platformGallery,
    String filename = 'reef.jpg',
    MediaType type = MediaType.photo,
    int? uploaded = 1000,
    int? compressed,
    int? thumbStamp = 1000,
    String storeId = 's1',
  }) async {
    final row = await media.createMedia(
      MediaItem(
        id: '',
        mediaType: type,
        sourceType: source,
        platformAssetId: 'asset',
        filePath: '/photos/reef.jpg',
        originalFilename: filename,
        contentHash: hash,
        takenAt: DateTime(2026),
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
    await (db.update(db.media)..where((m) => m.id.equals(row.id))).write(
      MediaCompanion(
        originDeviceId: Value(me),
        contentHash: const Value(hash),
        remoteStoreId: Value(storeId),
        remoteUploadedAt: Value(uploaded),
        remoteCompressedUploadedAt: Value(compressed),
        remoteThumbUploadedAt: Value(thumbStamp),
      ),
    );
    return row.id;
  }

  Future<MediaTransferQueueEntry> run(
    String id, {
    List<String> strays = const [],
  }) async {
    await queue.enqueueRemovals(
      [(mediaId: id, contentHash: hash)],
      strayKeys: {id: strays},
    );
    final entry = (await queue.allForTesting()).lastWhere(
      (r) => r.mediaId == id,
    );
    await processor.process(entry);
    return (await queue.allForTesting()).firstWhere((r) => r.id == entry.id);
  }

  /// A removal that no longer applies leaves the queue: finished, it would
  /// read as a copy removed.
  Future<void> expectDropped(
    String id, {
    List<String> strays = const [],
  }) async {
    await queue.enqueueRemovals(
      [(mediaId: id, contentHash: hash)],
      strayKeys: {id: strays},
    );
    await processor.process((await queue.allForTesting()).single);
    expect(await queue.allForTesting(), isEmpty);
  }

  Future<MediaItem> read(String id) async => (await media.getMediaById(id))!;

  void expectAllKept(MediaItem item) {
    expect(store.objects.keys, containsAll([original, rendition]));
    expect(item.remoteUploadedAt, isNotNull);
  }

  test('removes the full copies and keeps the thumbnail', () async {
    final id = await add(compressed: 1000);

    final entry = await run(id);

    expect(entry.state, 'done');
    expect(copyKeptReason(entry), isNull);
    expect(store.objects.keys, [thumb]);
    final item = await read(id);
    expect(item.remoteUploadedAt, isNull);
    expect(item.remoteCompressedUploadedAt, isNull);
    expect(item.remoteThumbUploadedAt, isNotNull);
  });

  test('a video goes with its rendition', () async {
    store.objects
      ..remove(original)
      ..remove(rendition);
    store.objects[StoreKeys.objectKey(hash, extension: 'mov')] = [1];
    store.objects[StoreKeys.renditionKey(hash, ext: 'mp4')] = [2];
    await run(
      await add(filename: 'reef.mov', type: MediaType.video, compressed: 1),
    );
    expect(store.objects.keys, [thumb]);
  });

  test('a photo not in the library keeps its copy, and says why', () async {
    final id = await add();
    presence = LibraryPresence.notFound;
    var entry = await run(id);
    expect(entry.state, 'done');
    expect(copyKeptReason(entry), CopyKept.notFound);
    expectAllKept(await read(id));

    presence = LibraryPresence.unknown;
    entry = await run(id);
    expect(copyKeptReason(entry), CopyKept.noAccess);
    expectAllKept(await read(id));

    presence = LibraryPresence.changed;
    entry = await run(id);
    expect(copyKeptReason(entry), CopyKept.changed);
    expectAllKept(await read(id));
  });

  // A phone short of space cannot copy a large video to look at it.
  test('a photo that could not be read is tried again', () async {
    final id = await add();
    whileChecking = () => throw StateError('no space left');
    final entry = await run(id);
    expect(entry.state, 'pending');
    expect(entry.attempts, 1);
    expect(entry.errorMessage, contains('no space left'));
    expect(copyKeptReason(entry), isNull);
    expectAllKept(await read(id));

    whileChecking = null;
    await processor.process(entry);
    expect(store.objects.keys, [thumb]);
  });

  test('a switch turned off since leaves every copy', () async {
    final id = await add();
    rule = LibraryThumbnailRule.off;

    await expectDropped(id);
    expect(checked, isEmpty);
    expectAllKept(await read(id));
  });

  test('a switch turned off during the library check does too', () async {
    final id = await add();
    whileChecking = () => rule = LibraryThumbnailRule.off;

    await expectDropped(id);
    expect(checked, [id]);
    expectAllKept(await read(id));
  });

  // Another device turned the shared switch off and on and kept the copies:
  // the switch this device reads is on all along.
  test('a removal no longer agreed to leaves every copy', () async {
    final id = await add();
    agreed = false;

    await expectDropped(id);
    expect(checked, isEmpty);
    expectAllKept(await read(id));
  });

  test('an agreement that ends during the library check does too', () async {
    final id = await add();
    whileChecking = () => agreed = false;

    await expectDropped(id);
    expect(checked, [id]);
    expectAllKept(await read(id));
  });

  test('an item deleted since is left to the delete job', () async {
    final id = await add();
    await db.delete(db.media).go();

    await expectDropped(id);
    expect(store.objects.keys, containsAll([original, rendition, thumb]));
  });

  test('a row whose copy is in another store is left alone', () async {
    final id = await add(storeId: 'other');

    await expectDropped(id);
    expectAllKept(await read(id));
  });

  test('a device whose store the library left removes nothing', () async {
    final id = await add();
    takesOver = false;

    await expectDropped(id);
    expectAllKept(await read(id));
  });

  test('a missing thumbnail is made and sent first', () async {
    store.objects.remove(thumb);
    final id = await add(thumbStamp: null);

    expect((await run(id)).state, 'done');
    expect(store.objects.keys, [thumb]);
    expect((await read(id)).remoteThumbUploadedAt, isNotNull);
  });

  test(
    'a thumbnail gone from the store waits when it may not be sent',
    () async {
      store.objects.remove(thumb);
      // On record, so the gate let the removal through over cellular.
      final id = await add();
      maySend = false;

      var entry = await run(id);
      expect(entry.state, 'pending');
      expect(entry.attempts, 0);
      expect(entry.nextAttemptAt, isNotNull);
      expect(store.objects.keys, unorderedEquals([original, rendition]));
      expectAllKept(await read(id));

      maySend = true;
      await processor.process(entry);
      entry = (await queue.allForTesting()).single;
      expect(entry.state, 'done');
      expect(store.objects.keys, [thumb]);
    },
  );

  test('nothing is sent for one that has its thumbnail', () async {
    maySend = false;
    expect((await run(await add())).state, 'done');
    expect(store.objects.keys, [thumb]);
  });

  // Making and sending a thumbnail takes time, and an Android gallery may
  // save an edit over the photo meanwhile.
  test('a photo edited while its thumbnail is sent keeps its copy', () async {
    store.objects.remove(thumb);
    final id = await add(thumbStamp: null);
    whileChecking = () {
      if (store.objects.containsKey(thumb)) presence = LibraryPresence.changed;
    };

    final entry = await run(id);
    expect(copyKeptReason(entry), CopyKept.changed);
    expect(checked, [id, id]);
    expectAllKept(await read(id));
  });

  group('a full copy of other bytes uploaded since', () {
    final newer = StoreKeys.objectKey('ffee', extension: 'jpg');
    final newerThumb = StoreKeys.thumbKey('ffee');

    Future<void> replaceBytes(String id) =>
        (db.update(db.media)..where((m) => m.id.equals(id))).write(
          const MediaCompanion(contentHash: Value('ffee')),
        );

    setUp(() {
      store.objects[newer] = [7];
      store.objects[newerThumb] = [8];
    });

    test('is not what was agreed to', () async {
      final id = await add();
      await queue.enqueueRemovals([(mediaId: id, contentHash: hash)]);
      await replaceBytes(id);

      await processor.process((await queue.allForTesting()).single);
      expect(await queue.allForTesting(), isEmpty);
      expect(checked, isEmpty);
      expect(store.objects.keys, containsAll([original, newer]));
      expect((await read(id)).remoteUploadedAt, isNotNull);
    });

    test('ends the removal when it arrives during the check', () async {
      final id = await add();
      final pending = <Future<void>>[];
      whileChecking = () => pending.add(replaceBytes(id));

      await expectDropped(id);
      await Future.wait(pending);
      expect(store.objects.keys, containsAll([original, newer]));
    });

    test('is safe from the retry of a removal that failed', () async {
      final id = await add();
      store.failDeleteWith = Exception('store said no');
      final entry = await run(id);
      expect(entry.state, 'pending');
      await replaceBytes(id);

      await processor.process(entry);
      expect(await queue.allForTesting(), isEmpty);
      expect(store.objects.keys, containsAll([original, newer]));
    });
  });

  test('a thumbnail in the store but not on record is recorded', () async {
    final id = await add(thumbStamp: null);

    await run(id);
    expect((await read(id)).remoteThumbUploadedAt, isNotNull);
    expect(store.objects.keys, [thumb]);
  });

  test('without a thumbnail nothing goes, and it is tried again', () async {
    store.objects.remove(thumb);
    gallery.posterMissing = true;
    final id = await add();

    final entry = await run(id);
    expect(entry.state, 'pending');
    expect(entry.attempts, 1);
    expect(entry.errorMessage, contains('thumbnail'));
    expectAllKept(await read(id));
  });

  test('the same bytes linked from a file keep the copy', () async {
    final id = await add();
    final file = await add(source: MediaSourceType.localFile);

    expect((await run(id)).state, 'done');
    expect(store.objects.keys, containsAll([original, rendition, thumb]));
    // The library item no longer claims a full copy: the file does.
    expect((await read(id)).remoteUploadedAt, isNull);
    expect((await read(file)).remoteUploadedAt, isNotNull);
  });

  test('a file still waiting to upload the same bytes keeps it too', () async {
    final id = await add();
    await add(source: MediaSourceType.localFile, uploaded: null);

    await expectDropped(id);
    // On record as well, or nothing would offer to remove it later.
    expectAllKept(await read(id));
  });

  // One photo linked as .jpg and .jpeg has an original under each name, and
  // whoever needs the bytes needs only its own.
  group('another item needs the same bytes under another name', () {
    final theirs = StoreKeys.objectKey(hash, extension: 'jpeg');

    Future<String> addFile({int? uploaded = 1000, int? compressed}) => add(
      source: MediaSourceType.localFile,
      filename: 'reef.jpeg',
      uploaded: uploaded,
      compressed: compressed,
    );

    test('a copy of its own goes, and theirs stays', () async {
      store.objects[theirs] = [1, 2, 3];
      final id = await add();
      final file = await addFile();

      expect((await run(id)).state, 'done');
      expect(store.objects.keys, unorderedEquals([theirs, rendition, thumb]));
      expect((await read(id)).remoteUploadedAt, isNull);
      expect((await read(file)).remoteUploadedAt, isNotNull);
    });

    test('not when the photo is edited while theirs is looked up', () async {
      store.objects[theirs] = [1, 2, 3];
      final id = await add();
      await addFile();
      store.onHead = (key) {
        if (key == theirs) presence = LibraryPresence.changed;
      };

      expect(copyKeptReason(await run(id)), CopyKept.changed);
      expectAllKept(await read(id));
    });

    test('not when theirs is gone from the store', () async {
      final id = await add();
      await addFile();

      await expectDropped(id);
      expectAllKept(await read(id));
    });

    test('not while theirs is still to be sent', () async {
      store.objects[theirs] = [1, 2, 3];
      final id = await add();
      await addFile(uploaded: null);

      await expectDropped(id);
      expectAllKept(await read(id));
    });

    test('the one they share stays, and is theirs', () async {
      store.objects[theirs] = [1, 2, 3];
      final id = await add(compressed: 1000);
      final file = await addFile(uploaded: null, compressed: 1000);

      expect((await run(id)).state, 'done');
      expect(store.objects.keys, unorderedEquals([theirs, rendition, thumb]));
      final item = await read(id);
      expect(item.remoteUploadedAt, isNull);
      expect(item.remoteCompressedUploadedAt, isNull);
      expect((await read(file)).remoteCompressedUploadedAt, isNotNull);
    });
  });

  test('nothing is looked at while a sync runs, and all wait', () async {
    final id = await add(compressed: 1000);
    final other = await add();
    await queue.enqueueRemovals([(mediaId: other, contentHash: hash)]);
    mayDelete = false;

    final entry = await run(id);
    expect(entry.state, 'pending');
    expect(entry.attempts, 0);
    expect(checked, isEmpty);
    expect(
      (await queue.allForTesting()).map((r) => r.nextAttemptAt),
      everyElement(isNotNull),
    );
    expectAllKept(await read(id));
  });

  test('the guard is taken before the item is read', () async {
    await run(await add());
    expect(guardsTaken, 1);
  });

  test('a sync that starts during the library check deletes nothing', () async {
    final id = await add(compressed: 1000);
    whileChecking = () => mayDelete = false;

    expect((await run(id)).state, 'pending');
    expect(checked, [id]);
    expectAllKept(await read(id));
  });

  // The stamps are cleared after a call to the store, by which time a sync
  // may have put other ones in their place.
  group('a record that arrives while the original is deleted', () {
    Future<MediaItem> removeWhile(MediaCompanion change) async {
      final id = await add();
      store.onDelete = (key) async {
        if (key != original) return;
        await (db.update(
          db.media,
        )..where((m) => m.id.equals(id))).write(change);
      };
      await queue.enqueueRemovals([(mediaId: id, contentHash: hash)]);
      await processor.process((await queue.allForTesting()).single);
      expect(store.objects.keys, isNot(contains(original)));
      return read(id);
    }

    test('of other bytes stands', () async {
      final item = await removeWhile(
        const MediaCompanion(
          contentHash: Value('ffee'),
          remoteUploadedAt: Value(2000),
        ),
      );
      expect(item.contentHash, 'ffee');
      expect(item.remoteUploadedAt, isNotNull);
    });

    test('of a copy in another store stands', () async {
      final item = await removeWhile(
        const MediaCompanion(remoteStoreId: Value('s2')),
      );
      expect(item.remoteUploadedAt, isNotNull);
    });

    test('of a later upload stands', () async {
      final item = await removeWhile(
        const MediaCompanion(remoteUploadedAt: Value(2000)),
      );
      expect(item.remoteUploadedAt, isNotNull);
    });
  });

  test('a thumbnail sent is not put on record for other bytes', () async {
    final id = await add(thumbStamp: null);
    store.objects.remove(thumb);
    store.onPut = (key) => (db.update(db.media)..where((m) => m.id.equals(id)))
        .write(const MediaCompanion(contentHash: Value('ffee')));

    await expectDropped(id);
    expect((await read(id)).remoteThumbUploadedAt, isNull);
    expect(store.objects.keys, containsAll([original, rendition]));
  });

  test('two library items share a copy until the second lets go', () async {
    final first = await add();
    final second = await add(filename: 'REEF COPY.jpeg');
    final other = StoreKeys.objectKey(hash, extension: 'jpeg');
    store.objects[other] = [1, 2, 3];

    await run(first);
    // Each has a copy under its own name; the second still counts on its.
    expect(store.objects.keys, unorderedEquals([other, rendition, thumb]));
    await run(second);
    expect(store.objects.keys, [thumb]);
  });

  test('a delete that fails keeps the record and is retried', () async {
    final id = await add();
    store.failDeleteWith = Exception('store said no');

    final entry = await run(id);
    expect(entry.state, 'pending');
    expect(entry.errorMessage, contains('store said no'));
    expect((await read(id)).remoteUploadedAt, isNotNull);

    await processor.process(entry);
    expect(store.objects.keys, [thumb]);
    expect((await read(id)).remoteUploadedAt, isNull);
  });

  // Turning the switch off drops the retry, so the record must be right
  // however far the first try got.
  test('what a removal that stopped halfway deleted is on record', () async {
    final id = await add(compressed: 1000);
    store.failDeleteOf = rendition;

    expect((await run(id)).state, 'pending');
    expect(store.objects.keys, containsAll([rendition, thumb]));
    expect(store.objects.keys, isNot(contains(original)));
    final item = await read(id);
    expect(item.remoteUploadedAt, isNull);
    expect(item.remoteCompressedUploadedAt, isNotNull);
  });

  // Each delete is a call to the store, and there are several.
  group('what changes while the original is deleted', () {
    late String id;

    setUp(() async => id = await add(compressed: 1000));

    void whileOriginalGoes(Future<void> Function() change) {
      store.onDelete = (key) async {
        if (key == original) await change();
      };
    }

    Future<void> expectRestKept() async {
      expect(store.objects.keys, unorderedEquals([rendition, thumb]));
      final item = await read(id);
      expect(item.remoteUploadedAt, isNull);
      expect(item.remoteCompressedUploadedAt, isNotNull);
    }

    test('a switch turned off keeps the rest', () async {
      whileOriginalGoes(() async => rule = LibraryThumbnailRule.off);
      await expectDropped(id);
      await expectRestKept();
    });

    test('an agreement that ends does too', () async {
      whileOriginalGoes(() async => agreed = false);
      await expectDropped(id);
      await expectRestKept();
    });

    // A gallery that saves an edit over the original, or a photo deleted from
    // the phone: what is left in the store may be the only one unedited.
    for (final (now, why) in [
      (LibraryPresence.changed, CopyKept.changed),
      (LibraryPresence.notFound, CopyKept.notFound),
      (LibraryPresence.unknown, CopyKept.noAccess),
    ]) {
      test('a photo that is ${now.name} by then keeps the rest', () async {
        whileOriginalGoes(() async => presence = now);
        final entry = await run(id);
        expect(entry.state, 'done');
        expect(copyKeptReason(entry), why);
        await expectRestKept();
      });
    }

    test('a switch turned off while the photo is looked for does', () async {
      whileOriginalGoes(
        () async => whileChecking = () => rule = LibraryThumbnailRule.off,
      );
      await expectDropped(id);
      await expectRestKept();
    });

    test('a sync or a restore that starts puts the rest off', () async {
      whileOriginalGoes(() async => mayDelete = false);
      final entry = await run(id);
      expect(entry.state, 'pending');
      expect(entry.attempts, 0);
      expect(entry.nextAttemptAt, isNotNull);
      await expectRestKept();

      // The next try has a guard of its own, and finishes.
      mayDelete = true;
      store.onDelete = null;
      await processor.process(entry);
      expect(store.objects.keys, [thumb]);
      expect((await read(id)).remoteCompressedUploadedAt, isNull);
    });

    test('a file linked with the same bytes keeps what is left', () async {
      final stray = StoreKeys.objectKey(hash, extension: 'jpeg');
      store.objects[stray] = [1, 2, 3];
      whileOriginalGoes(
        () => add(source: MediaSourceType.localFile, uploaded: null),
      );

      await expectDropped(id, strays: [stray]);
      expect(store.objects.keys, unorderedEquals([rendition, stray, thumb]));
      // Nothing says yet which copies the file will use, so the one that is
      // left stays on record.
      expect((await read(id)).remoteCompressedUploadedAt, isNotNull);
    });
  });

  test('a file linked while the last name goes keeps that one', () async {
    final id = await add();
    final strays = [
      for (final ext in ['jpeg', 'jpe'])
        StoreKeys.objectKey(hash, extension: ext),
    ];
    for (final key in strays) {
      store.objects[key] = [1, 2, 3];
    }
    store.onDelete = (key) async {
      if (key == strays.first) {
        await add(source: MediaSourceType.localFile, uploaded: null);
      }
    };

    await run(id, strays: strays);
    expect(store.objects.keys, unorderedEquals([strays.last, thumb]));
  });

  test('its own original counts, not one under another name', () async {
    final id = await add();
    await add(filename: 'REEF COPY.jpeg', uploaded: null);
    final other = StoreKeys.objectKey(hash, extension: 'jpeg');
    store.objects[other] = [1, 2, 3];
    store.failDeleteOf = other;

    expect((await run(id)).state, 'pending');
    expect((await read(id)).remoteUploadedAt, isNull);
  });

  test('a copy under a name no item has goes when it was found', () async {
    final id = await add();
    final stray = StoreKeys.objectKey(hash, extension: 'jpeg');
    final foreign = StoreKeys.objectKey('ffee', extension: 'jpg');
    store.objects[stray] = [1, 2, 3];
    store.objects[foreign] = [9];

    // Only copies of these bytes: never the thumbnail or another photo.
    await run(id, strays: [stray, thumb, foreign]);
    expect(store.objects.keys, unorderedEquals([thumb, foreign]));
  });

  test('a copy found under another name stays while it is needed', () async {
    final id = await add();
    await add(source: MediaSourceType.localFile);
    final stray = StoreKeys.objectKey(hash, extension: 'jpeg');
    store.objects[stray] = [1, 2, 3];

    await run(id, strays: [stray]);
    expect(store.objects.keys, contains(stray));
  });

  test('a run after a crash between delete and record finishes', () async {
    final id = await add();
    store.objects
      ..remove(original)
      ..remove(rendition);

    expect((await run(id)).state, 'done');
    expect((await read(id)).remoteUploadedAt, isNull);
  });

  test('objects left with no record of them are removed', () async {
    final id = await add(uploaded: null);

    expect((await run(id)).state, 'done');
    expect(store.objects.keys, [thumb]);
  });

  test('running twice is harmless', () async {
    final id = await add();
    await run(id);
    expect((await run(id)).state, 'done');
    expect(store.objects.keys, [thumb]);
    expect((await read(id)).remoteThumbUploadedAt, isNotNull);
  });

  test('a store that cannot be read fails for retry', () async {
    final id = await add();
    store.failNextWith = Exception('offline');
    final entry = await run(id);
    expect(entry.state, 'pending');
    expect(entry.attempts, 1);
    expectAllKept(await read(id));
  });
}
