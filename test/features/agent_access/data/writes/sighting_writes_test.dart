import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' hide Dive;
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';
import 'package:submersion/features/agent_access/domain/agent_tool_error.dart';

import '../../../../helpers/test_database.dart';
import '../records/record_harness.dart';
import 'child_write_harness.dart';

void main() {
  late AppDatabase db;
  late ChildWriteHarness h;

  Future<void> species(String id, String name) => db
      .into(db.species)
      .insert(
        SpeciesCompanion.insert(id: id, commonName: name, category: 'fish'),
      );

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    h = ChildWriteHarness(db);
    await h.seed();
    await species('sp1', 'Clownfish');
    await species('sp2', 'Moray eel');
    await db
        .into(db.sightings)
        .insert(
          const SightingsCompanion(
            id: Value('s1'),
            diveId: Value('d1'),
            speciesId: Value('sp1'),
            count: Value(2),
            notes: Value('Anemone'),
          ),
        );
  });
  tearDown(() => tearDownTestDatabase());

  test('a sighting is added with its species and count', () async {
    final result = await h.run([
      createOp('sightings', {'dive_id': 'd2', 'species_id': 'sp2', 'count': 3}),
    ]);

    final doc = (await h.one(
      'sightings',
      result.created.single.id,
      diverId: kDiverB,
    ))!;
    expect(doc['dive_id'], 'd2');
    expect(doc['species_name'], 'Moray eel');
    expect(doc['abundance'], 'exact');
    expect(doc['count'], 3);
    expect(doc['notes'], '');
    expect(h.refreshed.single, {'d2'});
  });

  group('abundance (issue #4337)', () {
    Future<Map<String, Object?>> created(Map<String, Object?> values) async {
      final result = await h.run([createOp('sightings', values)]);
      return (await h.one(
        'sightings',
        result.created.single.id,
        diverId: kDiverB,
      ))!;
    }

    test('a sighting given no number is Seen', () async {
      final doc = await created({'dive_id': 'd2', 'species_id': 'sp2'});
      expect(doc['abundance'], 'seen');
      expect(doc['count'], 1);
    });

    test('a REEF group stores count 1', () async {
      final doc = await created({
        'dive_id': 'd2',
        'species_id': 'sp2',
        'abundance': 'few',
        'count': 9,
      });
      expect(doc['abundance'], 'few');
      expect(doc['count'], 1);
    });

    test('an update to a group drops the exact count', () async {
      await h.run([
        updateOp('sightings', 's1', {'abundance': 'many'}),
      ]);
      final doc = (await h.one('sightings', 's1'))!;
      expect(doc['abundance'], 'many');
      expect(doc['count'], 1);
      expect(doc['notes'], 'Anemone');
    });

    test('an update giving only a count makes a Seen sighting exact', () async {
      await (db.update(db.sightings)..where((s) => s.id.equals('s1'))).write(
        const SightingsCompanion(abundance: Value('seen'), count: Value(1)),
      );
      await h.run([
        updateOp('sightings', 's1', {'count': 4}),
      ]);
      final doc = (await h.one('sightings', 's1'))!;
      expect(doc['abundance'], 'exact');
      expect(doc['count'], 4);
    });

    test('an update to exact with no count keeps the stored number', () async {
      await h.run([
        updateOp('sightings', 's1', {'abundance': 'exact'}),
      ]);
      final doc = (await h.one('sightings', 's1'))!;
      expect(doc['abundance'], 'exact');
      expect(doc['count'], 2);
    });
  });

  test('a new sighting names its species and its dive', () async {
    final plan = await h.preview([
      createOp('sightings', {'dive_id': 'd1', 'species_id': 'sp2'}),
    ]);

    expect(plan.items.single.names, {'d1': 'Dive d1', 'sp2': 'Moray eel'});
  });

  // Issue #656: the confirm dialog shows a sighting by its species' name in
  // the diver's language, which needs the species id beside the title.
  test('an update carries the species it is of', () async {
    final plan = await h.preview([
      updateOp('sightings', 's1', {'count': 5}),
    ]);

    expect(plan.items.single.title, 'Clownfish');
    expect(plan.items.single.context, {'species_id': 'sp1'});
  });

  test('a species that does not exist is blocked', () async {
    final plan = await h.preview([
      createOp('sightings', {'dive_id': 'd1', 'species_id': 'nope'}),
    ]);

    expect(plan.items.single.block!.reason, BlockReason.unknownReference);
  });

  test('a species gone after the preview refuses the plan', () async {
    final plan = await h.preview([
      createOp('sightings', {'dive_id': 'd1', 'species_id': 'sp2'}),
    ]);
    await (db.delete(db.species)..where((s) => s.id.equals('sp2'))).go();

    await expectLater(
      h.apply(plan),
      throwsA(
        isA<AgentToolException>().having(
          (e) => e.code,
          'code',
          AgentToolErrorCode.planStale,
        ),
      ),
    );
  });

  group('seen at (issue #5092)', () {
    test('a sighting is added with its time', () async {
      final result = await h.run([
        createOp('sightings', {
          'dive_id': 'd2',
          'species_id': 'sp2',
          'seen_at_seconds': 300,
        }),
      ]);
      final doc = (await h.one(
        'sightings',
        result.created.single.id,
        diverId: kDiverB,
      ))!;
      expect(doc['seen_at_seconds'], 300);
    });

    test('an update sets and then clears the time', () async {
      await h.run([
        updateOp('sightings', 's1', {'seen_at_seconds': 420}),
      ]);
      expect((await h.one('sightings', 's1'))!['seen_at_seconds'], 420);

      await h.run([
        updateOp('sightings', 's1', {'seen_at_seconds': null}),
      ]);
      expect((await h.one('sightings', 's1'))!['seen_at_seconds'], isNull);
    });

    test('an update that names no time keeps it', () async {
      await h.run([
        updateOp('sightings', 's1', {'seen_at_seconds': 420}),
      ]);
      await h.run([
        updateOp('sightings', 's1', {'notes': 'Wall'}),
      ]);
      expect((await h.one('sightings', 's1'))!['seen_at_seconds'], 420);
    });

    test('a time past the end of the dive is not stored', () async {
      await db.customStatement(
        "UPDATE dives SET runtime = 2400 WHERE id = 'd1'",
      );
      await h.run([
        updateOp('sightings', 's1', {'seen_at_seconds': 420}),
      ]);
      // An update keeps the time it had rather than losing it.
      await h.run([
        updateOp('sightings', 's1', {'seen_at_seconds': 3000}),
      ]);
      expect((await h.one('sightings', 's1'))!['seen_at_seconds'], 420);

      // A new sighting gets none.
      final result = await h.run([
        createOp('sightings', {
          'dive_id': 'd1',
          'species_id': 'sp2',
          'seen_at_seconds': 3000,
        }),
      ]);
      expect(
        (await h.one(
          'sightings',
          result.created.single.id,
        ))!['seen_at_seconds'],
        isNull,
      );
    });
  });

  test('an update keeps what it does not name', () async {
    await h.run([
      updateOp('sightings', 's1', {'count': 5}),
    ]);

    final doc = (await h.one('sightings', 's1'))!;
    expect(doc['count'], 5);
    expect(doc['notes'], 'Anemone');
    expect(doc['species_id'], 'sp1');
  });

  test('a sighting keeps its species', () async {
    final plan = await h.preview([
      updateOp('sightings', 's1', {'species_id': 'sp2'}),
    ]);

    expect(plan.items.single.block!.reason, BlockReason.notPermitted);
    expect(plan.items.single.title, 'Clownfish');
  });

  test('a delete removes the sighting and a revert restores it', () async {
    final result = await h.run([deleteOp('sightings', 's1')]);
    expect(await h.one('sightings', 's1'), isNull);

    await h.revert(result);

    expect((await h.one('sightings', 's1'))!['count'], 2);
  });
}
