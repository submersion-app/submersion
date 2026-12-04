import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/media/data/repositories/local_asset_cache_repository.dart';
import 'package:submersion/features/media/data/resolvers/platform_gallery_resolver.dart';
import 'package:submersion/features/media/data/services/asset_resolution_service.dart';
import 'package:submersion/features/media/data/services/gallery_disk_thumbnails.dart';
import 'package:submersion/features/media/data/services/gallery_thumbnail_cache.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/domain/value_objects/verify_result.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';

import '../../../../helpers/fake_photo_picker_service.dart';

/// A grid tile's Photos thumbnail is kept on disk (issue #5332): scrolling
/// back over a library, or opening it after a restart, read every thumbnail
/// from the photo library again, a few at a time, and the tiles flashed
/// their placeholders while the scroll stuttered.
void main() {
  late LocalCacheDatabase cacheDb;
  late Directory root;
  late MediaCacheStore store;
  late GalleryDiskThumbnails disk;
  late FakePhotoPickerService gallery;
  late List<(String, VerifyResult)> checked;
  late List<String> dropped;
  final taken = DateTime(2026, 7, 1, 10, 30);
  final bytes = Uint8List.fromList([0xFF, 0xD8, 1, 2, 3, 0xFF, 0xD9]);
  const target = Size(800, 800);

  setUp(() async {
    cacheDb = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    root = await Directory.systemTemp.createTemp('gallery_disk_resolver');
    store = MediaCacheStore(database: cacheDb, root: root);
    disk = GalleryDiskThumbnails(store: () async => store);
    gallery = FakePhotoPickerService(
      assets: [FakeGalleryAsset(id: 'A-1', bytes: bytes, takenAt: taken)],
    );
    checked = [];
    dropped = [];
  });

  tearDown(() async {
    await cacheDb.close();
    await root.delete(recursive: true);
  });

  /// A resolver as a new session builds it: its own byte cache, the same
  /// disk.
  PlatformGalleryResolver session({
    bool withDisk = true,
    Future<void> Function(MediaItem item, VerifyResult verdict)? onChecked,
  }) => PlatformGalleryResolver(
    localDeviceId: () async => 'this-device',
    resolutionService: AssetResolutionService(
      cacheRepository: LocalAssetCacheRepository(database: cacheDb),
      photoPickerService: gallery,
    ),
    assetReader: gallery,
    thumbnailCache: GalleryThumbnailCache(),
    // Its own instance, as after a restart: what one remembers of the
    // keys it touched does not carry over.
    diskThumbnails: withDisk
        ? GalleryDiskThumbnails(store: () async => store)
        : null,
    onOriginChecked:
        onChecked ?? (item, verdict) async => checked.add((item.id, verdict)),
    onThumbnailDropped: (item) async => dropped.add(item.id),
  );

  MediaItem row({
    String assetId = 'A-1',
    MediaType type = MediaType.photo,
    bool isOrphaned = false,
  }) => MediaItem(
    id: 'm-$assetId',
    platformAssetId: assetId,
    mediaType: type,
    sourceType: MediaSourceType.platformGallery,
    originalFilename: 'IMG_0001.JPG',
    originDeviceId: 'this-device',
    isOrphaned: isOrphaned,
    takenAt: taken,
    createdAt: taken,
    updatedAt: taken,
  );

  test(
    'the first request reads the library and keeps a copy on disk',
    () async {
      final data = await session().resolveTileThumbnail(row(), target: target);

      expect(data, isA<FileData>());
      final file = data as FileData;
      expect(await file.file.readAsBytes(), bytes);
      expect(file.servedFrom, ServedFrom.platformGallery);
      expect(file.servedTier, ServedTier.thumbnail);
      // The library answered, which proves the photo is there.
      expect(file.originUntouched, isFalse);
      expect(file.isPoster, isFalse);
      expect(gallery.thumbnailReads, 1);
      expect(await disk.cached(row(), 800, 800), isNotNull);
    },
  );

  test('a later session draws the copy without asking the library', () async {
    await session().resolveTileThumbnail(row(), target: target);

    final later = session();
    final data = await later.resolveTileThumbnail(row(), target: target);

    expect(data, isA<FileData>());
    final file = data as FileData;
    expect(await file.file.readAsBytes(), bytes);
    expect(file.servedFrom, ServedFrom.platformGallery);
    // A copy proves nothing about the photo: the tile must not clear an
    // orphan flag on its strength.
    expect(file.originUntouched, isTrue);
    expect(gallery.thumbnailReads, 1);
    await later.originChecks;
  });

  test("a video's copy is its poster frame", () async {
    final data = await session().resolveTileThumbnail(
      row(type: MediaType.video),
      target: target,
    );

    expect(data, isA<FileData>());
    expect((data as FileData).isPoster, isTrue);
  });

  test('the upload paths still get the library bytes and no copy', () async {
    final data = await session().resolveThumbnail(row(), target: target);

    expect(data, isA<BytesData>());
    expect(await disk.cached(row(), 800, 800), isNull);
  });

  test('with no disk the tile gets the library bytes as before', () async {
    final data = await session(
      withDisk: false,
    ).resolveTileThumbnail(row(), target: target);

    expect(data, isA<BytesData>());
  });

  test('an orphaned row asks the library, which decides', () async {
    await session().resolveTileThumbnail(row(), target: target);
    gallery.remove('A-1');

    final data = await session().resolveTileThumbnail(
      row(isOrphaned: true),
      target: target,
    );

    expect(data, isA<UnavailableData>());
    expect((data as UnavailableData).kind, UnavailableKind.notFound);
  });

  group('the check behind a copy', () {
    test('runs once per row in a session', () async {
      await session().resolveTileThumbnail(row(), target: target);

      final later = session();
      await later.resolveTileThumbnail(row(), target: target);
      await later.resolveTileThumbnail(row(), target: target);
      await later.originChecks;

      expect(checked, [('m-A-1', VerifyResult.available)]);
      expect(dropped, isEmpty);
      expect(await disk.cached(row(), 800, 800), isNotNull);
    });

    test('drops the copy of a photo deleted from the library', () async {
      await session().resolveTileThumbnail(row(), target: target);
      gallery.remove('A-1');

      final later = session();
      await later.resolveTileThumbnail(row(), target: target);
      await later.originChecks;

      // Written down by the same rule a tile resolution is held to.
      expect(checked, [('m-A-1', VerifyResult.notFound)]);
      expect(dropped, ['m-A-1']);
      expect(await disk.cached(row(), 800, 800), isNull);
    });

    test('drops the copy of a photo edited since it was made', () async {
      await session().resolveTileThumbnail(row(), target: target);
      gallery.modifiedAtById['A-1'] = DateTime.now().add(
        const Duration(minutes: 5),
      );

      final later = session();
      await later.resolveTileThumbnail(row(), target: target);
      await later.originChecks;

      expect(dropped, ['m-A-1']);
      expect(await disk.cached(row(), 800, 800), isNull);
      // The next request reads the edited photo.
      await session().resolveTileThumbnail(row(), target: target);
      expect(gallery.thumbnailReads, 2);
    });

    test('after a drop, no copy of the row is served that session, '
        'whatever its size', () async {
      final first = session();
      await first.resolveTileThumbnail(row(), target: target);
      await first.resolveTileThumbnail(row(), target: const Size(1600, 1600));
      gallery.modifiedAtById['A-1'] = DateTime.now().add(
        const Duration(minutes: 5),
      );

      final later = session();
      await later.resolveTileThumbnail(row(), target: target);
      await later.originChecks;
      final reads = gallery.thumbnailReads;
      // A copy from an earlier session at another size, never checked here.
      final data = await later.resolveTileThumbnail(
        row(),
        target: const Size(1600, 1600),
      );

      expect(gallery.thumbnailReads, reads + 1);
      expect((data as FileData).originUntouched, isFalse);
    });

    test('is not needed right after the library answered', () async {
      final resolver = session();
      await resolver.resolveTileThumbnail(row(), target: target);
      await resolver.resolveTileThumbnail(row(), target: target);
      await resolver.originChecks;

      expect(checked, isEmpty);
    });
  });

  // Review of PR #5341.
  group('Copilot review', () {
    test('a row relinked to another photo in the session draws the new '
        'one', () async {
      final other = Uint8List.fromList([0xFF, 0xD8, 9, 9, 9, 0xFF, 0xD9]);
      gallery.add(FakeGalleryAsset(id: 'A-2', bytes: other, takenAt: taken));
      final resolver = session();
      await resolver.resolveTileThumbnail(row(), target: target);

      // The row's resolved id is cached by row, and goes with a relink.
      await LocalAssetCacheRepository(database: cacheDb).clearEntry('m-A-1');
      final relinked = row().copyWith(platformAssetId: 'A-2');
      final data = await resolver.resolveTileThumbnail(
        relinked,
        target: target,
      );

      expect(await (data as FileData).file.readAsBytes(), other);
    });

    test('a copy is written from a fresh library read, not bytes held from '
        'before an edit', () async {
      final resolver = session();
      await resolver.resolveTileThumbnail(row(), target: target);
      // The copy leaves the pool (evicted) while the old bytes are still in
      // memory, and the photo is edited.
      await disk.removeCopy(row(), 800, 800);
      final edited = Uint8List.fromList([0xFF, 0xD8, 7, 7, 0xFF, 0xD9]);
      gallery
        ..remove('A-1')
        ..add(FakeGalleryAsset(id: 'A-1', bytes: edited, takenAt: taken));

      final data = await resolver.resolveTileThumbnail(row(), target: target);

      expect(await (data as FileData).file.readAsBytes(), edited);
      expect(await (await disk.cached(row(), 800, 800))!.readAsBytes(), edited);
    });

    test(
      'a failed orphan write still drops the copy of a deleted photo',
      () async {
        await session().resolveTileThumbnail(row(), target: target);
        gallery.remove('A-1');

        final later = session(
          onChecked: (item, verdict) async => throw StateError('db closed'),
        );
        await later.resolveTileThumbnail(row(), target: target);
        await later.originChecks;

        expect(dropped, ['m-A-1']);
        expect(await disk.cached(row(), 800, 800), isNull);
      },
    );

    test('every size is held to the edit, not only the first found', () async {
      // 800 was made before the edit, 1600 after it.
      final first = session();
      await first.resolveTileThumbnail(row(), target: target);
      final edit = DateTime.now().add(const Duration(seconds: 2));
      gallery.modifiedAtById['A-1'] = edit;
      final big = await first.resolveTileThumbnail(
        row(),
        target: const Size(1600, 1600),
      );
      await (big as FileData).file.setLastModified(
        edit.add(const Duration(minutes: 1)),
      );

      final later = session();
      // The newer copy is found first and passes.
      await later.resolveTileThumbnail(row(), target: const Size(1600, 1600));
      await later.originChecks;
      final reads = gallery.thumbnailReads;
      final data = await later.resolveTileThumbnail(row(), target: target);
      await later.originChecks;

      expect(gallery.thumbnailReads, reads + 1);
      expect((data as FileData).originUntouched, isFalse);
    });
  });
}
