import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media_store/data/library_full_copies_repository.dart';
import 'package:submersion/features/media_store/domain/library_thumbnail_rule.dart';

import '../../helpers/test_database.dart';

/// Which full copies this device may try to remove, and how their stamps go
/// (issue #5815).
void main() {
  late AppDatabase db;
  late MediaRepository media;
  late LibraryFullCopiesRepository copies;
  late String me;

  setUp(() async {
    db = await setUpTestDatabase();
    media = MediaRepository();
    copies = LibraryFullCopiesRepository();
    me = await SyncRepository().getDeviceId();
  });
  tearDown(tearDownTestDatabase);

  LibraryThumbnailRule appleRule() => LibraryThumbnailRule(
    apple: true,
    deviceId: me,
    library: PhotoLibraryKind.apple,
  );
  LibraryThumbnailRule androidRule() => LibraryThumbnailRule(
    android: true,
    deviceId: me,
    library: PhotoLibraryKind.android,
  );

  /// A row with an original in store s1 unless told otherwise.
  Future<String> add({
    String? origin,
    String? appleId,
    MediaSourceType source = MediaSourceType.platformGallery,
    String? storeId = 's1',
    int? original = 1000,
    int? rendition,
    int? thumb = 1000,
    String? hash = 'hash',
    int? size = 500,
    int? renditionSize,
  }) async {
    final row = await media.createMedia(
      MediaItem(
        id: '',
        mediaType: MediaType.photo,
        sourceType: source,
        platformAssetId: 'asset',
        takenAt: DateTime(2026),
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
    await (db.update(db.media)..where((m) => m.id.equals(row.id))).write(
      MediaCompanion(
        originDeviceId: Value(origin ?? me),
        cloudAssetId: Value(appleId),
        contentHash: Value(hash),
        contentSizeBytes: Value(size),
        remoteStoreId: Value(storeId),
        remoteUploadedAt: Value(original),
        remoteThumbUploadedAt: Value(thumb),
        remoteCompressedUploadedAt: Value(rendition),
        compressedLevel: Value(rendition == null ? null : 'high'),
        compressedSizeBytes: Value(renditionSize),
      ),
    );
    return row.id;
  }

  Future<Set<String>> found(LibraryThumbnailRule rule) async => {
    for (final c in await copies.find(storeId: 's1', rule: rule)) c.mediaId,
  };

  test('finds full copies this device linked, in this store', () async {
    final original = await add();
    final rendition = await add(original: null, rendition: 1000);
    final unnamedStore = await add(storeId: null);
    await add(storeId: 'another');
    await add(source: MediaSourceType.localFile);
    await add(original: null);
    await add(hash: null);

    expect(await found(appleRule()), {original, rendition, unnamedStore});
  });

  test('an Apple device may try another one\'s photo by identifier', () async {
    final iphones = await add(origin: 'iphone', appleId: 'cloud-1');
    await add(origin: 'iphone');
    await add(origin: 'iphone', appleId: '');

    expect(await found(appleRule()), {iphones});
  });

  test('an Android phone tries only its own photos', () async {
    final own = await add();
    await add(origin: 'other phone');
    await add(origin: 'iphone', appleId: 'cloud-1');

    expect(await found(androidRule()), {own});
  });

  test('finds nothing while this device\'s own switch is off', () async {
    await add();
    await add(origin: 'iphone', appleId: 'cloud-1');

    expect(
      await found(
        LibraryThumbnailRule(
          apple: true,
          deviceId: me,
          library: PhotoLibraryKind.android,
        ),
      ),
      isEmpty,
    );
    expect(await found(LibraryThumbnailRule.off), isEmpty);
  });

  test('counts the bytes of the copies that are there', () async {
    await add(size: 500, rendition: 1000, renditionSize: 70, hash: 'both');
    await add(
      size: 500,
      original: null,
      rendition: 1000,
      renditionSize: 70,
      hash: 'rendition',
    );
    await add(size: null, hash: 'unknown');

    final all = await copies.find(storeId: 's1', rule: appleRule());
    expect(
      {for (final c in all) c.contentHash: c.bytes},
      {'both': 570, 'rendition': 70, 'unknown': 0},
    );
  });

  test('rowsWithHash returns every row of those bytes', () async {
    final a = await add();
    final b = await add(source: MediaSourceType.localFile);
    await add(hash: 'other');

    expect({for (final m in await copies.rowsWithHash('hash')) m.id}, {a, b});
  });

  group('a leftover copy no row has on record', () {
    Future<String?> owner(LibraryThumbnailRule rule) =>
        copies.leftoverOwner('hash', storeId: 's1', rule: rule);

    test('goes to a row this device may try', () async {
      await add(origin: 'iphone', original: null);
      final mine = await add(original: null);
      expect(await owner(appleRule()), mine);
      expect(await owner(LibraryThumbnailRule.off), isNull);
    });

    test('is not one while any row has a full copy on record', () async {
      await add(original: null);
      await add();
      expect(await owner(appleRule()), isNull);
    });

    test('is not one while a file or an upload still wants it', () async {
      await add(original: null);
      final file = await add(source: MediaSourceType.localFile, original: null);
      expect(await owner(appleRule()), isNull);
      await media.deleteMedia(file);
      expect(await owner(appleRule()), isNotNull);
      await add(original: null, thumb: null);
      expect(await owner(appleRule()), isNull);
    });

    test('is not this device\'s when it cannot look for the photo', () async {
      await add(origin: 'iphone', original: null);
      expect(await owner(appleRule()), isNull);
      await add(origin: 'iphone', original: null, appleId: 'cloud-1');
      expect(await owner(appleRule()), isNotNull);
    });

    test('is not one for a hash no row has', () async {
      expect(await owner(appleRule()), isNull);
    });
  });

  group('clearing a stamp', () {
    Future<MediaData> row(String id) =>
        (db.select(db.media)..where((m) => m.id.equals(id))).getSingle();
    Future<MediaItem> seen(String id) async => (await media.getMediaById(id))!;

    test('keeps the rest and queues the change to sync', () async {
      final id = await add(rendition: 1000, renditionSize: 70);
      await db.delete(db.syncRecords).go();

      expect(
        await copies.clearCopyStamp(await seen(id), original: true),
        isTrue,
      );
      expect((await row(id)).remoteUploadedAt, isNull);
      expect((await row(id)).remoteCompressedUploadedAt, 1000);

      expect(
        await copies.clearCopyStamp(await seen(id), original: false),
        isTrue,
      );
      final cleared = await row(id);
      expect(cleared.remoteCompressedUploadedAt, isNull);
      expect(cleared.compressedLevel, isNull);
      expect(cleared.compressedSizeBytes, isNull);
      expect(cleared.remoteThumbUploadedAt, 1000);
      expect(cleared.contentHash, 'hash');
      expect(cleared.uploadFactsHlc, isNotNull);
      final pending = await db.select(db.syncRecords).get();
      expect([for (final r in pending) r.recordId], contains(id));
    });

    test('works for one that names no store', () async {
      final id = await add(storeId: null);
      expect(
        await copies.clearCopyStamp(await seen(id), original: true),
        isTrue,
      );
      expect((await row(id)).remoteUploadedAt, isNull);
    });

    for (final (what, change) in [
      ('bytes', const MediaCompanion(contentHash: Value('newer'))),
      ('store', const MediaCompanion(remoteStoreId: Value('s2'))),
      (
        'stamps',
        const MediaCompanion(
          remoteUploadedAt: Value(2000),
          remoteCompressedUploadedAt: Value(2000),
        ),
      ),
    ]) {
      test('leaves a record with other $what alone', () async {
        final id = await add(rendition: 1000, renditionSize: 70);
        final before = await seen(id);
        await (db.update(
          db.media,
        )..where((m) => m.id.equals(id))).write(change);
        await db.delete(db.syncRecords).go();

        for (final original in [true, false]) {
          expect(
            await copies.clearCopyStamp(before, original: original),
            isFalse,
          );
        }
        expect((await row(id)).remoteUploadedAt, isNotNull);
        expect((await row(id)).remoteCompressedUploadedAt, isNotNull);
        expect((await row(id)).compressedSizeBytes, 70);
        expect(await db.select(db.syncRecords).get(), isEmpty);
      });
    }
  });

  test('a write for some bytes is not made for others', () async {
    final id = await add();
    var writes = 0;
    Future<bool> write() async => ++writes > 0;

    expect(await copies.ifBytesAre(id, 'hash', write), isTrue);
    expect(await copies.ifBytesAre(id, 'newer', write), isFalse);
    expect(await copies.ifBytesAre('gone', 'hash', write), isFalse);
    expect(writes, 1);
  });
}
