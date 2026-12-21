import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/marine_life/domain/entities/sighting_abundance.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/media/data/repositories/media_species_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/data/services/sighting_species_changer.dart';

import 'package:submersion/features/species_id/data/repositories/media_identification_repository.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';

import '../../../../helpers/test_database.dart';
import '../../../species_id/data/identification_fixtures.dart';
import '../repositories/species_photo_fixtures.dart';

void main() {
  late SpeciesRepository species;
  late MediaSpeciesRepository tags;
  late SightingSpeciesChanger changer;

  Future<Set<String>> deleted() async {
    final rows = await DatabaseService.instance.database
        .customSelect('SELECT entity_type, record_id FROM deletion_log')
        .get();
    return {
      for (final r in rows)
        '${r.read<String>('entity_type')}:${r.read<String>('record_id')}',
    };
  }

  Future<Set<String>> pending() async => {
    for (final r in await SyncRepository().getPendingRecords())
      '${r.entityType}:${r.recordId}',
  };

  setUp(() async {
    await setUpTestDatabase();
    species = SpeciesRepository();
    tags = MediaSpeciesRepository();
    changer = SightingSpeciesChanger();
    await insertTestDive(id: 'd1', at: DateTime(2024, 1, 10));
    await insertTestSpecies(id: 'a', name: 'Angelfish');
    await insertTestSpecies(id: 'b', name: 'Barracuda');
    await insertTestMedia(id: 'p1', diveId: 'd1');
    await insertTestMedia(id: 'p2', diveId: 'd1');
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  test('a pair of one species the change did not touch stays apart, with '
      'its photo tags', () async {
    await insertTestSpecies(id: 'c', name: 'Cuttlefish');
    final b1 = await species.addSighting(
      diveId: 'd1',
      speciesId: 'b',
      notes: 'on the reef',
    );
    final b2 = await species.addSighting(
      diveId: 'd1',
      speciesId: 'b',
      notes: 'on the wreck',
    );
    final a = await species.addSighting(diveId: 'd1', speciesId: 'a');
    await tags.addTag(mediaId: 'p1', speciesId: 'a', sightingId: a.id);
    await tags.addTag(mediaId: 'p1', speciesId: 'b', sightingId: b1.id);
    // A second tag of B on the photo, as a sync can leave one.
    await DatabaseService.instance.database.customStatement(
      'INSERT INTO media_species (id, media_id, species_id, sighting_id, '
      "created_at) VALUES ('second-b', 'p1', 'b', '${b2.id}', 0)",
    );

    await changer.change(a.id, 'c');

    final rows = await species.getSightingsForDive('d1');
    expect(
      {
        for (final s in rows)
          if (s.speciesId == 'b') s.id: s.notes,
      },
      {b1.id: 'on the reef', b2.id: 'on the wreck'},
    );
    expect((await species.getSightingById(a.id))!.speciesId, 'c');
    final bTags = [
      for (final t in await tags.getTagsForMedia('p1'))
        if (t.speciesId == 'b') t.id,
    ];
    expect(bTags, hasLength(2));
  });

  group('without a sighting of the new species', () {
    test('only the species changes; amount, time and notes stay', () async {
      final s = await species.addSighting(
        diveId: 'd1',
        speciesId: 'a',
        abundance: SightingAbundance.exact,
        count: 4,
        notes: 'near the wall',
        seenAtSeconds: 600,
      );

      final kept = await changer.change(s.id, 'b');

      expect(kept, s.id);
      final stored = (await species.getSightingById(s.id))!;
      expect(stored.speciesId, 'b');
      expect(stored.count, 4);
      expect(stored.abundance, SightingAbundance.exact);
      expect(stored.notes, 'near the wall');
      expect(stored.seenAtSeconds, 600);
    });

    test('linked photo tags change species on the same rows', () async {
      final s = await species.addSighting(diveId: 'd1', speciesId: 'a');
      final t1 = await tags.addTag(
        mediaId: 'p1',
        speciesId: 'a',
        sightingId: s.id,
        createdSighting: true,
      );
      final t2 = await tags.addTag(
        mediaId: 'p2',
        speciesId: 'a',
        sightingId: s.id,
      );

      await changer.change(s.id, 'b');

      final after = await tags.tagsForSighting(s.id);
      expect({for (final t in after) t.id}, {t1.id, t2.id});
      expect({for (final t in after) t.speciesId}, {'b'});
      expect(after.where((t) => t.createdSighting), hasLength(1));
    });

    test('the sighting, its tags and the dive are marked for sync', () async {
      final s = await species.addSighting(diveId: 'd1', speciesId: 'a');
      final t = await tags.addTag(
        mediaId: 'p1',
        speciesId: 'a',
        sightingId: s.id,
      );
      await SyncRepository().clearPendingRecords();

      await changer.change(s.id, 'b');

      expect(
        await pending(),
        containsAll({'sightings:${s.id}', 'mediaSpecies:${t.id}', 'dives:d1'}),
      );
      expect(await deleted(), isEmpty);
    });

    test('a sighting already of that species changes nothing', () async {
      final s = await species.addSighting(diveId: 'd1', speciesId: 'a');
      await SyncRepository().clearPendingRecords();

      expect(await changer.change(s.id, 'a'), s.id);
      expect(await pending(), isEmpty);
    });

    test('an unknown sighting is left alone', () async {
      expect(await changer.change('nope', 'b'), isNull);
    });
  });

  group('with a sighting of the new species on the dive', () {
    late Sighting keep;
    late Sighting moved;

    setUp(() async {
      keep = await species.addSighting(
        diveId: 'd1',
        speciesId: 'b',
        abundance: SightingAbundance.exact,
        count: 2,
        notes: 'first',
        seenAtSeconds: 900,
      );
      moved = await species.addSighting(
        diveId: 'd1',
        speciesId: 'a',
        abundance: SightingAbundance.exact,
        count: 3,
        notes: 'second',
        seenAtSeconds: 300,
      );
    });

    test(
      'the two become one: counts added, notes joined, earlier time',
      () async {
        final result = await changer.change(moved.id, 'b');

        expect(result, keep.id);
        expect(await species.getSightingById(moved.id), isNull);
        final merged = (await species.getSightingById(keep.id))!;
        expect(merged.count, 5);
        expect(merged.notes, 'first\nsecond');
        expect(merged.seenAtSeconds, 300);
        expect(await species.getSightingsForDive('d1'), hasLength(1));
      },
    );

    test('photo tags of both point at the remaining sighting', () async {
      final tKeep = await tags.addTag(
        mediaId: 'p1',
        speciesId: 'b',
        sightingId: keep.id,
      );
      final tMoved = await tags.addTag(
        mediaId: 'p2',
        speciesId: 'a',
        sightingId: moved.id,
        createdSighting: true,
      );

      await changer.change(moved.id, 'b');

      final after = await tags.tagsForSighting(keep.id);
      expect({for (final t in after) t.id}, {tKeep.id, tMoved.id});
      expect({for (final t in after) t.speciesId}, {'b'});
      // The surviving sighting was not created for the moved tag.
      expect(after.any((t) => t.createdSighting), isFalse);
    });

    test('a photo that has both species ends with one tag; the other is a '
        'tombstone', () async {
      final tKeep = await tags.addTag(
        mediaId: 'p1',
        speciesId: 'b',
        sightingId: keep.id,
      );
      final tMoved = await tags.addTag(
        mediaId: 'p1',
        speciesId: 'a',
        sightingId: moved.id,
      );
      await SyncRepository().clearPendingRecords();

      await changer.change(moved.id, 'b');

      final onPhoto = await tags.getTagsForMedia('p1');
      expect(onPhoto.single.id, tKeep.id);
      expect(onPhoto.single.sightingId, keep.id);
      expect(
        await deleted(),
        containsAll({'mediaSpecies:${tMoved.id}', 'sightings:${moved.id}'}),
      );
      expect(
        await pending(),
        containsAll({'sightings:${keep.id}', 'mediaSpecies:${tKeep.id}'}),
      );
    });

    test('the preview names the merge and the photos affected', () async {
      await tags.addTag(mediaId: 'p1', speciesId: 'a', sightingId: moved.id);
      await tags.addTag(mediaId: 'p2', speciesId: 'a', sightingId: moved.id);

      final preview = (await changer.preview(moved.id, 'b'))!;

      expect(preview.isMerge, isTrue);
      expect(preview.mergesInto!.id, keep.id);
      expect(preview.photoTags, 2);
      expect(await changer.preview(moved.id, 'a'), isNull);
    });
  });

  group('accepted identifications follow the species', () {
    final identifications = MediaIdentificationRepository();

    Future<void> accept(String id, String mediaId, String speciesId) async {
      await identifications.storeRun(
        run(mediaId: mediaId),
        insert: [
          identification(
            id,
            mediaId: mediaId,
            decision: IdentificationDecision.accepted,
            decidedSpeciesId: speciesId,
          ),
        ],
        deleteIds: const [],
      );
    }

    test('a species change renames the accepted animal', () async {
      final s = await species.addSighting(diveId: 'd1', speciesId: 'a');
      await tags.addTag(mediaId: 'p1', speciesId: 'a', sightingId: s.id);
      await accept('i1', 'p1', 'a');

      await changer.change(s.id, 'b');

      final row = (await identifications.forMedia('p1')).single;
      expect(row.decidedSpeciesId, 'b');
    });

    test('a merge renames the accepted animal of the absorbed row', () async {
      final keep = await species.addSighting(diveId: 'd1', speciesId: 'b');
      final moved = await species.addSighting(diveId: 'd1', speciesId: 'a');
      await tags.addTag(mediaId: 'p2', speciesId: 'a', sightingId: moved.id);
      await accept('i2', 'p2', 'a');

      await changer.mergeInto({moved.id: keep});

      final row = (await identifications.forMedia('p2')).single;
      expect(row.decidedSpeciesId, 'b');
    });
  });

  group('mergeSightings', () {
    Sighting make({
      SightingAbundance abundance = SightingAbundance.exact,
      int count = 1,
      String notes = '',
      int? seenAt,
    }) => Sighting(
      id: 'x',
      diveId: 'd1',
      speciesId: 'b',
      speciesName: 'Barracuda',
      abundance: abundance,
      count: count,
      notes: notes,
      seenAtSeconds: seenAt,
    );

    test('Seen gives way to a count, groups keep the larger one', () {
      expect(
        mergeSightings(
          make(abundance: SightingAbundance.seen),
          make(count: 7),
        ).amount,
        (abundance: SightingAbundance.exact, count: 7),
      );
      expect(
        mergeSightings(
          make(abundance: SightingAbundance.few),
          make(abundance: SightingAbundance.many),
        ).amount,
        (abundance: SightingAbundance.many, count: 1),
      );
      expect(
        mergeSightings(
          make(abundance: SightingAbundance.few),
          make(count: 40),
        ).amount,
        (abundance: SightingAbundance.many, count: 1),
      );
    });

    test('blank notes are not joined; a single time is kept', () {
      final merged = mergeSightings(
        make(notes: '  ', seenAt: 50),
        make(notes: 'only this'),
      );
      expect(merged.notes, 'only this');
      expect(merged.seenAtSeconds, 50);
      expect(mergeSightings(make(), make()).seenAtSeconds, isNull);
    });
  });

  test('a failure half way leaves nothing changed', () async {
    final s = await species.addSighting(diveId: 'd1', speciesId: 'a');
    await tags.addTag(mediaId: 'p1', speciesId: 'a', sightingId: s.id);
    await tags.addTag(mediaId: 'p2', speciesId: 'a', sightingId: s.id);
    final failing = SightingSpeciesChanger(tags: _FailingSecondTag());

    await expectLater(failing.change(s.id, 'b'), throwsStateError);

    expect((await species.getSightingById(s.id))!.speciesId, 'a');
    expect(
      {for (final t in await tags.tagsForSighting(s.id)) t.speciesId},
      {'a'},
    );
  });
}

/// Fails on the second tag it is asked to change.
class _FailingSecondTag extends MediaSpeciesRepository {
  int _calls = 0;

  @override
  Future<MediaSpeciesTag?> changeTagSpecies({
    required String tagId,
    required String speciesId,
    bool relink = false,
    String? sightingId,
    bool? createdSighting,
    bool mergeExisting = true,
  }) async {
    if (++_calls == 2) throw StateError('second tag fails');
    return super.changeTagSpecies(
      tagId: tagId,
      speciesId: speciesId,
      relink: relink,
      sightingId: sightingId,
      createdSighting: createdSighting,
      mergeExisting: mergeExisting,
    );
  }
}
