import 'dart:async';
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
import 'package:submersion/features/media/data/services/gallery_asset_reader.dart';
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
    Future<void> Function(MediaItem item)? onDropped,
    GalleryAssetReader? reader,
    GalleryDiskThumbnails? diskCopies,
    Duration? checkTimeout,
  }) => PlatformGalleryResolver(
    localDeviceId: () async => 'this-device',
    resolutionService: AssetResolutionService(
      cacheRepository: LocalAssetCacheRepository(database: cacheDb),
      photoPickerService: gallery,
    ),
    assetReader: reader ?? gallery,
    thumbnailCache: GalleryThumbnailCache(),
    // Its own instance, as after a restart: what one remembers of the
    // keys it touched does not carry over.
    diskThumbnails: withDisk
        ? diskCopies ?? GalleryDiskThumbnails(store: () async => store)
        : null,
    onOriginChecked:
        onChecked ?? (item, verdict) async => checked.add((item.id, verdict)),
    onThumbnailDropped: onDropped ?? (item) async => dropped.add(item.id),
    checkTimeout: checkTimeout ?? const Duration(seconds: 30),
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

    // A header that picks its own photo must not write one down as missing
    // (issue #6062), nor use up the look the next tile would take.
    test('is left to the next tile by a caller that asks for none', () async {
      await session().resolveTileThumbnail(row(), target: target);
      gallery.remove('A-1');

      final later = session();
      final data = await later.resolveThumbnailUnchecked(row(), target: target);
      await later.originChecks;
      expect(data, isA<FileData>());
      expect(checked, isEmpty);

      await later.resolveTileThumbnail(row(), target: target);
      await later.originChecks;
      expect(checked, [('m-A-1', VerifyResult.notFound)]);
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

  // Extra-high review of PR #5341.
  group('extra-high review', () {
    test('a row the library answers for again is served from its copy, '
        'not refetched on every visit', () async {
      await session().resolveTileThumbnail(row(), target: target);

      // The check finds the photo missing once (a passing glitch), then
      // the library answers again.
      final later = session(reader: _ExistsFailsOnce(gallery));
      await later.resolveTileThumbnail(row(), target: target);
      await later.originChecks;
      expect(await disk.cached(row(), 800, 800), isNull);
      await later.resolveTileThumbnail(row(), target: target);
      final reads = gallery.thumbnailReads;

      final data = await later.resolveTileThumbnail(row(), target: target);

      expect(gallery.thumbnailReads, reads);
      expect((data as FileData).originUntouched, isTrue);
    });

    test('a drop callback that throws does not fail the tile', () async {
      final first = session();
      await first.resolveTileThumbnail(row(), target: target);
      await first.resolveTileThumbnail(row(), target: const Size(1600, 1600));
      gallery.modifiedAtById['A-1'] = DateTime.now().add(
        const Duration(minutes: 5),
      );

      final later = session(
        onDropped: (item) async => throw StateError('provider disposed'),
      );
      await later.resolveTileThumbnail(row(), target: target);
      await later.originChecks;
      // The check is in: the older copy at 1600 is dropped on the tile's path.
      final data = await later.resolveTileThumbnail(
        row(),
        target: const Size(1600, 1600),
      );

      expect(data, isA<FileData>());
      expect((data as FileData).originUntouched, isFalse);
    });

    test('a check that fails is tried again for the next copy', () async {
      final first = session();
      await first.resolveTileThumbnail(row(), target: target);
      await first.resolveTileThumbnail(row(), target: const Size(1600, 1600));
      gallery.modifiedAtById['A-1'] = DateTime.now().add(
        const Duration(minutes: 5),
      );

      final later = session(reader: _ModifiedFailsOnce(gallery));
      await later.resolveTileThumbnail(row(), target: target);
      await later.originChecks;
      expect(dropped, isEmpty);
      await later.resolveTileThumbnail(row(), target: const Size(1600, 1600));
      await later.originChecks;

      expect(dropped, ['m-A-1']);
      expect(await disk.cached(row(), 1600, 1600), isNull);
    });

    test('after a failed write, bytes held from before an edit are not '
        'written as a copy', () async {
      final resolver = session(diskCopies: _FirstPutFails(store));
      // The write fails; the bytes stay in memory.
      final first = await resolver.resolveTileThumbnail(row(), target: target);
      expect(first, isA<BytesData>());
      final edited = Uint8List.fromList([0xFF, 0xD8, 7, 7, 0xFF, 0xD9]);
      gallery
        ..remove('A-1')
        ..add(FakeGalleryAsset(id: 'A-1', bytes: edited, takenAt: taken));

      await resolver.resolveTileThumbnail(row(), target: target);

      final copy = await disk.cached(row(), 800, 800);
      if (copy != null) expect(await copy.readAsBytes(), edited);
    });

    test('empty bytes from the library do not stop fresh reads', () async {
      gallery.add(FakeGalleryAsset(id: 'A-0', bytes: bytes, takenAt: taken));
      final resolver = session(reader: _EmptyThumbnailFor('A-0', gallery));
      await resolver.resolveTileThumbnail(row(), target: target);
      final empty = await resolver.resolveTileThumbnail(
        row(assetId: 'A-0'),
        target: target,
      );
      expect(empty, isA<BytesData>());
      await disk.removeCopy(row(), 800, 800);
      final edited = Uint8List.fromList([0xFF, 0xD8, 7, 7, 0xFF, 0xD9]);
      gallery
        ..remove('A-1')
        ..add(FakeGalleryAsset(id: 'A-1', bytes: edited, takenAt: taken));

      final data = await resolver.resolveTileThumbnail(row(), target: target);

      expect(await (data as FileData).file.readAsBytes(), edited);
    });

    test(
      'an edit reported in the same second as the copy counts as newer',
      () async {
        await session().resolveTileThumbnail(row(), target: target);
        final copy = (await disk.cached(row(), 800, 800))!;
        final written = await copy.lastModified();
        // photo_manager reports whole seconds; the edit may have come after
        // the copy within the second it names.
        gallery.modifiedAtById['A-1'] = DateTime.fromMillisecondsSinceEpoch(
          written.millisecondsSinceEpoch ~/ 1000 * 1000,
        );

        final later = session();
        await later.resolveTileThumbnail(row(), target: target);
        await later.originChecks;

        expect(dropped, ['m-A-1']);
      },
    );
  });

  // Second extra-high review of PR #5341.
  group('second extra-high review', () {
    test('a tile asking while another is writing the same copy waits for '
        'it rather than asking Photos again', () async {
      final copies = _HeldPut(store);
      final resolver = session(diskCopies: copies);

      final first = resolver.resolveTileThumbnail(row(), target: target);
      await copies.putStarted.future;
      final second = resolver.resolveTileThumbnail(row(), target: target);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      copies.release.complete();
      final results = await Future.wait([first, second]);

      expect(gallery.thumbnailReads, 1);
      expect(results, everyElement(isA<FileData>()));
    });

    test('a check that never answers is given up, and asked again for the '
        'next copy', () async {
      final first = session();
      await first.resolveTileThumbnail(row(), target: target);
      await first.resolveTileThumbnail(row(), target: const Size(1600, 1600));
      gallery.modifiedAtById['A-1'] = DateTime.now().add(
        const Duration(minutes: 5),
      );

      final later = session(
        reader: _ModifiedHangsOnce(gallery),
        checkTimeout: const Duration(milliseconds: 50),
      );
      await later.resolveTileThumbnail(row(), target: target);
      await later.originChecks;
      expect(dropped, isEmpty);
      await later.resolveTileThumbnail(row(), target: const Size(1600, 1600));
      await later.originChecks;

      expect(dropped, ['m-A-1']);
    });
  });

  // Copilot's second review of PR #5341.
  group('Copilot second review', () {
    test('a thumbnail read that fails is a retryable placeholder, not a '
        'throw', () async {
      final data = await session(
        reader: _ThumbnailThrows(gallery),
      ).resolveTileThumbnail(row(), target: target);

      expect(data, isA<UnavailableData>());
      expect((data as UnavailableData).kind, UnavailableKind.stillFetching);
    });

    test('bytes from a fetch that started before an edit are not written '
        'as a copy', () async {
      final slow = _SlowFirstThumbnail(gallery);
      final resolver = session(reader: slow);
      // The upload path asks for the same size first; its read is slow.
      final upload = resolver.resolveThumbnail(row(), target: target);
      await slow.started.future;
      final edited = Uint8List.fromList([0xFF, 0xD8, 7, 7, 0xFF, 0xD9]);
      gallery
        ..remove('A-1')
        ..add(FakeGalleryAsset(id: 'A-1', bytes: edited, takenAt: taken));

      final tile = resolver.resolveTileThumbnail(row(), target: target);
      // Long enough for the tile's disk miss to join the fetch in flight.
      await Future<void>.delayed(const Duration(milliseconds: 100));
      slow.release.complete();
      await Future.wait([upload, tile]);

      final copy = await disk.cached(row(), 800, 800);
      if (copy != null) expect(await copy.readAsBytes(), edited);
    });

    test(
      'a failed check is asked again when the same copy is shown again',
      () async {
        await session().resolveTileThumbnail(row(), target: target);
        gallery.modifiedAtById['A-1'] = DateTime.now().add(
          const Duration(minutes: 5),
        );

        final later = session(reader: _ModifiedFailsOnce(gallery));
        await later.resolveTileThumbnail(row(), target: target);
        await later.originChecks;
        expect(dropped, isEmpty);
        await later.resolveTileThumbnail(row(), target: target);
        await later.originChecks;

        expect(dropped, ['m-A-1']);
      },
    );
  });
}

/// The library, except that the first existence check says the photo is
/// gone.
class _ExistsFailsOnce implements GalleryAssetReader {
  _ExistsFailsOnce(this.inner);
  final GalleryAssetReader inner;
  var _failed = false;

  @override
  Future<bool> exists(String assetId) async {
    if (_failed) return inner.exists(assetId);
    _failed = true;
    return false;
  }

  @override
  Future<DateTime?> modifiedAt(String assetId) => inner.modifiedAt(assetId);

  @override
  Future<Uint8List?> thumbnailBytes(String assetId, int width, int height) =>
      inner.thumbnailBytes(assetId, width, height);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The library, except that the first modification lookup fails, as a
/// platform channel can.
class _ModifiedFailsOnce implements GalleryAssetReader {
  _ModifiedFailsOnce(this.inner);
  final GalleryAssetReader inner;
  var _failed = false;

  @override
  Future<DateTime?> modifiedAt(String assetId) async {
    if (_failed) return inner.modifiedAt(assetId);
    _failed = true;
    throw StateError('channel failed');
  }

  @override
  Future<bool> exists(String assetId) => inner.exists(assetId);

  @override
  Future<Uint8List?> thumbnailBytes(String assetId, int width, int height) =>
      inner.thumbnailBytes(assetId, width, height);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The library, except that asset [id]'s thumbnail comes back empty.
class _EmptyThumbnailFor implements GalleryAssetReader {
  _EmptyThumbnailFor(this.id, this.inner);
  final String id;
  final GalleryAssetReader inner;

  @override
  Future<Uint8List?> thumbnailBytes(
    String assetId,
    int width,
    int height,
  ) async => assetId == id
      ? Uint8List(0)
      : await inner.thumbnailBytes(assetId, width, height);

  @override
  Future<bool> exists(String assetId) => inner.exists(assetId);

  @override
  Future<DateTime?> modifiedAt(String assetId) => inner.modifiedAt(assetId);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Disk copies whose first write fails, as a full disk would.
class _FirstPutFails extends GalleryDiskThumbnails {
  _FirstPutFails(MediaCacheStore store) : super(store: () async => store);
  var _failed = false;

  @override
  Future<File?> put(
    MediaItem item,
    int width,
    int height,
    Uint8List bytes,
  ) async {
    if (_failed) return super.put(item, width, height, bytes);
    _failed = true;
    return null;
  }
}

/// Disk copies whose writes wait for [release], saying when the first one
/// starts.
class _HeldPut extends GalleryDiskThumbnails {
  _HeldPut(MediaCacheStore store) : super(store: () async => store);
  final putStarted = Completer<void>();
  final release = Completer<void>();

  @override
  Future<File?> put(
    MediaItem item,
    int width,
    int height,
    Uint8List bytes,
  ) async {
    if (!putStarted.isCompleted) putStarted.complete();
    await release.future;
    return super.put(item, width, height, bytes);
  }
}

/// The library, except that the first modification lookup never answers.
class _ModifiedHangsOnce implements GalleryAssetReader {
  _ModifiedHangsOnce(this.inner);
  final GalleryAssetReader inner;
  var _hung = false;

  @override
  Future<DateTime?> modifiedAt(String assetId) {
    if (_hung) return inner.modifiedAt(assetId);
    _hung = true;
    return Completer<DateTime?>().future;
  }

  @override
  Future<bool> exists(String assetId) => inner.exists(assetId);

  @override
  Future<Uint8List?> thumbnailBytes(String assetId, int width, int height) =>
      inner.thumbnailBytes(assetId, width, height);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The library, except that reading a thumbnail fails, as a platform
/// channel can.
class _ThumbnailThrows implements GalleryAssetReader {
  _ThumbnailThrows(this.inner);
  final GalleryAssetReader inner;

  @override
  Future<Uint8List?> thumbnailBytes(String assetId, int width, int height) =>
      Future.error(StateError('channel failed'));

  @override
  Future<bool> exists(String assetId) => inner.exists(assetId);

  @override
  Future<DateTime?> modifiedAt(String assetId) => inner.modifiedAt(assetId);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The library, except that the first thumbnail read waits for [release]
/// and hands over what the photo was when it started.
class _SlowFirstThumbnail implements GalleryAssetReader {
  _SlowFirstThumbnail(this.inner);
  final GalleryAssetReader inner;
  final started = Completer<void>();
  final release = Completer<void>();

  @override
  Future<Uint8List?> thumbnailBytes(
    String assetId,
    int width,
    int height,
  ) async {
    if (started.isCompleted) {
      return inner.thumbnailBytes(assetId, width, height);
    }
    final before = await inner.thumbnailBytes(assetId, width, height);
    started.complete();
    await release.future;
    return before;
  }

  @override
  Future<bool> exists(String assetId) => inner.exists(assetId);

  @override
  Future<DateTime?> modifiedAt(String assetId) => inner.modifiedAt(assetId);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
