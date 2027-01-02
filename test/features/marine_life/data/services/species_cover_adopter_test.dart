import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/marine_life/data/repositories/species_cover_repository.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/marine_life/data/services/species_cover_adopter.dart';
import 'package:submersion/features/marine_life/domain/entities/species_cover.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/repositories/media_species_repository.dart';
import 'package:submersion/features/media/data/services/asset_resolution_service.dart';
import 'package:submersion/features/media/data/services/enrichment_service.dart';
import 'package:submersion/features/media/data/services/existing_media_matcher.dart';
import 'package:submersion/features/media/data/services/linked_gallery_assets.dart';
import 'package:submersion/features/media/data/services/local_bookmark_storage.dart';
import 'package:submersion/features/media/data/services/local_file_handle_factory.dart';
import 'package:submersion/features/media/data/services/local_file_link_service.dart';
import 'package:submersion/features/media/data/services/local_media_platform.dart';
import 'package:submersion/features/media/data/services/media_import_service.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/data/services/species_tagging_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media_store/domain/library_thumbnail_rule.dart';

import '../../../../helpers/test_database.dart';
import '../../../media/data/repositories/species_photo_fixtures.dart';

/// Tags as the real service does, or fails when asked to.
class _Tagging extends SpeciesTaggingService {
  _Tagging()
    : super(
        tags: MediaSpeciesRepository(),
        media: MediaRepository(),
        species: SpeciesRepository(),
      );

  bool fail = false;

  @override
  Future<MediaSpeciesTag> tagPhoto({
    required String mediaId,
    required String speciesId,
  }) {
    if (fail) throw StateError('tagging failed');
    return super.tagPhoto(mediaId: mediaId, speciesId: speciesId);
  }
}

/// A media repository whose upload lookups fail.
class _FailingLookups extends MediaRepository {
  @override
  Future<bool> isUploadCandidate(
    String mediaId, {
    String? storeId,
    bool takesOver = true,
    LibraryThumbnailRule library = LibraryThumbnailRule.off,
  }) => Future.error(StateError('lookup failed'));
}

/// A media repository that cannot write a new row.
class _FailingCreate extends MediaRepository {
  @override
  Future<MediaItem> createMedia(MediaItem item) =>
      Future.error(StateError('disk full'));
}

/// Mints a bookmark for any path, as macOS does for a picked one.
class _Platform extends Fake implements LocalMediaPlatform {
  bool fail = false;

  @override
  Future<Uint8List> createBookmark(String filePath) async {
    if (fail) throw StateError('no access');
    return Uint8List.fromList([1]);
  }
}

/// This device's keychain, which no sync fills.
class _Bookmarks extends Fake implements LocalBookmarkStorage {
  final blobs = <String, Uint8List>{};

  @override
  Future<void> write(String bookmarkRef, Uint8List blob) async =>
      blobs[bookmarkRef] = blob;

  @override
  Future<Uint8List?> read(String bookmarkRef) async => blobs[bookmarkRef];
}

/// Picking a picture from outside the app to stand for a species (issue
/// #5771).
void main() {
  late AppDatabase db;
  late MediaRepository media;
  late SpeciesCoverRepository covers;
  late _Tagging tagging;
  late List<String> enqueued;
  late SpeciesCoverAdopter adopter;
  late int matchersBuilt;
  late _Platform platform;
  late _Bookmarks bookmarks;

  SpeciesCoverAdopter build({
    LinkedGalleryAssets linked = const LinkedGalleryAssets(),
    MediaRepository? mediaRepository,
    String? storeId,
  }) {
    final files = LocalFileLinkService(
      mediaRepository: mediaRepository ?? media,
      handles: LocalFileHandleFactory(
        platform: platform,
        bookmarkStorage: bookmarks,
        usesSecurityScopedBookmarks: true,
        keepsPathBesideBookmark: true,
      ),
      readMetadata: (_) async => null,
      onMediaCreated: enqueued.add,
    );
    return SpeciesCoverAdopter(
      imports: MediaImportService(
        mediaRepository: mediaRepository ?? media,
        enrichmentService: const EnrichmentService(),
        onMediaCreated: enqueued.add,
        linkedGalleryAssets: linked,
        linkExisting: (item) => ExistingMediaLinker(db).linkExisting(item),
      ),
      media: mediaRepository ?? media,
      matcher: () {
        matchersBuilt++;
        return ExistingMediaMatcher(db);
      },
      linkedGalleryAssets: linked,
      linkFile: files.linkFileUnplaced,
      keepReadable: files.keepReadable,
      tagging: tagging,
      covers: covers,
      enqueueUpload: enqueued.add,
      storeScope: () async => (
        storeId: storeId,
        takesOver: true,
        library: LibraryThumbnailRule.off,
      ),
    );
  }

  setUp(() async {
    db = await setUpTestDatabase();
    media = MediaRepository();
    covers = SpeciesCoverRepository();
    tagging = _Tagging();
    enqueued = [];
    matchersBuilt = 0;
    platform = _Platform();
    bookmarks = _Bookmarks();
    await insertTestDiver('d1');
    await insertTestSpecies(id: 's1', name: 'Manta');
    adopter = build();
  });
  tearDown(tearDownTestDatabase);

  AssetInfo galleryAsset(String id) => AssetInfo(
    id: id,
    type: AssetType.image,
    createDateTime: DateTime(2020, 5, 1),
    width: 4000,
    height: 3000,
    filename: '$id.jpg',
  );

  AssetInfo fileAsset(String path) => AssetInfo(
    id: 'desktop-key',
    type: AssetType.image,
    createDateTime: DateTime(2020, 5, 1),
    width: 4000,
    height: 3000,
    filename: 'manta.jpg',
    filePath: path,
  );

  MediaItem row({
    String? platformAssetId,
    String? localPath,
    String? diveId,
    bool retain = false,
  }) => MediaItem(
    id: '',
    mediaType: MediaType.photo,
    sourceType: localPath != null
        ? MediaSourceType.localFile
        : MediaSourceType.platformGallery,
    platformAssetId: platformAssetId,
    localPath: localPath,
    diveId: diveId,
    retainInLibrary: retain,
    takenAt: DateTime(2020, 5, 1),
    createdAt: DateTime(2020, 5, 1),
    updatedAt: DateTime(2020, 5, 1),
  );

  Future<int> mediaCount() async => (await db.select(db.media).get()).length;

  /// Marks [id] as already in cloud copies.
  Future<void> copied(String id, {bool compressed = false}) =>
      (db.update(db.media)..where((t) => t.id.equals(id))).write(
        compressed
            ? const MediaCompanion(remoteCompressedUploadedAt: Value(1))
            : const MediaCompanion(remoteUploadedAt: Value(1)),
      );

  test(
    'a new picture is kept with no place, tagged and made the cover',
    () async {
      final id = await adopter.adopt(
        diverId: 'd1',
        speciesId: 's1',
        asset: galleryAsset('stock-1'),
      );

      final saved = await media.getMediaById(id);
      expect(saved!.retainInLibrary, isTrue);
      expect(saved.platformAssetId, 'stock-1');
      expect(await MediaSpeciesRepository().findTag(id, 's1'), isNotNull);
      expect((await covers.coversFor('d1'))['s1']!.mediaId, id);
      expect(enqueued, [id]);
    },
  );

  // A cover held by the page's sitting is written inside the save's
  // transaction, and queued only once that commits (issue #5916).
  test('adopt with queueUpload false queues nothing until asked', () async {
    final id = await adopter.adopt(
      diverId: 'd1',
      speciesId: 's1',
      asset: galleryAsset('stock-1'),
      queueUpload: false,
    );

    expect((await covers.coversFor('d1'))['s1']!.mediaId, id);
    expect(enqueued, isEmpty);

    await adopter.queueIfNewlyEligible(id);
    expect(enqueued, [id]);
  });

  test('previewOf gives an unsaved item of the picture', () async {
    final preview = adopter.previewOf(galleryAsset('stock-1'));
    final file = adopter.previewOf(fileAsset('/photos/manta.jpg'));

    expect(preview.id, isNotEmpty);
    expect(preview.platformAssetId, 'stock-1');
    expect(file.localPath, '/photos/manta.jpg');
    expect(file.platformAssetId, isNull);
    expect(preview.id, isNot(file.id));
    expect(await mediaCount(), 0);
  });

  test("a picture already on the diver's dive is reused", () async {
    await insertTestDive(id: 'dive1', at: DateTime(2020, 5, 1), diverId: 'd1');
    final existing = await media.createMedia(
      row(platformAssetId: 'reef-1', diveId: 'dive1'),
    );
    await copied(existing.id);
    final before = await mediaCount();

    final id = await adopter.adopt(
      diverId: 'd1',
      speciesId: 's1',
      asset: galleryAsset('reef-1'),
    );

    expect(id, existing.id);
    expect(await mediaCount(), before);
    expect((await covers.coversFor('d1'))['s1']!.mediaId, existing.id);
    // Already in cloud copies through its dive: nothing to upload again.
    expect(enqueued, isEmpty);
  });

  test('a picture already kept with no place is reused', () async {
    final existing = await media.createMedia(
      row(localPath: '/pictures/manta.jpg', retain: true),
    );
    final before = await mediaCount();

    final id = await adopter.adopt(
      diverId: 'd1',
      speciesId: 's1',
      asset: fileAsset('/pictures/manta.jpg'),
    );

    expect(id, existing.id);
    expect(await mediaCount(), before);
    expect(enqueued, [existing.id]);
  });

  test('an import that fails is reported and the cover kept', () async {
    final prior = await media.createMedia(
      row(platformAssetId: 'old2', retain: true),
    );
    await covers.setCover(diverId: 'd1', speciesId: 's1', mediaId: prior.id);
    adopter = build(mediaRepository: _FailingCreate());

    await expectLater(
      adopter.adopt(
        diverId: 'd1',
        speciesId: 's1',
        asset: galleryAsset('stock-3'),
      ),
      throwsStateError,
    );
    expect((await covers.coversFor('d1'))['s1']!.mediaId, prior.id);
    expect(enqueued, isEmpty);
  });

  test('a picture another device kept with no place is reused', () async {
    // The row synced from the iPhone carries its asset id; this device
    // knows the same photo by another.
    adopter = build(
      linked: LinkedGalleryAssets(
        resolve: (item) async => item.platformAssetId == 'iphone-1'
            ? const ResolutionResult(
                localAssetId: 'ipad-1',
                status: ResolutionStatus.resolved,
              )
            : const ResolutionResult(status: ResolutionStatus.unavailable),
      ),
    );
    final existing = await media.createMedia(
      row(platformAssetId: 'iphone-1', retain: true),
    );
    // Kept on the iPhone, so the iPhone is its origin.
    await (db.update(db.media)..where((t) => t.id.equals(existing.id))).write(
      const MediaCompanion(originDeviceId: Value('iphone')),
    );
    final before = await mediaCount();

    final id = await adopter.adopt(
      diverId: 'd1',
      speciesId: 's1',
      asset: galleryAsset('ipad-1'),
    );

    expect(id, existing.id);
    expect(await mediaCount(), before);
    expect((await covers.coversFor('d1'))['s1']!.mediaId, existing.id);
    // The iPhone holds the file and uploads it; this device cannot.
    expect(enqueued, isEmpty);
  });

  test('the matcher is built for each pick, never kept', () async {
    await adopter.adopt(
      diverId: 'd1',
      speciesId: 's1',
      asset: galleryAsset('x1'),
    );
    await adopter.adopt(
      diverId: 'd1',
      speciesId: 's1',
      asset: galleryAsset('x2'),
    );
    expect(matchersBuilt, 2);
  });

  test('when tagging fails the cover is unchanged', () async {
    final prior = await media.createMedia(
      row(platformAssetId: 'old', retain: true),
    );
    await covers.setCover(diverId: 'd1', speciesId: 's1', mediaId: prior.id);
    tagging.fail = true;

    await expectLater(
      adopter.adopt(
        diverId: 'd1',
        speciesId: 's1',
        asset: galleryAsset('stock-2'),
      ),
      throwsStateError,
    );
    expect((await covers.coversFor('d1'))['s1']!.mediaId, prior.id);
    // The new picture is kept but never queued: it is not a cover.
    expect(enqueued, isEmpty);
  });

  // A folder of pictures sets many covers (issue #5694).
  group('adoptFile', () {
    late Directory folder;

    setUp(() async {
      folder = await Directory.systemTemp.createTemp('cover_folder_');
    });
    tearDown(() => folder.delete(recursive: true));

    String photo(String name) {
      final file = File(p.join(folder.path, name))..writeAsBytesSync([1]);
      return file.path;
    }

    /// Sets it over the cover there now, or over [replacing] when the diver
    /// saw another one.
    Future<String> adopt(
      String path, {
      SpeciesCover? Function()? replacing,
    }) async => adopter.adoptFile(
      diverId: 'd1',
      speciesId: 's1',
      path: path,
      replacing: replacing != null
          ? replacing()
          : (await covers.coversFor('d1'))['s1'],
    );

    /// A cover to be left alone when the new one fails.
    Future<String> priorCover() async {
      final prior = await media.createMedia(
        row(platformAssetId: 'old', retain: true),
      );
      await covers.setCover(diverId: 'd1', speciesId: 's1', mediaId: prior.id);
      return prior.id;
    }

    test('links a new file, tags it and makes it the cover', () async {
      final path = photo('manta.jpg');
      final id = await adopt(path);

      final saved = await media.getMediaById(id);
      expect(saved!.localPath, path);
      expect(saved.bookmarkRef, isNotNull);
      expect(saved.retainInLibrary, isTrue);
      expect(await MediaSpeciesRepository().findTag(id, 's1'), isNotNull);
      expect((await covers.coversFor('d1'))['s1']!.mediaId, id);
      expect(enqueued, [id]);
    });

    test('the same file again adds no second row', () async {
      final path = photo('manta.jpg');
      final first = await adopt(path);
      expect(await adopt(path), first);
      expect(await mediaCount(), 1);
    });

    // A row synced from another Mac, or restored from a backup, names a
    // bookmark that only the other keychain holds.
    test('a reused file can be opened here after a restart', () async {
      final path = photo('manta.jpg');
      final id = await adopt(path);
      final ref = (await media.getMediaById(id))!.bookmarkRef!;
      bookmarks.blobs.clear();

      expect(await adopt(path), id);
      expect(bookmarks.blobs.keys, [ref]);
      expect((await media.getMediaById(id))!.bookmarkRef, ref);
    });

    test('a bookmark this device holds is left alone', () async {
      final path = photo('manta.jpg');
      final id = await adopt(path);
      final ref = (await media.getMediaById(id))!.bookmarkRef!;
      final held = bookmarks.blobs[ref] = Uint8List.fromList([7]);

      await adopt(path);
      expect(bookmarks.blobs, {ref: held});
    });

    test('a reused file with no new bookmark is still the cover', () async {
      final path = photo('manta.jpg');
      final id = await adopt(path);
      bookmarks.blobs.clear();
      platform.fail = true;

      expect(await adopt(path), id);
      expect((await covers.coversFor('d1'))['s1']!.mediaId, id);
    });

    test("a file on the diver's dive is reused, and sighted there", () async {
      await insertTestDive(
        id: 'dive1',
        at: DateTime(2020, 5, 1),
        diverId: 'd1',
      );
      final path = photo('manta.jpg');
      final onDive = await media.createMedia(
        row(localPath: path, diveId: 'dive1'),
      );

      expect(await adopt(path), onDive.id);
      expect(await mediaCount(), 1);
      final sighting = (await db.select(db.sightings).get()).single;
      expect(sighting.diveId, 'dive1');
      expect(sighting.speciesId, 's1');
    });

    test('a file that is gone leaves the old cover', () async {
      final prior = await priorCover();
      await expectLater(
        adopt(p.join(folder.path, 'gone.jpg')),
        throwsA(isA<FileSystemException>()),
      );
      expect((await covers.coversFor('d1'))['s1']!.mediaId, prior);
      expect(enqueued, isEmpty);
    });

    test('a linked file that is gone leaves the old cover too', () async {
      final path = photo('manta.jpg');
      await media.createMedia(row(localPath: path, retain: true));
      final prior = await priorCover();
      File(path).deleteSync();

      await expectLater(adopt(path), throwsA(isA<FileSystemException>()));
      expect((await covers.coversFor('d1'))['s1']!.mediaId, prior);
      expect(await db.select(db.mediaSpecies).get(), isEmpty);
    });

    // A cover picked from one file before a folder could be used is linked by
    // its path alone, which a sandboxed Mac forgets.
    test('a file linked by its path alone gets a bookmark', () async {
      final path = photo('manta.jpg');
      final bare = await media.createMedia(row(localPath: path, retain: true));
      expect(bare.bookmarkRef, isNull);

      expect(await adopt(path), bare.id);
      final saved = (await media.getMediaById(bare.id))!;
      expect(saved.bookmarkRef, isNotNull);
      expect(bookmarks.blobs.keys, [saved.bookmarkRef]);
      expect(saved.localPath, path);
      expect(saved.retainInLibrary, isTrue);
    });

    test('a cover chosen since is kept, and nothing is linked', () async {
      final prior = await priorCover();
      await expectLater(
        adopt(photo('manta.jpg'), replacing: () => null),
        throwsA(isA<SpeciesCoverChangedException>()),
      );
      expect((await covers.coversFor('d1'))['s1']!.mediaId, prior);
      expect(await mediaCount(), 1);
      expect(enqueued, isEmpty);
    });

    test('a failing tag leaves the old cover and queues nothing', () async {
      final prior = await priorCover();
      tagging.fail = true;
      await expectLater(adopt(photo('manta.jpg')), throwsStateError);
      expect((await covers.coversFor('d1'))['s1']!.mediaId, prior);
      expect(enqueued, isEmpty);
    });
  });

  group('useTile', () {
    test('a kept photo chosen from the strip is queued', () async {
      final kept = await media.createMedia(
        row(platformAssetId: 'k1', retain: true),
      );
      // The strip lists the species' tagged photos.
      await MediaSpeciesRepository().addTag(mediaId: kept.id, speciesId: 's1');

      await adopter.useTile(diverId: 'd1', speciesId: 's1', mediaId: kept.id);

      expect((await covers.coversFor('d1'))['s1']!.mediaId, kept.id);
      expect(enqueued, [kept.id]);
    });

    test('with queueUpload false nothing is queued', () async {
      final kept = await media.createMedia(
        row(platformAssetId: 'k1', retain: true),
      );
      await MediaSpeciesRepository().addTag(mediaId: kept.id, speciesId: 's1');

      await adopter.useTile(
        diverId: 'd1',
        speciesId: 's1',
        mediaId: kept.id,
        queueUpload: false,
      );

      expect((await covers.coversFor('d1'))['s1']!.mediaId, kept.id);
      expect(enqueued, isEmpty);
    });

    test(
      'a crop keeps its identification and a dive photo is not queued',
      () async {
        await insertTestDive(
          id: 'dive1',
          at: DateTime(2020, 5, 1),
          diverId: 'd1',
        );
        final onDive = await media.createMedia(
          row(platformAssetId: 'd1p', diveId: 'dive1'),
        );
        await copied(onDive.id);

        await adopter.useTile(
          diverId: 'd1',
          speciesId: 's1',
          mediaId: onDive.id,
          identificationId: 'i9',
        );

        expect((await covers.coversFor('d1'))['s1']!.identificationId, 'i9');
        expect(enqueued, isEmpty);
      },
    );

    test(
      'a kept photo copied as a compressed rendition is not queued',
      () async {
        final kept = await media.createMedia(
          row(platformAssetId: 'k3', retain: true),
        );
        await copied(kept.id, compressed: true);

        await adopter.useTile(diverId: 'd1', speciesId: 's1', mediaId: kept.id);

        expect(enqueued, isEmpty);
      },
    );

    test(
      'a kept photo copied to another store is queued for this one',
      () async {
        adopter = build(storeId: 'store-b');
        final kept = await media.createMedia(
          row(platformAssetId: 'k5', retain: true),
        );
        await (db.update(db.media)..where((t) => t.id.equals(kept.id))).write(
          const MediaCompanion(
            remoteUploadedAt: Value(1),
            remoteStoreId: Value('store-a'),
          ),
        );
        await MediaSpeciesRepository().addTag(
          mediaId: kept.id,
          speciesId: 's1',
        );

        await adopter.useTile(diverId: 'd1', speciesId: 's1', mediaId: kept.id);

        expect(enqueued, [kept.id]);
      },
    );

    test('a failing upload check still leaves the new cover set', () async {
      adopter = build(mediaRepository: _FailingLookups());
      final kept = await media.createMedia(
        row(platformAssetId: 'k4', retain: true),
      );

      await adopter.useTile(diverId: 'd1', speciesId: 's1', mediaId: kept.id);

      expect((await covers.coversFor('d1'))['s1']!.mediaId, kept.id);
      expect(enqueued, isEmpty);
    });

    test("another device's kept photo is not queued here", () async {
      final theirs = await media.createMedia(
        row(platformAssetId: 'k2', retain: true),
      );
      await (db.update(db.media)..where((t) => t.id.equals(theirs.id))).write(
        const MediaCompanion(originDeviceId: Value('other-device')),
      );

      await adopter.useTile(diverId: 'd1', speciesId: 's1', mediaId: theirs.id);

      expect(enqueued, isEmpty);
    });
  });

  group('findUnplacedMatch', () {
    test('ignores a row with an owner', () async {
      await insertTestDive(
        id: 'dive1',
        at: DateTime(2020, 5, 1),
        diverId: 'd1',
      );
      await media.createMedia(row(platformAssetId: 'a1', diveId: 'dive1'));

      expect(await media.findUnplacedMatch(platformAssetId: 'a1'), isNull);
    });

    test('returns null with no identity', () async {
      await media.createMedia(row(platformAssetId: 'a2', retain: true));

      expect(await media.findUnplacedMatch(platformAssetId: ' '), isNull);
      expect(await media.findUnplacedMatch(), isNull);
    });

    test('finds a kept row by either identity', () async {
      final byAsset = await media.createMedia(
        row(platformAssetId: 'a3', retain: true),
      );
      final byPath = await media.createMedia(
        row(localPath: '/p/x.jpg', retain: true),
      );

      expect(await media.findUnplacedMatch(platformAssetId: 'a3'), byAsset.id);
      expect(await media.findUnplacedMatch(localPath: '/p/x.jpg'), byPath.id);
    });
  });
}
