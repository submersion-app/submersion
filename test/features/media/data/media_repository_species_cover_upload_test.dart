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

  test(
    'an unplaced photo that is a species cover is a backfill candidate',
    () async {
      final photo = await unplaced('cover.jpg');
      await covers.setCover(diverId: 'd1', speciesId: 's1', mediaId: photo.id);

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
    await covers.setCover(diverId: 'd1', speciesId: 's1', mediaId: photo.id);
    await covers.clearCover(diverId: 'd1', speciesId: 's1');

    expect(await repo.getBackfillCandidateIds(), isEmpty);
  });

  test('a kept video that is a species cover is not a candidate', () async {
    // Only photos: a cover never uploads a whole video.
    final clip = await unplaced('clip.mp4', type: MediaType.video);
    await covers.setCover(diverId: 'd1', speciesId: 's1', mediaId: clip.id);

    expect(await repo.getBackfillCandidateIds(), isNot(contains(clip.id)));
  });

  group('isUploadCandidate', () {
    test('a kept photo that is a cover, not yet copied', () async {
      final photo = await unplaced('cover.jpg');
      await covers.setCover(diverId: 'd1', speciesId: 's1', mediaId: photo.id);

      expect(await repo.isUploadCandidate(photo.id), isTrue);
    });

    test('not once copied as a compressed rendition', () async {
      final photo = await unplaced('small.jpg');
      await covers.setCover(diverId: 'd1', speciesId: 's1', mediaId: photo.id);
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
      await covers.setCover(diverId: 'd1', speciesId: 's1', mediaId: link.id);

      expect(await repo.isUploadCandidate(link.id), isFalse);
    });

    test('not a row that does not exist', () async {
      expect(await repo.isUploadCandidate('missing'), isFalse);
    });
  });
}
