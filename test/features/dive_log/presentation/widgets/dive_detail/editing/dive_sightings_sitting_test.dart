import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart' show AppDatabase;
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_sightings_sitting.dart';
import 'package:submersion/features/dive_log/presentation/widgets/edit_sections/apply_edited_sighting.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/marine_life/domain/entities/sighting_abundance.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/media/data/repositories/media_species_repository.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../../../helpers/test_database.dart';
import '../../../../../media/data/repositories/species_photo_fixtures.dart';

/// A dive's sightings, held in a sitting (issue #4527, plan 6).
void main() {
  late AppDatabase db;
  late SpeciesRepository repo;
  final dive = Dive(id: 'd1', dateTime: DateTime.utc(2026, 3, 9));

  setUp(() async {
    db = await setUpTestDatabase();
    repo = SpeciesRepository();
    await db.customStatement(
      'INSERT INTO dives (id, dive_date_time, created_at, updated_at) '
      "VALUES ('d1', 0, 0, 0)",
    );
    for (final (id, name) in [
      ('turtle', 'Green turtle'),
      ('ray', 'Eagle ray'),
      ('manta', 'Manta'),
    ]) {
      await db.customStatement(
        'INSERT INTO species (id, common_name, category) '
        "VALUES ('$id', '$name', 'other')",
      );
    }
    await repo.addSighting(diveId: 'd1', speciesId: 'turtle', count: 2);
    await repo.addSighting(diveId: 'd1', speciesId: 'ray');
  });
  tearDown(tearDownTestDatabase);

  Future<EditSession<Dive>> started() async {
    final session = EditSession<Dive>(dive);
    addTearDown(() {
      if (!session.isDisposed) session.dispose();
    });
    await diveSightingsList.load(session);
    return session;
  }

  Future<List<Sighting>> stored() => repo.getSightingsForDive('d1');

  test('untouched: nothing written', () async {
    final session = await started();
    expect(diveSightingsList.current(session), hasLength(2));
    expect(session.isDirty, isFalse);
    await session.runHeldWrites();
    expect(await stored(), hasLength(2));
  });

  test(
    'a sighting added, one changed and one removed: each written once',
    () async {
      final session = await started();
      final turtle = diveSightingsList
          .current(session)!
          .firstWhere((s) => s.speciesId == 'turtle');
      diveSightingsList.set(session, [
        turtle.copyWith(notes: 'Resting'),
        const Sighting(
          id: 'fresh',
          diveId: 'd1',
          speciesId: 'manta',
          speciesName: 'Manta',
          speciesCategory: SpeciesCategory.ray,
        ),
      ]);
      expect(session.changedCardIds, {'sightings'});

      await session.runHeldWrites();
      final after = await stored();
      expect({for (final s in after) s.speciesId}, {'turtle', 'manta'});
      expect(after.firstWhere((s) => s.speciesId == 'turtle').notes, 'Resting');
      // The added sighting is written under an id of the database's own.
      expect(
        after.firstWhere((s) => s.speciesId == 'manta').id,
        isNot('fresh'),
      );
    },
  );

  test('a sighting added on another device during the sitting survives a Save '
      'that removed another', () async {
    final session = await started();
    await repo.addSighting(diveId: 'd1', speciesId: 'manta');
    final turtle = diveSightingsList
        .current(session)!
        .firstWhere((s) => s.speciesId == 'turtle');
    diveSightingsList.set(session, [turtle]);

    await session.runHeldWrites();
    expect({for (final s in await stored()) s.speciesId}, {'turtle', 'manta'});
  });

  test('a species changed in the sitting is written as a change of the same '
      'sighting (issue #5884)', () async {
    final session = await started();
    final turtle = diveSightingsList
        .current(session)!
        .firstWhere((s) => s.speciesId == 'turtle');
    diveSightingsList.set(session, [
      for (final s in diveSightingsList.current(session)!)
        s.id == turtle.id
            ? s.copyWith(speciesId: 'manta', speciesName: 'Manta', notes: 'x')
            : s,
    ]);

    await session.runHeldWrites();

    final after = await stored();
    final changed = after.firstWhere((s) => s.id == turtle.id);
    expect(changed.speciesId, 'manta');
    expect(changed.amount, turtle.amount);
    expect(changed.notes, 'x');
    expect(after, hasLength(2));
  });

  test('a species the dive already has merges the two sightings at Save '
      '(issue #5884)', () async {
    final session = await started();
    final current = diveSightingsList.current(session)!;
    final turtle = current.firstWhere((s) => s.speciesId == 'turtle');
    final ray = current.firstWhere((s) => s.speciesId == 'ray');
    diveSightingsList.set(session, [
      turtle.copyWith(speciesId: 'ray', speciesName: 'Eagle ray'),
      ray,
    ]);

    await session.runHeldWrites();

    final after = await stored();
    expect(after, hasLength(1));
    expect(after.single.id, ray.id);
    // Both were Seen: the merged sighting is Seen.
    expect(after.single.amount, ray.amount);
  });

  test('species changes of several sightings are planned together: a chain '
      'does not merge (issue #5884)', () async {
    final session = await started();
    final current = diveSightingsList.current(session)!;
    final turtle = current.firstWhere((s) => s.speciesId == 'turtle');
    final ray = current.firstWhere((s) => s.speciesId == 'ray');
    diveSightingsList.set(session, [
      turtle.copyWith(speciesId: 'ray', speciesName: 'Eagle ray'),
      ray.copyWith(speciesId: 'manta', speciesName: 'Manta'),
    ]);

    await session.runHeldWrites();

    final after = {for (final s in await stored()) s.id: s.speciesId};
    expect(after, {turtle.id: 'ray', ray.id: 'manta'});
  });

  test('a swap of two sightings swaps them and merges nothing '
      '(issue #5884)', () async {
    final session = await started();
    final current = diveSightingsList.current(session)!;
    final turtle = current.firstWhere((s) => s.speciesId == 'turtle');
    final ray = current.firstWhere((s) => s.speciesId == 'ray');
    diveSightingsList.set(session, [
      turtle.copyWith(speciesId: 'ray', speciesName: 'Eagle ray'),
      ray.copyWith(speciesId: 'turtle', speciesName: 'Green turtle'),
    ]);

    await session.runHeldWrites();

    final after = {for (final s in await stored()) s.id: s.speciesId};
    expect(after, {turtle.id: 'ray', ray.id: 'turtle'});
  });

  // User testing (#5884): the editor merges two stored rows in the list at
  // once; Save then merges them in the store as the deferred merge did.
  group('a merge the sitting already made', () {
    late MediaSpeciesRepository tags;
    late Sighting turtle;
    late Sighting ray;

    setUp(() async {
      tags = MediaSpeciesRepository();
      await insertTestMedia(id: 'p1', diveId: 'd1');
      await insertTestMedia(id: 'p2', diveId: 'd1');
      final rows = await stored();
      turtle = rows.firstWhere((s) => s.speciesId == 'turtle');
      ray = rows.firstWhere((s) => s.speciesId == 'ray');
      await repo.updateSighting(
        turtle.copyWith(
          abundance: SightingAbundance.exact,
          count: 2,
          notes: 'reef',
          seenAtSeconds: 300,
        ),
      );
      await repo.updateSighting(
        ray.copyWith(
          abundance: SightingAbundance.exact,
          count: 3,
          notes: 'wall',
          seenAtSeconds: 600,
        ),
      );
      await tags.addTag(
        mediaId: 'p1',
        speciesId: 'turtle',
        sightingId: turtle.id,
        createdSighting: true,
      );
      await tags.addTag(mediaId: 'p2', speciesId: 'ray', sightingId: ray.id);
      // The same photo tagged with both: one tag is left of the species.
      await tags.addTag(
        mediaId: 'p2',
        speciesId: 'turtle',
        sightingId: turtle.id,
      );
    });

    /// The turtle row changed to Eagle ray in the editor: the ray row
    /// survives in the list with the turtle folded in.
    Future<EditSession<Dive>> mergedTurtleIntoRay() async {
      final session = await started();
      final current = diveSightingsList.current(session)!;
      final edited = current
          .firstWhere((s) => s.id == turtle.id)
          .copyWith(speciesId: 'ray', speciesName: 'Eagle ray');
      diveSightingsList.set(
        session,
        applyEditedSighting(
          current,
          edited,
          editedStored: true,
          storedTwinId: ray.id,
        ),
      );
      expect(diveSightingsList.current(session)!.map((s) => s.id), [ray.id]);
      return session;
    }

    Future<Set<String>> deleted() async {
      final rows = await db
          .customSelect('SELECT entity_type, record_id FROM deletion_log')
          .get();
      return {
        for (final r in rows)
          '${r.read<String>('entity_type')}:${r.read<String>('record_id')}',
      };
    }

    test(
      "moves the absorbed row's photo tags to the survivor, tombstones "
      'the absorbed row and stores the merged amount, notes and time',
      () async {
        final session = await mergedTurtleIntoRay();

        await session.runHeldWrites();

        final after = await stored();
        expect(after.map((s) => s.id), [ray.id]);
        expect(after.single.speciesId, 'ray');
        expect(after.single.count, 5);
        expect(after.single.notes, 'wall\nreef');
        expect(after.single.seenAtSeconds, 300);
        expect(await repo.getSightingById(turtle.id), isNull);
        expect(await deleted(), contains('sightings:${turtle.id}'));
        final pending = {
          for (final r in await SyncRepository().getPendingRecords())
            '${r.entityType}:${r.recordId}',
        };
        expect(pending, contains('sightings:${ray.id}'));

        final moved = await tags.tagsForSighting(ray.id);
        expect({for (final t in moved) t.mediaId}, {'p1', 'p2'});
        expect(moved, hasLength(2));
        expect(moved.every((t) => t.speciesId == 'ray'), isTrue);
        expect(moved.any((t) => t.createdSighting), isFalse);
        expect(await tags.tagsForSighting(turtle.id), isEmpty);
      },
    );

    test('the survivor moved to another dive keeps the absorbed row and its '
        'photo tags', () async {
      final session = await mergedTurtleIntoRay();
      await db.customStatement(
        'INSERT INTO dives (id, dive_date_time, created_at, updated_at) '
        "VALUES ('d2', 0, 0, 0)",
      );
      await db.customStatement(
        "UPDATE sightings SET dive_id = 'd2' WHERE id = ?",
        [ray.id],
      );

      await session.runHeldWrites();

      final kept = await repo.getSightingById(turtle.id);
      expect(kept, isNotNull);
      expect(kept!.diveId, 'd1');
      expect(kept.speciesId, 'turtle');
      expect(await deleted(), isNot(contains('sightings:${turtle.id}')));
      expect(await tags.tagsForSighting(turtle.id), isNotEmpty);
      expect(await repo.getSightingById(ray.id), isNotNull);
    });

    test('an absorbed row a sync moved to another dive leaves the survivor as '
        'stored and the moved row untouched', () async {
      final session = await mergedTurtleIntoRay();
      await db.customStatement(
        'INSERT INTO dives (id, dive_date_time, created_at, updated_at) '
        "VALUES ('d2', 0, 0, 0)",
      );
      await db.customStatement(
        "UPDATE sightings SET dive_id = 'd2' WHERE id = ?",
        [turtle.id],
      );

      await session.runHeldWrites();

      final survivor = await repo.getSightingById(ray.id);
      expect(survivor!.diveId, 'd1');
      expect(survivor.count, 3);
      expect(survivor.notes, 'wall');
      expect(survivor.seenAtSeconds, 600);
      final moved = await repo.getSightingById(turtle.id);
      expect(moved!.diveId, 'd2');
      expect(moved.speciesId, 'turtle');
      expect(moved.count, 2);
      expect(await deleted(), isNot(contains('sightings:${turtle.id}')));
    });

    test('with one absorbed row moved away, another absorbed row still on '
        'the dive is merged into the survivor from the store', () async {
      final manta = await repo.addSighting(
        diveId: 'd1',
        speciesId: 'manta',
        abundance: SightingAbundance.exact,
        count: 4,
        notes: 'drift',
      );
      final session = await started();
      // Turtle, then the manta, changed to Eagle ray: both fold into ray.
      var current = diveSightingsList.current(session)!;
      for (final id in [turtle.id, manta.id]) {
        final edited = current
            .firstWhere((s) => s.id == id)
            .copyWith(speciesId: 'ray', speciesName: 'Eagle ray');
        current = applyEditedSighting(
          current,
          edited,
          editedStored: true,
          storedTwinId: ray.id,
        );
      }
      diveSightingsList.set(session, current);
      expect(diveSightingsList.current(session)!.map((s) => s.id), [ray.id]);
      await db.customStatement(
        'INSERT INTO dives (id, dive_date_time, created_at, updated_at) '
        "VALUES ('d2', 0, 0, 0)",
      );
      await db.customStatement(
        "UPDATE sightings SET dive_id = 'd2' WHERE id = ?",
        [turtle.id],
      );

      await session.runHeldWrites();

      // The manta change holds: merged into ray from the stored values.
      final after = await stored();
      expect(after.map((s) => s.id), [ray.id]);
      expect(after.single.count, 7);
      expect(after.single.notes, 'wall\ndrift');
      expect(await repo.getSightingById(manta.id), isNull);
      // The moved turtle row is untouched on its new dive.
      final moved = await repo.getSightingById(turtle.id);
      expect(moved!.diveId, 'd2');
      expect(moved.speciesId, 'turtle');
    });

    test('a stale survivor takes its absorbed rows into the species it has '
        'in the store now, not the one the sitting read', () async {
      final manta = await repo.addSighting(
        diveId: 'd1',
        speciesId: 'manta',
        count: 4,
      );
      final session = await started();
      var current = diveSightingsList.current(session)!;
      for (final id in [turtle.id, manta.id]) {
        final edited = current
            .firstWhere((s) => s.id == id)
            .copyWith(speciesId: 'ray', speciesName: 'Eagle ray');
        current = applyEditedSighting(
          current,
          edited,
          editedStored: true,
          storedTwinId: ray.id,
        );
      }
      diveSightingsList.set(session, current);
      // Another device moves the turtle row away and renames the ray row.
      await db.customStatement(
        'INSERT INTO dives (id, dive_date_time, created_at, updated_at) '
        "VALUES ('d2', 0, 0, 0)",
      );
      await db.customStatement(
        "UPDATE sightings SET dive_id = 'd2' WHERE id = ?",
        [turtle.id],
      );
      await db.customStatement(
        "UPDATE sightings SET species_id = 'turtle' WHERE id = ?",
        [ray.id],
      );

      await session.runHeldWrites();

      final after = await stored();
      expect(after.map((s) => s.id), [ray.id]);
      expect(after.single.speciesId, 'turtle');
      expect(await repo.getSightingById(manta.id), isNull);
    });

    test('a stored row folded into a row the sitting added keeps its id and '
        'photo tags, taking the new row\'s place', () async {
      final session = await started();
      const added = Sighting(
        id: 'added-in-sitting',
        diveId: 'd1',
        speciesId: 'manta',
        speciesName: 'Manta',
        speciesCategory: SpeciesCategory.other,
        notes: 'new',
      );
      var current = [...diveSightingsList.current(session)!, added];
      // The editor taking the stored turtle row for an unsaved one.
      current = applyEditedSighting(
        current,
        current
            .firstWhere((s) => s.id == turtle.id)
            .copyWith(speciesId: 'manta', speciesName: 'Manta'),
        editedStored: false,
      );
      expect(current.map((s) => s.id), isNot(contains(turtle.id)));
      diveSightingsList.set(session, current);

      await session.runHeldWrites();

      final after = await stored();
      expect(after.map((s) => s.id), unorderedEquals([turtle.id, ray.id]));
      expect((await repo.getSightingById(turtle.id))!.speciesId, 'manta');
      final linked = await tags.tagsForSighting(turtle.id);
      expect(linked, hasLength(2));
      expect(linked.every((t) => t.speciesId == 'manta'), isTrue);
      expect(await deleted(), isNot(contains('sightings:${turtle.id}')));
    });

    test('the survivor removed afterwards removes both', () async {
      final session = await mergedTurtleIntoRay();
      diveSightingsList.set(session, const []);

      await session.runHeldWrites();

      expect(await stored(), isEmpty);
    });

    test("the survivor's species changed afterwards takes the absorbed "
        "row's photo tags along", () async {
      final session = await mergedTurtleIntoRay();
      diveSightingsList.set(session, [
        for (final s in diveSightingsList.current(session)!)
          s.copyWith(speciesId: 'manta', speciesName: 'Manta'),
      ]);

      await session.runHeldWrites();

      final after = await stored();
      expect(after.map((s) => s.id), [ray.id]);
      expect(after.single.speciesId, 'manta');
      expect(after.single.count, 5);
      final moved = await tags.tagsForSighting(ray.id);
      expect(moved, hasLength(2));
      expect(moved.every((t) => t.speciesId == 'manta'), isTrue);
    });

    /// [current] with the row [id] edited to [speciesId], as the editor's
    /// Save applies it to a stored row the dive does not yet have [speciesId]
    /// for in the store.
    List<Sighting> edited(
      List<Sighting> current,
      String id,
      String speciesId,
    ) => applyEditedSighting(
      current,
      current.firstWhere((s) => s.id == id).copyWith(speciesId: speciesId),
      editedStored: true,
    );

    test('two stored rows already of one species merge in the store too, '
        'without counting the absorbed row twice', () async {
      final second = await repo.addSighting(
        diveId: 'd1',
        speciesId: 'turtle',
        abundance: SightingAbundance.exact,
        count: 4,
      );
      final session = await started();
      // The second turtle changed to Manta, then back: the editor folds the
      // first turtle row into it.
      var current = edited(
        diveSightingsList.current(session)!,
        second.id,
        'manta',
      );
      current = edited(current, second.id, 'turtle');
      expect(current.firstWhere((s) => s.id == second.id).mergedSightingIds, {
        turtle.id,
      });
      diveSightingsList.set(session, current);

      await session.runHeldWrites();

      final turtles = [
        for (final s in await stored())
          if (s.speciesId == 'turtle') s,
      ];
      expect(turtles.map((s) => s.id), [second.id]);
      expect(turtles.single.count, 6);
      expect(await repo.getSightingById(turtle.id), isNull);
      final moved = await tags.tagsForSighting(second.id);
      expect({for (final t in moved) t.mediaId}, {'p1', 'p2'});
      expect(moved.any((t) => t.createdSighting), isFalse);
      expect(await tags.tagsForSighting(turtle.id), isEmpty);
    });

    test('a species the app created that the merge frees stays for a later '
        'step of the same Save', () async {
      await insertTestSpecies(id: 'made', name: 'Made by the app');
      await insertTestMedia(id: 'p3', diveId: 'd1');
      final made = await repo.addSighting(diveId: 'd1', speciesId: 'made');
      await tags.addTag(
        mediaId: 'p3',
        speciesId: 'made',
        sightingId: made.id,
        unconfirmed: true,
        createdSighting: true,
        createdSpecies: true,
      );
      final session = await started();
      // The app's row changed to Manta, the turtle changed to Manta too
      // (it absorbs the app's row), then the ray changed to the species
      // the app made.
      var current = edited(
        diveSightingsList.current(session)!,
        made.id,
        'manta',
      );
      current = edited(current, turtle.id, 'manta');
      current = edited(current, ray.id, 'made');
      expect(current.map((s) => s.id), unorderedEquals([turtle.id, ray.id]));
      diveSightingsList.set(session, current);

      await session.runHeldWrites();

      final after = {for (final s in await stored()) s.id: s.speciesId};
      expect(after, {turtle.id: 'manta', ray.id: 'made'});
      expect(await repo.getSpeciesById('made'), isNotNull);
    });

    test("the survivor's species changed afterwards merges against the "
        "species it ends with, leaving a photo's unlinked tag of its old "
        'species alone', () async {
      await insertTestMedia(id: 'p3', diveId: 'd1');
      await tags.addTag(
        mediaId: 'p3',
        speciesId: 'turtle',
        sightingId: turtle.id,
      );
      // The app's guess of an Eagle ray, linked to no sighting.
      await tags.addTag(mediaId: 'p3', speciesId: 'ray', unconfirmed: true);
      final session = await mergedTurtleIntoRay();
      // The ray row, holding the turtle, then changed to the turtle.
      diveSightingsList.set(session, [
        for (final s in diveSightingsList.current(session)!)
          s.copyWith(speciesId: 'turtle', speciesName: 'Green turtle'),
      ]);

      await session.runHeldWrites();

      final after = await stored();
      expect(after.map((s) => s.id), [ray.id]);
      expect(after.single.speciesId, 'turtle');
      expect(after.single.count, 5);
      final p3 = {
        for (final t in await tags.getTagsForMedia('p3'))
          t.speciesId: t.sightingId,
      };
      expect(p3, {'turtle': ray.id, 'ray': null});
    });

    test('a stale survivor merges an absorbed row already of its species from '
        'the store', () async {
      final ray2 = await repo.addSighting(
        diveId: 'd1',
        speciesId: 'ray',
        abundance: SightingAbundance.exact,
        count: 4,
        notes: 'drift',
      );
      final session = await started();
      // The turtle changed to Eagle ray folds into ray; the second ray row,
      // changed to Manta and back, folds into it too.
      var current = diveSightingsList.current(session)!;
      current = applyEditedSighting(
        current,
        current
            .firstWhere((s) => s.id == turtle.id)
            .copyWith(speciesId: 'ray', speciesName: 'Eagle ray'),
        editedStored: true,
        storedTwinId: ray.id,
      );
      for (final (speciesId, twin) in [('manta', null), ('ray', ray.id)]) {
        current = applyEditedSighting(
          current,
          current
              .firstWhere((s) => s.id == ray2.id)
              .copyWith(speciesId: speciesId),
          editedStored: true,
          storedTwinId: twin,
        );
      }
      expect(current.map((s) => s.id), [ray.id]);
      diveSightingsList.set(session, current);
      await db.customStatement(
        'INSERT INTO dives (id, dive_date_time, created_at, updated_at) '
        "VALUES ('d2', 0, 0, 0)",
      );
      await db.customStatement(
        "UPDATE sightings SET dive_id = 'd2' WHERE id = ?",
        [turtle.id],
      );

      await session.runHeldWrites();

      final after = await stored();
      expect(after.map((s) => s.id), [ray.id]);
      expect(after.single.count, 7);
      expect(after.single.notes, 'wall\ndrift');
      expect(await repo.getSightingById(ray2.id), isNull);
      expect((await repo.getSightingById(turtle.id))!.diveId, 'd2');
    });

    test('a sitting discarded writes nothing', () async {
      final session = await mergedTurtleIntoRay();
      session.dispose();

      expect(await stored(), hasLength(2));
      expect(await tags.tagsForSighting(turtle.id), hasLength(2));
    });
  });

  test('the same sightings in another order are no change', () async {
    final session = await started();
    diveSightingsList.set(
      session,
      diveSightingsList.current(session)!.reversed.toList(),
    );
    expect(session.isDirty, isFalse);
  });

  // Code review (#4527): a sighting sync moved to another dive while the
  // sitting was open is that dive's now, whatever the sitting did to it.
  group('a sighting sync moved to another dive before Save', () {
    Future<(EditSession<Dive>, Sighting)> movedAway() async {
      await db.customStatement(
        'INSERT INTO dives (id, dive_date_time, created_at, updated_at) '
        "VALUES ('d2', 0, 0, 0)",
      );
      final session = await started();
      final turtle = diveSightingsList
          .current(session)!
          .firstWhere((s) => s.speciesId == 'turtle');
      return (session, turtle);
    }

    Future<void> moveToD2(String id) => db.customStatement(
      "UPDATE sightings SET dive_id = 'd2' WHERE id = ?",
      [id],
    );

    test('is not deleted by a Save that removed it', () async {
      final (session, turtle) = await movedAway();
      diveSightingsList.set(session, [
        for (final s in diveSightingsList.current(session)!)
          if (s.id != turtle.id) s,
      ]);
      await moveToD2(turtle.id);

      await session.runHeldWrites();
      expect((await repo.getSightingsForDive('d2')).map((s) => s.id), [
        turtle.id,
      ]);
    });

    test('is not overwritten by a Save that changed it', () async {
      final (session, turtle) = await movedAway();
      diveSightingsList.set(session, [
        for (final s in diveSightingsList.current(session)!)
          s.id == turtle.id ? s.copyWith(notes: 'Resting') : s,
      ]);
      await moveToD2(turtle.id);

      await session.runHeldWrites();
      final moved = (await repo.getSightingsForDive('d2')).single;
      expect(moved.notes, isNot('Resting'));
    });
  });
}
