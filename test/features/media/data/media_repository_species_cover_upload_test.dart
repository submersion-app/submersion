import 'package:flutter_test/flutter_test.dart';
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
  late MediaRepository repo;
  late SpeciesCoverRepository covers;

  setUp(() async {
    await setUpTestDatabase();
    repo = MediaRepository();
    covers = SpeciesCoverRepository();
    await insertTestDiver('d1');
    await insertTestSpecies(id: 's1', name: 'Manta');
  });
  tearDown(tearDownTestDatabase);

  Future<MediaItem> unplaced(String name) => repo.createMedia(
    MediaItem(
      id: '',
      mediaType: MediaType.photo,
      sourceType: MediaSourceType.platformGallery,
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
}
