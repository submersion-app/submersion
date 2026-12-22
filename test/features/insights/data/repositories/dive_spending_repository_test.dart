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
}
