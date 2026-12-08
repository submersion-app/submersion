import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';

import '../../../../helpers/test_database.dart';
import 'record_harness.dart';

/// Agent reads of a centre's prices and a trip's cost lines (issue #5286):
/// prices follow their centre; cost lines are each profile's own money.
void main() {
  late AppDatabase db;
  late RecordHarness h;

  setUp(() async {
    db = await setUpTestDatabase();
    h = RecordHarness(db);
    await seedTwoDivers(db);
    await db.customStatement(
      'INSERT INTO dive_centers (id, diver_id, name, created_at, updated_at) '
      "VALUES ('c-mine', '$kDiverA', 'Mine', 0, 0), "
      "('c-theirs', '$kDiverB', 'Theirs', 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO dive_center_prices (id, dive_center_id, kind, unit, '
      "amount, currency, created_at, updated_at) VALUES "
      "('p-mine', 'c-mine', 'singleDive', 'perDive', 45, 'EUR', 0, 0), "
      "('p-theirs', 'c-theirs', 'singleDive', 'perDive', 50, 'EUR', 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO trips (id, diver_id, name, start_date, end_date, '
      "created_at, updated_at, is_shared) VALUES "
      "('t1', '$kDiverA', 'Red Sea', 0, 0, 0, 0, 1)",
    );
    await db.customStatement(
      'INSERT INTO trip_costs (id, trip_id, diver_id, kind, unit_amount, '
      "status, created_at, updated_at) VALUES "
      "('k-mine', 't1', '$kDiverA', 'custom', 400, 'paid', 0, 0), "
      "('k-theirs', 't1', '$kDiverB', 'custom', 300, 'paid', 0, 0)",
    );
  });
  tearDown(tearDownTestDatabase);

  test('center prices follow their center', () async {
    final doc = (await h.one('center_prices', 'p-mine'))!;
    expect(doc['center_id'], 'c-mine');
    expect(doc['amount'], 45.0);
    expect(await h.one('center_prices', 'p-theirs'), isNull);
    expect(await h.list('center_prices', parentId: 'c-mine'), ['p-mine']);
  });

  test('trip costs are only the reader\'s own lines', () async {
    expect(await h.list('trip_costs'), ['k-mine']);
    expect(await h.one('trip_costs', 'k-theirs'), isNull);
    expect(await h.list('trip_costs', diverId: kDiverB), ['k-theirs']);
  });
}
