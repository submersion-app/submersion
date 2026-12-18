import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/marine_life/data/repositories/species_cover_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/repositories/media_species_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';

import '../../../helpers/test_database.dart';
import 'repositories/species_photo_fixtures.dart';

/// A photo kept with no place is uploaded once it is a species cover, so
/// the cover reaches the diver's other devices (issue #5771).
void main() {
  late AppDatabase db;
  late MediaRepository repo;
  late SpeciesCoverRepository covers;

  setUp(() async {
    db = await setUpTestDatabase();
    repo = MediaRepository();
    covers = SpeciesCoverRepository();
    await insertTestDiver('d1');
    await insertTestSpecies(id: 's1', name: 'Manta');
  });
  tearDown(tearDownTestDatabase);

  Future<MediaItem> unplaced(
    String name, {
    MediaType type = MediaType.photo,
    MediaSourceType source = MediaSourceType.platformGallery,
  }) => repo.createMedia(
    MediaItem(
      id: '',
      mediaType: type,
      sourceType: source,
      platformAssetId: 'asset-$name',
      originalFilename: name,
      retainInLibrary: true,
      takenAt: DateTime(2026, 1, 1),
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    ),
  );

  /// Makes [photo] the cover of s1 the way the app does: tagged with the
  /// species, then chosen.
  Future<void> coverOf(MediaItem photo) async {
    await MediaSpeciesRepository().addTag(mediaId: photo.id, speciesId: 's1');
    await covers.setCover(diverId: 'd1', speciesId: 's1', mediaId: photo.id);
  }

  /// Marks [photo] as copied into [store].
  Future<void> copiedTo(MediaItem photo, String store) =>
      (db.update(db.media)..where((t) => t.id.equals(photo.id))).write(
        MediaCompanion(
          remoteUploadedAt: const Value(1),
          remoteStoreId: Value(store),
        ),
      );

  test(
    'an unplaced photo that is a species cover is a backfill candidate',
    () async {
      final photo = await unplaced('cover.jpg');
      await coverOf(photo);

      expect(await repo.getBackfillCandidateIds(), contains(photo.id));
      expect((await repo.countUploadProgress()).total, 1);
    },
  );

  test(
    'an unplaced photo only tagged with a species is not a candidate',
    () async {
      final photo = await unplaced('tagged.jpg');
      await MediaSpeciesRepository().addTag(mediaId: photo.id, speciesId: 's1');

      expect(await repo.getBackfillCandidateIds(), isNot(contains(photo.id)));
      expect((await repo.countUploadProgress()).total, 0);
    },
  );

  test('a cleared cover makes nothing eligible', () async {
    final photo = await unplaced('was-cover.jpg');
    await coverOf(photo);
    await covers.clearCover(diverId: 'd1', speciesId: 's1');

    expect(await repo.getBackfillCandidateIds(), isEmpty);
  });

  test('a kept video that is a species cover is not a candidate', () async {
    // Only photos: a cover never uploads a whole video.
    final clip = await unplaced('clip.mp4', type: MediaType.video);
    await coverOf(clip);

    expect(await repo.getBackfillCandidateIds(), isNot(contains(clip.id)));
  });

  group('isUploadCandidate', () {
    test('a kept photo that is a cover, not yet copied', () async {
      final photo = await unplaced('cover.jpg');
      await coverOf(photo);

      expect(await repo.isUploadCandidate(photo.id), isTrue);
    });

    test('not once copied as a compressed rendition', () async {
      final photo = await unplaced('small.jpg');
      await coverOf(photo);
      await (db.update(db.media)..where((t) => t.id.equals(photo.id))).write(
        const MediaCompanion(remoteCompressedUploadedAt: Value(1)),
      );

      expect(await repo.isUploadCandidate(photo.id), isFalse);
    });

    test('not a link to a web address', () async {
      final link = await unplaced(
        'web.jpg',
        source: MediaSourceType.networkUrl,
      );
      await coverOf(link);

      expect(await repo.isUploadCandidate(link.id), isFalse);
    });

    test('not a row that does not exist', () async {
      expect(await repo.isUploadCandidate('missing'), isFalse);
    });
  });

  test('a cover whose photo lost its species tag is not a candidate', () async {
    // The gallery shows no cover for it any more; nor is it uploaded.
    final photo = await unplaced('untagged.jpg');
    await coverOf(photo);
    await MediaSpeciesRepository().removeTag(
      mediaId: photo.id,
      speciesId: 's1',
    );

    expect(await repo.getBackfillCandidateIds(), isNot(contains(photo.id)));
    expect(await repo.isUploadCandidate(photo.id), isFalse);
  });

  group('isUploadCandidate in a store', () {
    test('copied to another store is a candidate for this one', () async {
      final photo = await unplaced('moved.jpg');
      await coverOf(photo);
      await copiedTo(photo, 'store-a');

      expect(
        await repo.isUploadCandidate(photo.id, storeId: 'store-b'),
        isTrue,
      );
      expect(await repo.isUploadCandidate(photo.id), isFalse);
    });

    test('not when this device does not take over other stores', () async {
      final photo = await unplaced('theirs.jpg');
      await coverOf(photo);
      await copiedTo(photo, 'store-a');

      expect(
        await repo.isUploadCandidate(
          photo.id,
          storeId: 'store-b',
          takesOver: false,
        ),
        isFalse,
      );
    });

    test('copied in this store is not a candidate', () async {
      final photo = await unplaced('here.jpg');
      await coverOf(photo);
      await copiedTo(photo, 'store-b');

      expect(
        await repo.isUploadCandidate(photo.id, storeId: 'store-b'),
        isFalse,
      );
    });
  });

  group('countHeldOnlyInStore', () {
    /// [photo] as converted to cloud-backed: only [store] holds it.
    Future<void> heldOnlyIn(MediaItem photo, String store) =>
        (db.update(db.media)..where((t) => t.id.equals(photo.id))).write(
          MediaCompanion(
            sourceType: const Value('mediaStore'),
            remoteUploadedAt: const Value(1),
            remoteStoreId: Value(store),
            platformAssetId: const Value(null),
          ),
        );

    test('counts a kept cover only the store holds', () async {
      final photo = await unplaced('cloud-cover.jpg');
      await coverOf(photo);
      await heldOnlyIn(photo, 'store-a');

      expect(await repo.countHeldOnlyInStore('store-a'), 1);
    });

    test('not a kept photo that is no cover', () async {
      final photo = await unplaced('cloud-kept.jpg');
      await heldOnlyIn(photo, 'store-a');

      expect(await repo.countHeldOnlyInStore('store-a'), 0);
    });
  });
}
