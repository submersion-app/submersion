import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/insights/data/repositories/dive_spending_repository.dart';

import '../../../../helpers/test_database.dart';

/// What the Dive spending report reads (issue #5286): paid lines, fills
/// with a cost (package fills left out) and dives' own costs, never planned
/// lines or planned dives.
void main() {
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    await db.customStatement(
      "INSERT INTO divers (id, name, created_at, updated_at) "
      "VALUES ('d1', 'Me', 0, 0), ('d2', 'Other', 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO trips (id, name, start_date, end_date, created_at, '
      "updated_at, diver_id) VALUES ('t1', 'Red Sea', 0, 0, 0, 0, 'd1')",
    );
  });
  tearDown(tearDownTestDatabase);

  Future<void> line(String id, String status, {String diver = 'd1'}) =>
      db.customStatement(
        'INSERT INTO trip_costs (id, trip_id, diver_id, kind, quantity, '
        'unit_amount, currency, status, paid_on, created_at, updated_at) '
        "VALUES ('$id', 't1', '$diver', 'custom', 2, 100, 'EUR', '$status', "
        '1000, 0, 0)',
      );

  Future<void> dive(String id, {double? cost, bool planned = false}) =>
      db.customStatement(
        'INSERT INTO dives (id, diver_id, dive_date_time, trip_id, cost, '
        'cost_currency, is_planned, created_at, updated_at) '
        "VALUES ('$id', 'd1', 5000, 't1', ${cost ?? 'NULL'}, 'EUR', "
        '${planned ? 1 : 0}, 0, 0)',
      );

  test('paid lines, costed fills and dive costs; nothing planned', () async {
    await line('paid', 'paid');
    await line('planned', 'planned');
    await line('theirs', 'paid', diver: 'd2');
    await db.customStatement(
      'INSERT INTO trip_cylinders (id, trip_id, label, created_at, '
      "updated_at) VALUES ('cyl', 't1', 'A', 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO trip_cylinder_events (id, trip_cylinder_id, kind, '
      'occurred_at, cost, currency, is_package, created_at, updated_at) '
      "VALUES ('f1', 'cyl', 'fill', 3000, 8, 'EUR', 0, 0, 0), "
      "('f2', 'cyl', 'fill', 3000, 30, 'EUR', 1, 0, 0)",
    );
    await dive('own', cost: 45);
    await dive('plain');
    await dive('plan', cost: 99, planned: true);

    final data = await DiveSpendingRepository().load('d1');
    expect(data.sources.map((s) => s.amount), unorderedEquals([200, 8, 45]));
    expect(data.sources.firstWhere((s) => s.amount == 45).diveId, 'own');
    expect(data.loggedDivesByTrip['t1'], 2);
  });

  group('a dive on a cost line', () {
    Future<void> package(String status) async {
      await db.customStatement(
        'INSERT INTO trip_costs (id, trip_id, diver_id, kind, quantity, '
        'unit_amount, currency, status, dives_each, created_at, updated_at) '
        "VALUES ('boats', 't1', 'd1', 'divePackage', 4, 121.8, 'EUR', "
        "'$status', 2, 0, 0)",
      );
      await db.customStatement(
        'INSERT INTO trip_cost_dives (id, trip_cost_id, dive_id, created_at) '
        "VALUES ('l1', 'boats', 'on', 0), ('l2', 'boats', 'plain', 0)",
      );
    }

    setUp(() async {
      await dive('on', cost: 60.9);
      await dive('plain');
      await dive('off', cost: 45);
    });

    test('is not a second source once the line is paid', () async {
      await package('paid');
      final data = await DiveSpendingRepository().load('d1');
      expect(
        {for (final s in data.sources) s.diveId: s.amount},
        {null: closeTo(487.2, 1e-9), 'off': 45},
      );
      final line = data.sources.firstWhere((s) => s.diveId == null);
      expect(line.divesCovered, 8);
      expect(line.lineDiveIds, unorderedEquals(['on', 'plain']));
    });

    test('still counts its own cost while the line is planned', () async {
      await package('planned');
      final data = await DiveSpendingRepository().load('d1');
      expect(
        {for (final s in data.sources) s.diveId: s.amount},
        {'on': 60.9, 'off': 45},
      );
    });

    test('counts its own cost again once it leaves the trip', () async {
      await package('paid');
      await db.customStatement(
        "UPDATE dives SET trip_id = NULL WHERE id = 'on'",
      );
      final data = await DiveSpendingRepository().load('d1');
      expect(data.sources.map((s) => s.diveId), contains('on'));
      expect(data.sources.firstWhere((s) => s.diveId == null).lineDiveIds, [
        'plain',
      ]);
    });

    test('ticks the report when it is put on or taken off', () async {
      await package('paid');
      final tick = expectLater(
        DiveSpendingRepository().watchChanges(),
        emits(anything),
      );
      await db.delete(db.tripCostDives).go();
      await tick;
    });
  });
}
