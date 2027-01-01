import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/repositories/media_species_repository.dart';
import 'package:submersion/features/media/data/services/species_tagging_service.dart';

import '../../../../helpers/test_database.dart';
import 'species_photo_fixtures.dart';

/// Deleting a tagged photo takes the sighting its tag logged (issue #5845),
/// as removing the tag does: a sighting that exists only because of the
/// photo goes with it, and one the diver logged or changed stays.
void main() {
  late SpeciesRepository species;
  late MediaSpeciesRepository tags;
  late MediaRepository media;
  late SpeciesTaggingService service;

  setUp(() async {
    await setUpTestDatabase();
    species = SpeciesRepository();
    tags = MediaSpeciesRepository();
    media = MediaRepository();
    service = SpeciesTaggingService(tags: tags, media: media, species: species);
    await insertTestSite('s1', 'Blue Hole');
    await insertTestDive(id: 'd1', at: DateTime(2024, 1, 10), siteId: 's1');
    await insertTestSpecies(id: 'sp_a', name: 'Oceanic Whitetip Shark');
    await insertTestMedia(id: 'p1', diveId: 'd1');
    await insertTestMedia(id: 'p2', diveId: 'd1');
  });

  tearDown(tearDownTestDatabase);

  test('deleteMedia takes the sighting the photo\'s tag logged', () async {
    await service.tagPhoto(mediaId: 'p1', speciesId: 'sp_a');

    await media.deleteMedia('p1');

    expect(await tags.getTagsForMedia('p1'), isEmpty);
    expect(await species.getSightingsForDive('d1'), isEmpty);
  });

  test('deleteMedia keeps a sighting the diver logged', () async {
    final logged = await species.addSighting(diveId: 'd1', speciesId: 'sp_a');
    await service.tagPhoto(mediaId: 'p1', speciesId: 'sp_a');

    await media.deleteMedia('p1');

    expect((await species.getSightingsForDive('d1')).map((s) => s.id), [
      logged.id,
    ]);
  });

  test('a photo left behind keeps the sighting, and takes it with its own '
      'tag later', () async {
    await service.tagPhoto(mediaId: 'p1', speciesId: 'sp_a');
    await service.tagPhoto(mediaId: 'p2', speciesId: 'sp_a');

    await media.deleteMultipleMedia(['p1']);

    expect(await species.getSightingsForDive('d1'), hasLength(1));
    expect((await tags.findTag('p2', 'sp_a'))!.createdSighting, isTrue);

    await service.untagPhoto(mediaId: 'p2', speciesId: 'sp_a');
    expect(await species.getSightingsForDive('d1'), isEmpty);
  });

  for (final order in [
    ['p1', 'p2'],
    ['p2', 'p1'],
  ]) {
    test('deleting every photo of the sighting at once takes it '
        '(${order.join(', ')})', () async {
      await service.tagPhoto(mediaId: 'p1', speciesId: 'sp_a');
      await service.tagPhoto(mediaId: 'p2', speciesId: 'sp_a');

      await media.deleteMultipleMedia(order);

      expect(await species.getSightingsForDive('d1'), isEmpty);
    });
  }

  test('a photo keepIf spares keeps its tag and the sighting', () async {
    await service.tagPhoto(mediaId: 'p1', speciesId: 'sp_a');

    final deleted = await media.deleteMultipleMedia([
      'p1',
    ], keepIf: (row, _) => row.id == 'p1');

    expect(deleted, isEmpty);
    expect(await tags.findTag('p1', 'sp_a'), isNotNull);
    expect(await species.getSightingsForDive('d1'), hasLength(1));
  });
}
