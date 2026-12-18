import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/marine_life/domain/entities/sighting_abundance.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/media/data/repositories/media_owner_link_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/repositories/media_species_repository.dart';
import 'package:submersion/features/media/data/services/species_tagging_service.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';

import '../../../../helpers/test_database.dart';
import '../repositories/species_photo_fixtures.dart';

void main() {
  late SpeciesRepository species;
  late MediaSpeciesRepository tags;
  late SpeciesTaggingService service;

  setUp(() async {
    await setUpTestDatabase();
    species = SpeciesRepository();
    tags = MediaSpeciesRepository();
    service = SpeciesTaggingService(
      tags: tags,
      media: MediaRepository(),
      species: species,
    );
    await insertTestSite('s1', 'Blue Hole');
    await insertTestDive(id: 'd1', at: DateTime(2024, 1, 10), siteId: 's1');
    await insertTestSpecies(id: 'sp_whale_shark', name: 'Whale Shark');
    await insertTestMedia(id: 'p1', diveId: 'd1');
    await insertTestMedia(id: 'p2', diveId: 'd1');
    await insertTestMedia(id: 'site-photo', siteId: 's1');
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  test('tagging adds the missing sighting and links the tag to it', () async {
    expect(await species.getSightingsForDive('d1'), isEmpty);

    final tag = await service.tagPhoto(
      mediaId: 'p1',
      speciesId: 'sp_whale_shark',
    );

    final sightings = await species.getSightingsForDive('d1');
    expect(sightings.single.speciesId, 'sp_whale_shark');
    expect(sightings.single.count, 1);
    expect(tag.sightingId, sightings.single.id);
  });

  test('a second photo on the same dive reuses the sighting', () async {
    final first = await service.tagPhoto(
      mediaId: 'p1',
      speciesId: 'sp_whale_shark',
    );
    final second = await service.tagPhoto(
      mediaId: 'p2',
      speciesId: 'sp_whale_shark',
    );

    expect(second.sightingId, first.sightingId);
    expect(await species.getSightingsForDive('d1'), hasLength(1));
  });

  test('an existing sighting is linked, not duplicated', () async {
    final existing = await species.addSighting(
      diveId: 'd1',
      speciesId: 'sp_whale_shark',
      abundance: SightingAbundance.exact,
      count: 3,
    );

    final tag = await service.tagPhoto(
      mediaId: 'p1',
      speciesId: 'sp_whale_shark',
    );

    expect(tag.sightingId, existing.id);
    expect((await species.getSightingsForDive('d1')).single.count, 3);
  });

  test('a site-only photo is tagged without a sighting', () async {
    final tag = await service.tagPhoto(
      mediaId: 'site-photo',
      speciesId: 'sp_whale_shark',
    );

    expect(tag.sightingId, isNull);
    expect(await species.getSightingsForDive('d1'), isEmpty);
  });

  // Issue #5845: a sighting that exists only because of a photo's tag goes
  // when the tag does.
  group('untagging', () {
    test('takes the sighting the tag logged', () async {
      final tag = await service.tagPhoto(
        mediaId: 'p1',
        speciesId: 'sp_whale_shark',
      );
      expect(tag.createdSighting, isTrue);

      await service.untagPhoto(mediaId: 'p1', speciesId: 'sp_whale_shark');

      expect(await tags.getTagsForMedia('p1'), isEmpty);
      expect(await species.getSightingsForDive('d1'), isEmpty);
    });

    test('keeps a sighting the diver logged before tagging', () async {
      final logged = await species.addSighting(
        diveId: 'd1',
        speciesId: 'sp_whale_shark',
      );
      final tag = await service.tagPhoto(
        mediaId: 'p1',
        speciesId: 'sp_whale_shark',
      );
      expect(tag.createdSighting, isFalse);

      await service.untagPhoto(mediaId: 'p1', speciesId: 'sp_whale_shark');

      expect((await species.getSightingsForDive('d1')).map((s) => s.id), [
        logged.id,
      ]);
    });

    test('keeps a sighting the diver changed since', () async {
      await service.tagPhoto(mediaId: 'p1', speciesId: 'sp_whale_shark');
      final sighting = (await species.getSightingsForDive('d1')).single;
      await species.updateSighting(sighting.copyWith(notes: 'Circled twice'));

      await service.untagPhoto(mediaId: 'p1', speciesId: 'sp_whale_shark');

      expect(await species.getSightingsForDive('d1'), hasLength(1));
    });

    for (final order in [
      ['p1', 'p2'],
      ['p2', 'p1'],
    ]) {
      test('two photos of one sighting: it goes with the last tag '
          '(${order.join(' then ')})', () async {
        await service.tagPhoto(mediaId: 'p1', speciesId: 'sp_whale_shark');
        await service.tagPhoto(mediaId: 'p2', speciesId: 'sp_whale_shark');

        await service.untagPhoto(
          mediaId: order.first,
          speciesId: 'sp_whale_shark',
        );
        expect(await species.getSightingsForDive('d1'), hasLength(1));

        await service.untagPhoto(
          mediaId: order.last,
          speciesId: 'sp_whale_shark',
        );
        expect(await species.getSightingsForDive('d1'), isEmpty);
      });
    }
  });

  test('tagPhotos tags what it can and reports the rest', () async {
    final result = await service.tagPhotos(
      mediaIds: ['p1', 'missing', 'p2'],
      speciesId: 'sp_whale_shark',
    );

    expect(result.tagged, 2);
    expect(result.failures.keys, ['missing']);
    expect(await tags.getTagsForMedia('p1'), hasLength(1));
    expect(await tags.getTagsForMedia('p2'), hasLength(1));
  });

  // Issue #5272: a photo on two dives logs its sighting on the dive it was
  // taken on.
  group('a photo linked to two dives', () {
    setUp(() async {
      await insertTestDive(id: 'd2', at: DateTime(2024, 1, 11, 10));
    });

    Future<void> onBoth(String id, DateTime takenAt) async {
      await insertTestMedia(id: id, diveId: 'd1', takenAt: takenAt);
      await MediaOwnerLinkRepository().link(
        id,
        const MediaOwnerRef(MediaOwnerKind.dive, 'd2'),
      );
    }

    test('logs the sighting on the dive it was taken on', () async {
      await onBoth('both', DateTime(2024, 1, 11, 10, 20));

      await service.tagPhoto(mediaId: 'both', speciesId: 'sp_whale_shark');

      expect(await species.getSightingsForDive('d1'), isEmpty);
      expect(await species.getSightingsForDive('d2'), hasLength(1));
    });

    test('taken outside both dives: on the first dive link', () async {
      await onBoth('both', DateTime(2024, 3, 1));

      await service.tagPhoto(mediaId: 'both', speciesId: 'sp_whale_shark');

      expect(await species.getSightingsForDive('d1'), hasLength(1));
      expect(await species.getSightingsForDive('d2'), isEmpty);
    });
  });
}
