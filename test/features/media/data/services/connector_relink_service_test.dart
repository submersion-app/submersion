import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart'
    hide ConnectedAccount, PendingPhotoSuggestion;
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/features/change_log/data/services/change_log_settler.dart';
import 'package:submersion/features/media/data/repositories/local_asset_cache_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repair_log_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/connector_relink_service.dart';
import 'package:submersion/features/media/data/services/connector_scan_core.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/services/capture_match.dart';

import '../../../../core/database/change_log/change_log_support.dart';
import '../../../../helpers/test_database.dart';

class _FakeAssetCache extends Fake implements LocalAssetCacheRepository {
  final cleared = <String>[];
  Object? error;

  @override
  Future<void> clearEntries(Iterable<String> mediaIds) async {
    if (error case final error?) throw error;
    cleared.addAll(mediaIds);
  }
}

/// Moves a photo already on its dive onto its Immich copy (issue #6293).
void main() {
  late AppDatabase db;
  late MediaRepository media;
  late _FakeAssetCache cache;
  late List<String> uploads;

  final taken = DateTime.utc(2026, 7, 1, 10, 30);
  final account = ConnectedAccount(
    id: 'immich1',
    kind: AccountKind.immich,
    label: 'photos.example.com',
    accountIdentifier: 'https://photos.example.com',
    createdAt: taken,
    updatedAt: taken,
  );

  setUp(() async {
    db = await setUpTestDatabase();
    media = MediaRepository();
    cache = _FakeAssetCache();
    uploads = [];
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: const Value('d1'),
            diveDateTime: Value(taken.millisecondsSinceEpoch),
            createdAt: Value(taken.millisecondsSinceEpoch),
            updatedAt: Value(taken.millisecondsSinceEpoch),
          ),
        );
  });

  tearDown(tearDownTestDatabase);

  ConnectorRelinkService service() => ConnectorRelinkService(
    mediaRepository: media,
    enqueueUpload: uploads.add,
    log: MediaRepairLogRepository(),
    assetCache: cache,
  );

  Future<MediaItem> gallery(String id) => media.createMedia(
    MediaItem(
      id: id,
      diveId: 'd1',
      mediaType: MediaType.photo,
      sourceType: MediaSourceType.platformGallery,
      platformAssetId: 'gallery-$id',
      originalFilename: '$id.JPG',
      caption: 'A turtle',
      isFavorite: true,
      takenAt: taken,
      createdAt: taken,
      updatedAt: taken,
    ),
  );

  ConnectorRelink relink(MediaItem item, String assetId) => ConnectorRelink(
    item: item,
    asset: ConnectorAsset(
      id: assetId,
      fileName: item.originalFilename,
      isVideo: false,
      takenAt: taken,
    ),
    diveId: 'd1',
    match: CaptureMatch.same,
    several: false,
  );

  test('only where the photo is read from changes', () async {
    final before = await gallery('m1');

    final count = await service().apply([
      relink(before, 'a1'),
    ], account: account);

    expect(count, 1);
    final after = (await media.getMediaForDive('d1')).single;
    expect(after.id, 'm1');
    expect(after.sourceType, MediaSourceType.serviceConnector);
    expect(after.connectorAccountId, 'immich1');
    expect(after.remoteAssetId, 'a1');
    // Nothing may take the original to be in the photo library still.
    expect(after.platformAssetId, isNull);
    expect(after.localPath, isNull);
    expect(after.caption, 'A turtle');
    expect(after.isFavorite, isTrue);
    expect(after.takenAt, taken);
    expect(after.originalFilename, 'm1.JPG');
    // A scan finds it by its asset from now on.
    expect(await media.getConnectorRemoteAssetIds(), contains('a1'));
  });

  test('a file row gives up its path and bookmark', () async {
    final item = await media.createMedia(
      MediaItem(
        id: 'm1',
        diveId: 'd1',
        mediaType: MediaType.photo,
        sourceType: MediaSourceType.localFile,
        localPath: '/dives/m1.JPG',
        bookmarkRef: 'bookmark-1',
        originalFilename: 'm1.JPG',
        isOrphaned: true,
        takenAt: taken,
        createdAt: taken,
        updatedAt: taken,
      ),
    );

    await service().apply([relink(item, 'a1')], account: account);

    final after = (await media.getMediaById('m1'))!;
    expect(after.localPath, isNull);
    expect(after.bookmarkRef, isNull);
    // Its file was gone; its copy on the server is not.
    expect(after.isOrphaned, isFalse);
    final logged = (await MediaRepairLogRepository().recent()).single;
    expect(logged.oldValue, '/dives/m1.JPG');
  });

  test('a row with only the older file path logs that as its source', () async {
    final item = await media.createMedia(
      MediaItem(
        id: 'm1',
        diveId: 'd1',
        mediaType: MediaType.photo,
        sourceType: MediaSourceType.localFile,
        filePath: '/dives/old/m1.JPG',
        originalFilename: 'm1.JPG',
        takenAt: taken,
        createdAt: taken,
        updatedAt: taken,
      ),
    );

    expect(await service().apply([relink(item, 'a1')], account: account), 1);

    final logged = (await MediaRepairLogRepository().recent()).single;
    expect(logged.oldValue, '/dives/old/m1.JPG');
  });

  test('syncs, and has the thumbnail backed up, as a scanned photo', () async {
    final item = await gallery('m1');
    await db.delete(db.syncRecords).go();

    await service().apply([relink(item, 'a1')], account: account);

    expect(
      (await SyncRepository().getPendingRecords()).map((r) => r.recordId),
      contains('m1'),
    );
    expect(uploads, ['m1']);
    expect(cache.cleared, ['m1']);
  });

  test('a photo whose thumbnail is backed up keeps its copy', () async {
    await gallery('m1');
    await db
        .update(db.media)
        .write(
          MediaCompanion(
            remoteUploadedAt: Value(taken.millisecondsSinceEpoch),
            remoteThumbUploadedAt: Value(taken.millisecondsSinceEpoch),
          ),
        );
    final item = (await media.getMediaById('m1'))!;

    await service().apply([relink(item, 'a1')], account: account);

    final after = (await media.getMediaById('m1'))!;
    expect(after.remoteUploadedAt, isNotNull);
    expect(after.remoteThumbUploadedAt, isNotNull);
    expect(uploads, isEmpty);
  });

  group('a photo that kept no name', () {
    Future<MediaItem> nameless({String? name, String? localPath}) =>
        media.createMedia(
          MediaItem(
            id: 'm1',
            diveId: 'd1',
            mediaType: MediaType.photo,
            sourceType: localPath == null
                ? MediaSourceType.platformGallery
                : MediaSourceType.localFile,
            platformAssetId: localPath == null ? 'gallery-m1' : null,
            localPath: localPath,
            originalFilename: name,
            takenAt: taken,
            createdAt: taken,
            updatedAt: taken,
          ),
        );

    ConnectorRelink onto(MediaItem item, {String? fileName = 'IMG_1.HEIC'}) =>
        ConnectorRelink(
          item: item,
          asset: ConnectorAsset(
            id: 'a1',
            fileName: fileName,
            isVideo: false,
            takenAt: taken,
          ),
          diveId: 'd1',
          match: CaptureMatch.same,
          several: false,
        );

    // Nothing else tells a gallery scan that this is the photo it found.
    for (final (title, name, path) in [
      ('from an Apple gallery', '', null),
      ('from a file', null, '/dives/IMG_1.HEIC'),
    ]) {
      test('$title takes the name the server has', () async {
        final item = await nameless(name: name, localPath: path);

        await service().apply([onto(item)], account: account);

        final after = (await media.getMediaById('m1'))!;
        expect(after.remoteAssetId, 'a1');
        expect(after.originalFilename, 'IMG_1.HEIC');
      });
    }

    // The store keeps an original under its extension, taken from the name.
    test(
      'stays without one while its original is in the media store',
      () async {
        await nameless(name: '');
        await db
            .update(db.media)
            .write(
              MediaCompanion(
                contentHash: const Value('hash-1'),
                remoteUploadedAt: Value(taken.millisecondsSinceEpoch),
                remoteThumbUploadedAt: Value(taken.millisecondsSinceEpoch),
              ),
            );
        final item = (await media.getMediaById('m1'))!;

        expect(await service().apply([onto(item)], account: account), 1);

        final after = (await media.getMediaById('m1'))!;
        expect(after.remoteAssetId, 'a1');
        expect(after.originalFilename, '');
      },
    );

    // Its original may be on the way to the store, or be there with the
    // stamp not synced yet, under the extension of a row without a name.
    for (final (title, stamps, name) in [
      ('stays without one in a library with a media store', null, ''),
      (
        'and while only its thumbnail has arrived there',
        const MediaCompanion(remoteThumbUploadedAt: Value(1782900000000)),
        '',
      ),
      (
        'takes it once the store has the compressed copy instead',
        const MediaCompanion(
          remoteThumbUploadedAt: Value(1782900000000),
          remoteCompressedUploadedAt: Value(1782900000000),
        ),
        'IMG_1.HEIC',
      ),
    ]) {
      test(title, () async {
        await db
            .into(db.mediaStores)
            .insert(
              MediaStoresCompanion.insert(
                id: 'store-1',
                providerType: 's3',
                displayHint: 'dive-media @ s3.example.com',
                createdAt: taken.millisecondsSinceEpoch,
                updatedAt: taken.millisecondsSinceEpoch,
              ),
            );
        await nameless(name: '');
        if (stamps != null) await db.update(db.media).write(stamps);
        final item = (await media.getMediaById('m1'))!;

        expect(await service().apply([onto(item)], account: account), 1);

        final after = (await media.getMediaById('m1'))!;
        expect(after.remoteAssetId, 'a1');
        expect(after.originalFilename, name);
      });
    }

    test('is relinked all the same when the server has none', () async {
      final item = await nameless(name: '');

      expect(
        await service().apply([onto(item, fileName: null)], account: account),
        1,
      );

      expect((await media.getMediaById('m1'))!.originalFilename, '');
    });
  });

  group('a photo of a server that is gone', () {
    Future<MediaItem> onServer({
      String accountId = 'old',
      String assetId = 'x1',
    }) => media.createMedia(
      MediaItem(
        id: 'm1',
        diveId: 'd1',
        mediaType: MediaType.photo,
        sourceType: MediaSourceType.serviceConnector,
        connectorAccountId: accountId,
        remoteAssetId: assetId,
        originalFilename: 'm1.JPG',
        takenAt: taken,
        createdAt: taken,
        updatedAt: taken,
      ),
    );

    test('moves to its new copy', () async {
      final item = await onServer();

      expect(await service().apply([relink(item, 'a1')], account: account), 1);

      final after = (await media.getMediaById('m1'))!;
      expect(after.connectorAccountId, 'immich1');
      expect(after.remoteAssetId, 'a1');
      final logged = (await MediaRepairLogRepository().recent()).single;
      expect(logged.oldValue, 'x1');
    });

    test('is left alone when it moved to another since the scan', () async {
      final asked = await onServer();
      await db
          .update(db.media)
          .write(const MediaCompanion(remoteAssetId: Value('x2')));

      expect(await service().apply([relink(asked, 'a1')], account: account), 0);

      expect((await media.getMediaById('m1'))!.remoteAssetId, 'x2');
    });
  });

  test('one uploaded without a thumbnail since the scan is left alone, so '
      'the store keeps its original', () async {
    final asked = await gallery('m1');
    await db
        .update(db.media)
        .write(
          MediaCompanion(
            contentHash: const Value('hash-1'),
            remoteUploadedAt: Value(taken.millisecondsSinceEpoch),
          ),
        );

    expect(await service().apply([relink(asked, 'a1')], account: account), 0);

    final after = (await media.getMediaById('m1'))!;
    expect(after.sourceType, MediaSourceType.platformGallery);
    expect(after.remoteUploadedAt, isNotNull);
    expect(uploads, isEmpty);
  });

  test('a photo changed since the scan is left alone', () async {
    final asked = await gallery('m1');
    await (db.update(db.media)..where((m) => m.id.equals('m1'))).write(
      const MediaCompanion(platformAssetId: Value('gallery-other')),
    );

    expect(await service().apply([relink(asked, 'a1')], account: account), 0);

    final after = (await media.getMediaById('m1'))!;
    expect(after.sourceType, MediaSourceType.platformGallery);
    expect(after.platformAssetId, 'gallery-other');
    expect(uploads, isEmpty);
    expect(await MediaRepairLogRepository().recent(), isEmpty);
  });

  test('an asset goes to one photo only', () async {
    final first = await gallery('m1');
    final second = await gallery('m2');

    final count = await service().apply([
      relink(first, 'a1'),
      relink(second, 'a1'),
    ], account: account);

    expect(count, 1);
    expect(
      (await media.getMediaById('m2'))!.sourceType,
      MediaSourceType.platformGallery,
    );
  });

  test('nor to one when another account links it already', () async {
    final item = await gallery('m1');
    await media.createMedia(
      MediaItem(
        id: 'm2',
        diveId: 'd1',
        mediaType: MediaType.photo,
        sourceType: MediaSourceType.serviceConnector,
        connectorAccountId: 'immich2',
        remoteAssetId: 'a1',
        takenAt: taken,
        createdAt: taken,
        updatedAt: taken,
      ),
    );

    expect(await service().apply([relink(item, 'a1')], account: account), 0);
  });

  test('its suggestion for another dive goes', () async {
    final item = await gallery('m1');
    await media.createPendingSuggestion(
      PendingPhotoSuggestion(
        id: '',
        diveId: 'd1',
        platformAssetId: 'a1',
        takenAt: taken,
        createdAt: taken,
        connectorAccountId: 'immich1',
        remoteAssetId: 'a1',
      ),
    );

    await service().apply([relink(item, 'a1')], account: account);

    expect(await media.getPendingSuggestionRemoteAssetIds(), isEmpty);
  });

  test('files one media repair of the diver, and logs each photo', () async {
    final items = [await gallery('m1'), await gallery('m2')];
    await ChangeLogSettler(db).settle();
    await clearLog(db);
    await db.customStatement('DELETE FROM change_log_operations');

    await service().apply([
      relink(items[0], 'a1'),
      relink(items[1], 'a2'),
    ], account: account);

    await ChangeLogSettler(db).settle();
    final op = (await db.select(db.changeLogOperations).get()).single;
    expect(op.label, ChangeLogLabels.mediaRepair);
    expect(op.source, ChangeLogSource.manual.name);
    final logged = await MediaRepairLogRepository().recent();
    expect({for (final e in logged) e.mediaId}, {'m1', 'm2'});
    expect({for (final e in logged) e.batchId}, hasLength(1));
    expect({for (final e in logged) e.oldValue}, {'gallery-m1', 'gallery-m2'});
  });

  test('a clean-up that fails does not undo the relink', () async {
    final item = await gallery('m1');
    cache.error = StateError('no cache');

    expect(await service().apply([relink(item, 'a1')], account: account), 1);

    expect((await media.getMediaById('m1'))!.remoteAssetId, 'a1');
    expect(uploads, ['m1']);
  });

  test('nothing accepted writes nothing', () async {
    expect(await service().apply(const [], account: account), 0);
  });
}
