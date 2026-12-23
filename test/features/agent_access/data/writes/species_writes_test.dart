import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' hide Dive;
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';

import '../../../../helpers/test_database.dart';
import '../records/record_harness.dart';
import 'child_write_harness.dart';

/// Species, as the species pages keep them: every species can be edited,
/// built-in ones too, but only a custom species nothing refers to can be
/// deleted, and it leaves the sites that expected it.
void main() {
  late AppDatabase db;
  late ChildWriteHarness h;
  const t = kSeedTime;

  Future<void> species(String id, String name, {bool builtIn = false}) => db
      .into(db.species)
      .insert(
        SpeciesCompanion.insert(
          id: id,
          commonName: name,
          category: 'fish',
          isBuiltIn: Value(builtIn),
        ),
      );

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    h = ChildWriteHarness(db);
    await h.seed();
  });
  tearDown(() => tearDownTestDatabase());

  test('a built-in species can be edited', () async {
    await species('grouper', 'Grouper', builtIn: true);

    await h.run([
      updateOp('species', 'grouper', {'description': 'Large and curious'}),
    ]);

    final doc = (await h.one('species', 'grouper'))!;
    expect(doc['description'], 'Large and curious');
    expect(doc['is_built_in'], isTrue);
  });

  test('a custom species is created and its fields can be cleared', () async {
    final id = (await h.run([
      createOp('species', {
        'common_name': 'Leafy seadragon',
        'scientific_name': 'Phycodurus eques',
        'category': 'fish',
        'taxonomy_class': 'Actinopterygii',
        'description': 'Looks like kelp',
      }),
    ])).created.single.id;

    await h.run([
      updateOp('species', id, {'scientific_name': null, 'category': 'other'}),
    ]);

    final doc = (await h.one('species', id))!;
    expect(doc['common_name'], 'Leafy seadragon');
    expect(doc['scientific_name'], isNull);
    expect(doc['category'], 'other');
    expect(doc['taxonomy_class'], 'Actinopterygii');
    expect(doc['is_built_in'], isFalse);
  });

  test('a built-in species or one with sightings cannot be deleted', () async {
    await species('grouper', 'Grouper', builtIn: true);
    await species('nudi', 'Nudibranch');
    await db
        .into(db.sightings)
        .insert(
          SightingsCompanion.insert(id: 'sg', diveId: 'd1', speciesId: 'nudi'),
        );

    final plan = await h.preview([
      deleteOp('species', 'grouper'),
      deleteOp('species', 'nudi'),
    ]);

    for (final item in plan.items) {
      expect(item.block!.reason, BlockReason.notPermitted);
    }
  });

  // The set runs in order, so the species is unused once its sightings go.
  test('a species whose sightings the set first deletes can go', () async {
    await species('nudi', 'Nudibranch');
    await db
        .into(db.sightings)
        .insert(
          SightingsCompanion.insert(id: 'sg', diveId: 'd1', speciesId: 'nudi'),
        );

    for (final first in [
      deleteOp('sightings', 'sg'),
      deleteOp('dives', 'd1'),
    ]) {
      final plan = await h.preview([first, deleteOp('species', 'nudi')]);
      expect(plan.items.last.block, isNull, reason: '${first['entity']}');
    }
    await h.run([deleteOp('dives', 'd1'), deleteOp('species', 'nudi')]);
    expect(await h.one('species', 'nudi'), isNull);
  });

  test(
    'deleting a custom species takes it off the sites expecting it',
    () async {
      await species('nudi', 'Nudibranch');
      await db
          .into(db.diveSites)
          .insert(
            DiveSitesCompanion.insert(
              id: 's1',
              name: 'Blue Hole',
              createdAt: t,
              updatedAt: t,
              diverId: const Value(kDiverA),
            ),
          );
      await db
          .into(db.siteSpecies)
          .insert(
            SiteSpeciesCompanion.insert(
              id: 'ss',
              siteId: 's1',
              speciesId: 'nudi',
              createdAt: t,
            ),
          );

      final plan = await h.preview([deleteOp('species', 'nudi')]);
      expect(plan.items.single.reach.unlinked, {'site_species': 1});

      await h.apply(plan);
      expect(await h.one('species', 'nudi'), isNull);
      expect(await db.select(db.siteSpecies).get(), isEmpty);
    },
  );

  group('groups (issue #5692)', () {
    test('is_group is refused on a built-in entry', () async {
      await species('grouper', 'Grouper', builtIn: true);

      final plan = await h.preview([
        updateOp('species', 'grouper', {'is_group': true}),
      ]);

      expect(plan.items.single.block!.reason, BlockReason.notPermitted);
    });

    test('making an entry a group clears its scientific name', () async {
      final id = (await h.run([
        createOp('species', {
          'common_name': 'Spanish Lobster',
          'scientific_name': 'Scyllarides aequinoctialis',
          'category': 'invertebrate',
          'taxonomy_class': 'Malacostraca',
        }),
      ])).created.single.id;
      expect((await h.one('species', id))!['is_group'], isFalse);

      await h.run([
        updateOp('species', id, {'is_group': true}),
      ]);

      final doc = (await h.one('species', id))!;
      expect(doc['is_group'], isTrue);
      expect(doc['scientific_name'], isNull);
      expect(doc['taxonomy_class'], isNull);
    });

    // The diver approves what the preview shows, so what the group loses is
    // in it.
    test('the preview of a new group lists what it loses', () async {
      final id = (await h.run([
        createOp('species', {
          'common_name': 'Spanish Lobster',
          'scientific_name': 'Scyllarides aequinoctialis',
          'category': 'invertebrate',
          'taxonomy_class': 'Malacostraca',
        }),
      ])).created.single.id;

      final plan = await h.preview([
        updateOp('species', id, {'is_group': true}),
      ]);

      final fields = plan.items.single.fields;
      expect(fields.keys, {'is_group', 'scientific_name', 'taxonomy_class'});
      expect(fields['scientific_name']!.oldValue, 'Scyllarides aequinoctialis');
      expect(fields['scientific_name']!.newValue, isNull);
      expect(fields['taxonomy_class']!.oldValue, 'Malacostraca');
      expect(fields['taxonomy_class']!.newValue, isNull);
    });

    test('the preview names no loss where there is none', () async {
      await species('own', 'Lobster');

      final plan = await h.preview([
        updateOp('species', 'own', {'is_group': true}),
      ]);

      expect(plan.items.single.fields.keys, {'is_group'});
    });

    test('a group is created as one, and an edit keeps it one', () async {
      final id = (await h.run([
        createOp('species', {
          'common_name': 'Lobster',
          'category': 'invertebrate',
          'is_group': true,
        }),
      ])).created.single.id;

      await h.run([
        updateOp('species', id, {'description': 'Any lobster'}),
      ]);

      expect((await h.one('species', id))!['is_group'], isTrue);
    });

    // The repository would drop the name, so the plan must not promise it.
    test('a scientific name is refused on a group', () async {
      final id = (await h.run([
        createOp('species', {
          'common_name': 'Lobster',
          'category': 'invertebrate',
          'is_group': true,
        }),
      ])).created.single.id;

      final plan = await h.preview([
        updateOp('species', id, {'scientific_name': 'Homarus gammarus'}),
        createOp('species', {
          'common_name': 'Crab',
          'category': 'invertebrate',
          'taxonomy_class': 'Malacostraca',
          'is_group': true,
        }),
      ]);

      expect(plan.items[0].block!.reason, BlockReason.invalidValue);
      expect(plan.items[1].block!.reason, BlockReason.invalidValue);

      final back = await h.preview([
        updateOp('species', id, {
          'scientific_name': 'Homarus gammarus',
          'is_group': false,
        }),
      ]);
      expect(back.items.single.block, isNull);
    });
  });
}
