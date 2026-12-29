import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' hide Dive;
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';

import '../../../../helpers/test_database.dart';
import '../records/record_harness.dart';
import 'child_write_harness.dart';

/// The dives and the course of a trip cost line (issue #5959), read and
/// written by an agent under the same rules as the screens.
void main() {
  late AppDatabase db;
  late ChildWriteHarness h;
  late String trip;

  Future<String> made(String entity, Map<String, Object?> fields) async =>
      (await h.run([createOp(entity, fields)])).created.single.id;

  Future<String> package({int each = 2, double quantity = 1}) =>
      made('trip_costs', {
        'trip_id': trip,
        'kind': 'divePackage',
        'description': 'Boat dives',
        'unit_amount': 100,
        'currency': 'EUR',
        'quantity': quantity,
        'dives_each': each,
      });

  Map<String, Object?> dives(
    String line, {
    List<String> add = const [],
    List<String> remove = const [],
    Map<String, Object?>? fields,
  }) => {
    'op': 'update',
    'entity': 'trip_costs',
    'id': line,
    'fields': ?fields,
    'relations': {
      'dive_ids': {
        if (add.isNotEmpty) 'add': add,
        if (remove.isNotEmpty) 'remove': remove,
      },
    },
  };

  Future<void> onTrip(String dive, {bool planned = false}) =>
      (db.update(db.dives)..where((t) => t.id.equals(dive))).write(
        DivesCompanion(tripId: Value(trip), isPlanned: Value(planned)),
      );

  Future<BlockReason?> blockOf(Map<String, Object?> op) async =>
      (await h.preview([op])).items.single.block?.reason;

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    h = ChildWriteHarness(db);
    await h.seed();
    trip = await made('trips', {
      'name': 'Red Sea',
      'start_date': '2024-03-10',
      'end_date': '2024-03-20',
    });
    await onTrip('d1');
    for (final id in ['d3', 'd4']) {
      await h.dive(id);
      await onTrip(id);
    }
    await h.dive('home');
  });
  tearDown(tearDownTestDatabase);

  test('dives go on a line, come off, and a revert puts them back', () async {
    final line = await package();
    var doc = (await h.one('trip_costs', line))!;
    expect(doc['dives_each'], 2);
    expect(doc['dives_covered'], 2);
    expect(doc['dive_ids'], isEmpty);
    expect(doc['dive_share'], 50.0);

    final added = await h.run([
      dives(line, add: ['d1', 'd3']),
    ]);
    doc = (await h.one('trip_costs', line))!;
    expect(doc['dive_ids'], unorderedEquals(['d1', 'd3']));

    await h.revert(added);
    expect((await h.one('trip_costs', line))!['dive_ids'], isEmpty);

    await h.run([
      dives(line, add: ['d1', 'd3']),
    ]);
    await h.run([
      dives(line, remove: ['d1']),
    ]);
    expect((await h.one('trip_costs', line))!['dive_ids'], ['d3']);
  });

  test('deleting a line says which links go and leaves the dives', () async {
    final line = await package();
    await h.run([
      dives(line, add: ['d1', 'd3']),
    ]);
    final plan = await h.preview([deleteOp('trip_costs', line)]);
    expect(plan.items.single.reach.parts, {'trip_cost_dives': 2});

    final deleted = await h.apply(plan);
    expect(await h.one('trip_costs', line), isNull);
    final dive = (await h.one('dives', 'd1'))!;
    expect(dive['package_cost'], isNull);

    await h.revert(deleted);
    expect(
      (await h.one('trip_costs', line))!['dive_ids'],
      unorderedEquals(['d1', 'd3']),
    );
  });

  test('a dive document names the line and keeps its typed cost', () async {
    final line = await package();
    await h.run([
      updateOp('dives', 'd1', {'cost': 45, 'cost_currency': 'USD'}),
      dives(line, add: ['d1']),
    ]);
    final doc = (await h.one('dives', 'd1'))!;
    expect(doc['cost'], 45.0);
    expect(doc['cost_currency'], 'USD');
    expect(doc['package_cost'], {
      'trip_cost_id': line,
      'trip_id': trip,
      'description': 'Boat dives',
      'status': 'paid',
      'share': 50.0,
      'currency': 'EUR',
    });
    final other = (await h.one('dives', 'd3'))!;
    expect(other, containsPair('package_cost', null));
  });

  test('a dive that cannot count on the line is refused', () async {
    final line = await package();
    await onTrip('d4', planned: true);
    expect(await blockOf(dives(line, add: ['home'])), BlockReason.invalidValue);
    expect(await blockOf(dives(line, add: ['d4'])), BlockReason.invalidValue);
    expect(
      await blockOf(dives(line, add: ['d2'])),
      BlockReason.otherProfileReference,
    );
  });

  test('more dives than the line covers are refused either way', () async {
    final line = await package();
    expect(
      await blockOf(dives(line, add: ['d1', 'd3', 'd4'])),
      BlockReason.invalidValue,
    );
    await h.run([
      dives(line, add: ['d1', 'd3']),
    ]);
    expect(
      await blockOf(updateOp('trip_costs', line, {'dives_each': 1})),
      BlockReason.invalidValue,
    );
    expect(
      await blockOf(updateOp('trip_costs', line, {'quantity': 0.5})),
      BlockReason.invalidValue,
    );
    // Lowered together with the dive that goes, it fits.
    expect(
      await blockOf(dives(line, remove: ['d1'], fields: {'dives_each': 1})),
      isNull,
    );
    expect(
      await blockOf(updateOp('trip_costs', line, {'notes': 'Nitrox extra'})),
      isNull,
    );
  });

  test('a dive on another line moves, and the plan says so', () async {
    final first = await package();
    final second = await package();
    await h.run([
      dives(first, add: ['d1']),
    ]);
    final plan = await h.preview([
      dives(second, add: ['d1']),
    ]);
    expect(plan.items.single.alsoChanges, {'trip_costs': 1});
    await h.apply(plan);
    expect((await h.one('trip_costs', first))!['dive_ids'], isEmpty);
    expect((await h.one('trip_costs', second))!['dive_ids'], ['d1']);
  });

  test('dives_each is for a package only', () async {
    expect(
      await blockOf(
        createOp('trip_costs', {
          'trip_id': trip,
          'kind': 'gearRental',
          'unit_amount': 25,
          'dives_each': 10,
        }),
      ),
      BlockReason.invalidValue,
    );
  });

  group('a course line', () {
    late String course;

    Map<String, Object?> fields(String kind) => {
      'trip_id': trip,
      'kind': kind,
      'description': 'Deposit',
      'unit_amount': 100,
      'currency': 'EUR',
      'course_id': course,
    };

    setUp(() async {
      course = await made('courses', {
        'name': 'Rescue',
        'start_date': '2024-03-10',
        'cost': 300,
      });
    });

    test('names its course, and the course its lines', () async {
      expect((await h.one('courses', course))!['trip_costs'], isEmpty);
      final line = await made('trip_costs', fields('course'));
      expect((await h.one('trip_costs', line))!['course_id'], course);
      final doc = (await h.one('courses', course))!;
      expect(doc['cost'], 300.0);
      expect(doc['trip_costs'], [
        {
          'trip_cost_id': line,
          'trip_id': trip,
          'description': 'Deposit',
          'status': 'paid',
          'total': 100.0,
          'currency': 'EUR',
        },
      ]);
    });

    test('is refused for another kind or a course not the diver\'s', () async {
      expect(
        await blockOf(createOp('trip_costs', fields('custom'))),
        BlockReason.invalidValue,
      );
      final line = await made('trip_costs', fields('course'));
      expect(
        await blockOf(updateOp('trip_costs', line, {'kind': 'custom'})),
        BlockReason.invalidValue,
      );
      await db.customStatement(
        'INSERT INTO courses (id, diver_id, name, agency, start_date, '
        "created_at, updated_at) VALUES ('theirs', '$kDiverB', 'Deep', "
        "'padi', 0, 0, 0)",
      );
      expect(
        await blockOf(updateOp('trip_costs', line, {'course_id': 'theirs'})),
        BlockReason.otherProfileReference,
      );
    });
  });
}
