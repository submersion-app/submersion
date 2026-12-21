import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/repositories/media_species_repository.dart';
import 'package:submersion/features/media/data/services/species_tag_removal.dart';
import 'package:submersion/features/media/data/services/species_tagging_service.dart';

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
    await insertTestDive(id: 'd1', at: DateTime(2024, 1, 10));
    await insertTestSpecies(id: 'a', name: 'Angelfish');
    await insertTestSpecies(id: 'b', name: 'Barracuda');
    await insertTestMedia(id: 'p1', diveId: 'd1');
    await insertTestMedia(id: 'p2', diveId: 'd1');
    await insertTestMedia(id: 'site-photo');
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  test('the tag row keeps its id, notes and confirmed state', () async {
    final tag = await service.tagPhoto(mediaId: 'p1', speciesId: 'a');
    final db = (await tags.findTag('p1', 'a'))!;
    expect(db.id, tag.id);

    final changed = await service.changeTagSpecies(
      mediaId: 'p1',
      fromSpeciesId: 'a',
      toSpeciesId: 'b',
    );

    expect(changed!.id, tag.id);
    expect(changed.speciesId, 'b');
    expect(changed.unconfirmed, isFalse);
    expect(await tags.findTag('p1', 'a'), isNull);
  });

  test(
    'an app tag stays unconfirmed and links only a sighting that exists',
    () async {
      final tag = await tags.addTag(
        mediaId: 'p1',
        speciesId: 'a',
        unconfirmed: true,
      );

      final changed = await service.changeTagSpecies(
        mediaId: 'p1',
        fromSpeciesId: 'a',
        toSpeciesId: 'b',
      );

      expect(changed!.id, tag.id);
      expect(changed.unconfirmed, isTrue);
      expect(changed.sightingId, isNull);
      expect(await species.getSightingsForDive('d1'), isEmpty);
    },
  );

  test('the sighting the tag created follows it to the new species', () async {
    final tag = await service.tagPhoto(mediaId: 'p1', speciesId: 'a');
    final sightingId = tag.sightingId!;

    final changed = await service.changeTagSpecies(
      mediaId: 'p1',
      fromSpeciesId: 'a',
      toSpeciesId: 'b',
    );

    final sightings = await species.getSightingsForDive('d1');
    expect(sightings.single.id, sightingId);
    expect(sightings.single.speciesId, 'b');
    expect(changed!.sightingId, sightingId);
  });

  test(
    'that sighting merges into the dive\'s own sighting of the species',
    () async {
      final tag = await service.tagPhoto(mediaId: 'p1', speciesId: 'a');
      final own = await species.addSighting(diveId: 'd1', speciesId: 'b');

      final changed = await service.changeTagSpecies(
        mediaId: 'p1',
        fromSpeciesId: 'a',
        toSpeciesId: 'b',
      );

      expect(changed!.id, tag.id);
      expect(changed.sightingId, own.id);
      expect((await species.getSightingsForDive('d1')).single.id, own.id);
    },
  );

  test('another photo keeps the sighting: the tag gets a new one', () async {
    final first = await service.tagPhoto(mediaId: 'p1', speciesId: 'a');
    await service.tagPhoto(mediaId: 'p2', speciesId: 'a');

    final changed = await service.changeTagSpecies(
      mediaId: 'p1',
      fromSpeciesId: 'a',
      toSpeciesId: 'b',
    );

    final sightings = {
      for (final s in await species.getSightingsForDive('d1')) s.speciesId: s,
    };
    expect(sightings.keys, {'a', 'b'});
    expect(changed!.sightingId, sightings['b']!.id);
    expect(changed.createdSighting, isTrue);
    // The old sighting stays and the other photo's tag now holds its mark.
    final other = (await tags.findTag('p2', 'a'))!;
    expect(other.sightingId, sightings['a']!.id);
    expect(other.createdSighting, isTrue);
    expect(first.sightingId, sightings['a']!.id);
  });

  test(
    'a sighting the diver logged stays; the tag links the new one',
    () async {
      final logged = await species.addSighting(diveId: 'd1', speciesId: 'a');
      await service.tagPhoto(mediaId: 'p1', speciesId: 'a');

      await service.changeTagSpecies(
        mediaId: 'p1',
        fromSpeciesId: 'a',
        toSpeciesId: 'b',
      );

      final bySpecies = {
        for (final s in await species.getSightingsForDive('d1')) s.speciesId: s,
      };
      expect(bySpecies['a']!.id, logged.id);
      expect((await tags.findTag('p1', 'b'))!.sightingId, bySpecies['b']!.id);
    },
  );

  test('a sighting the diver edited stays theirs', () async {
    final tag = await service.tagPhoto(mediaId: 'p1', speciesId: 'a');
    final s = (await species.getSightingById(tag.sightingId!))!;
    await species.updateSighting(s.copyWith(notes: 'my note'));

    await service.changeTagSpecies(
      mediaId: 'p1',
      fromSpeciesId: 'a',
      toSpeciesId: 'b',
    );

    expect((await species.getSightingById(s.id))!.speciesId, 'a');
    expect(await species.getSightingsForDive('d1'), hasLength(2));
  });

  test(
    'a photo that has the new species merges: one tag, notes joined',
    () async {
      final db = tags;
      final a = await service.tagPhoto(mediaId: 'p1', speciesId: 'a');
      final b = await service.tagPhoto(mediaId: 'p1', speciesId: 'b');
      await SyncRepository().clearPendingRecords();

      final result = await service.changeTagSpecies(
        mediaId: 'p1',
        fromSpeciesId: 'a',
        toSpeciesId: 'b',
      );

      final onPhoto = await db.getTagsForMedia('p1');
      expect(onPhoto, hasLength(1));
      expect(onPhoto.single.id, b.id);
      expect(result!.id, b.id);
      expect(await db.findTagById(a.id), isNull);
      final pending = await SyncRepository().getPendingRecords();
      expect(pending.any((r) => r.recordId == b.id), isTrue);
      // Both sightings merged along: the dive keeps one of species b.
      final sightings = await species.getSightingsForDive('d1');
      expect(sightings, hasLength(1));
      expect(sightings.single.speciesId, 'b');
      expect(onPhoto.single.sightingId, sightings.single.id);
    },
  );

  test('a photo on no dive just changes species', () async {
    final tag = await service.tagPhoto(mediaId: 'site-photo', speciesId: 'a');

    final changed = await service.changeTagSpecies(
      mediaId: 'site-photo',
      fromSpeciesId: 'a',
      toSpeciesId: 'b',
    );

    expect(changed!.id, tag.id);
    expect(changed.speciesId, 'b');
    expect(changed.sightingId, isNull);
  });

  test('no tag, or the same species, changes nothing', () async {
    expect(
      await service.changeTagSpecies(
        mediaId: 'p1',
        fromSpeciesId: 'a',
        toSpeciesId: 'b',
      ),
      isNull,
    );
    final tag = await service.tagPhoto(mediaId: 'p1', speciesId: 'a');
    final same = await service.changeTagSpecies(
      mediaId: 'p1',
      fromSpeciesId: 'a',
      toSpeciesId: 'a',
    );
    expect(same!.id, tag.id);
  });

  group('the species the app created for the old tag', () {
    test(
      'goes when the tag is changed away from it and nothing uses it',
      () async {
        await insertTestSpecies(id: 'made', name: 'Made by the app');
        await tags.addTag(
          mediaId: 'p1',
          speciesId: 'made',
          unconfirmed: true,
          createdSpecies: true,
        );

        await service.changeTagSpecies(
          mediaId: 'p1',
          fromSpeciesId: 'made',
          toSpeciesId: 'b',
        );

        expect(await species.getSpeciesById('made'), isNull);
      },
    );

    test('goes when the changed tag merges into the photo\'s tag', () async {
      await insertTestSpecies(id: 'made', name: 'Made by the app');
      await tags.addTag(
        mediaId: 'p1',
        speciesId: 'made',
        unconfirmed: true,
        createdSpecies: true,
      );
      await tags.addTag(mediaId: 'p1', speciesId: 'b');

      await service.changeTagSpecies(
        mediaId: 'p1',
        fromSpeciesId: 'made',
        toSpeciesId: 'b',
      );

      expect(await species.getSpeciesById('made'), isNull);
    });

    test(
      'stays while another tag still holds it, which takes the mark',
      () async {
        await insertTestSpecies(id: 'made', name: 'Made by the app');
        await tags.addTag(
          mediaId: 'p1',
          speciesId: 'made',
          unconfirmed: true,
          createdSpecies: true,
        );
        await tags.addTag(mediaId: 'p2', speciesId: 'made', unconfirmed: true);

        await service.changeTagSpecies(
          mediaId: 'p1',
          fromSpeciesId: 'made',
          toSpeciesId: 'b',
        );

        expect(await species.getSpeciesById('made'), isNotNull);
        expect((await tags.findTag('p2', 'made'))!.createdSpecies, isTrue);
      },
    );

    test('stays when a later change of the plan gives it to another tag, '
        'which keeps the save from failing its foreign key', () async {
      await insertTestSpecies(id: 'made', name: 'Made by the app');
      await tags.addTag(
        mediaId: 'site-photo',
        speciesId: 'made',
        unconfirmed: true,
        createdSpecies: true,
      );
      final hand = await tags.addTag(mediaId: 'site-photo', speciesId: 'a');

      // A chain: made to B first, then A to made.
      await service.changeTagSpeciesAll(
        mediaId: 'site-photo',
        renames: {'made': 'b', 'a': 'made'},
      );

      expect(await species.getSpeciesById('made'), isNotNull);
      expect((await tags.findTag('site-photo', 'made'))!.id, hand.id);
      expect(await tags.findTag('site-photo', 'b'), isNotNull);
    });

    test('still goes once the plan is written when nothing took it', () async {
      await insertTestSpecies(id: 'made', name: 'Made by the app');
      await tags.addTag(
        mediaId: 'site-photo',
        speciesId: 'made',
        unconfirmed: true,
        createdSpecies: true,
      );

      await service.changeTagSpeciesAll(
        mediaId: 'site-photo',
        renames: {'made': 'b'},
      );

      expect(await species.getSpeciesById('made'), isNull);
    });

    test('stays when its tag is removed and another tag changes to it in '
        'one deferral', () async {
      await insertTestSpecies(id: 'made', name: 'Made by the app');
      await tags.addTag(
        mediaId: 'site-photo',
        speciesId: 'made',
        unconfirmed: true,
        createdSpecies: true,
      );
      await tags.addTag(mediaId: 'site-photo', speciesId: 'a');

      await service.inTransaction(
        () => SpeciesTagRemoval.deferringSpeciesRemovals(() async {
          await service.untagPhoto(mediaId: 'site-photo', speciesId: 'made');
          await service.changeTagSpeciesAll(
            mediaId: 'site-photo',
            renames: {'a': 'made'},
          );
        }),
      );

      expect(await species.getSpeciesById('made'), isNotNull);
      expect(await tags.findTag('site-photo', 'made'), isNotNull);
    });
  });

  test('a swap leaves every confirmed tag on a dive photo with a sighting of '
      'its species', () async {
    // The photo's tag of A links the dive's sighting; its tag of B has none
    // (tagged before the dive logged it). After the swap the tag that now
    // names B would have no sighting.
    final sa = await species.addSighting(diveId: 'd1', speciesId: 'a');
    await tags.addTag(mediaId: 'p1', speciesId: 'a', sightingId: sa.id);
    await tags.addTag(mediaId: 'p1', speciesId: 'b');

    await service.changeTagSpeciesAll(
      mediaId: 'p1',
      renames: {'a': 'b', 'b': 'a'},
    );

    final sightings = await species.getSightingsForDive('d1');
    final sb = sightings.firstWhere((s) => s.speciesId == 'b');
    expect((await tags.findTag('p1', 'a'))!.sightingId, sa.id);
    expect((await tags.findTag('p1', 'b'))!.sightingId, sb.id);
  });
}
