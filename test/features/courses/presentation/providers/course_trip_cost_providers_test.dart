import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' show AppDatabase;
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/presentation/providers/course_query_providers.dart';
import 'package:submersion/features/courses/presentation/providers/course_trip_cost_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_database.dart';

/// A course's trip costs as read from the store (issue #5959).
void main() {
  late AppDatabase db;
  late ProviderContainer container;
  final courses = [
    for (final (id, cost) in [('k1', 300.0), ('k2', 80.0)])
      Course(
        id: id,
        diverId: 'd1',
        name: id,
        agency: 'padi',
        startDate: DateTime(2026),
        cost: cost,
        costCurrency: 'USD',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
  ];

  Future<void> line(String id, double amount, {String kind = 'course'}) =>
      db.customStatement(
        'INSERT INTO trip_costs (id, trip_id, diver_id, kind, unit_amount, '
        'currency, status, course_id, created_at, updated_at) '
        "VALUES ('$id', 't1', 'd1', '$kind', $amount, 'EUR', 'paid', 'k1', "
        '0, 0)',
      );

  setUp(() async {
    db = await setUpTestDatabase();
    for (final sql in [
      "INSERT INTO divers (id, name, created_at, updated_at) "
          "VALUES ('d1', 'Me', 0, 0)",
      'INSERT INTO trips (id, name, start_date, end_date, created_at, '
          "updated_at, diver_id) VALUES ('t1', 'Bonaire', 0, 0, 0, 0, 'd1')",
      'INSERT INTO courses (id, diver_id, name, agency, start_date, '
          "created_at, updated_at) VALUES ('k1', 'd1', 'k1', 'padi', 0, 0, 0)",
    ]) {
      await db.customStatement(sql);
    }
    container = ProviderContainer(
      overrides: [
        defaultCurrencyProvider.overrideWithValue('USD'),
        filteredCoursesProvider.overrideWithValue(AsyncValue.data(courses)),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await tearDownTestDatabase();
  });

  test("a course's lines add up and name their trip", () async {
    await line('deposit', 100);
    await line('balance', 250);
    await line('stale', 999, kind: 'nitrox');
    final costs = await container.read(courseTripCostsProvider('k1').future);
    expect(costs.paid.amounts, [(currency: 'EUR', amount: 350.0)]);
    expect(costs.paid.trips, [(id: 't1', name: 'Bonaire')]);
  });

  test(
    'the table reads the same figure, in one list until it changes',
    () async {
      await line('deposit', 100);
      await container.read(allCourseTripCostsProvider.future);
      final shown = container.read(tableCoursesProvider).value!;
      expect(
        [for (final c in shown) (c.cost, c.costCurrency)],
        [(100.0, 'EUR'), (80.0, 'USD')],
      );
      expect(
        identical(container.read(tableCoursesProvider).value, shown),
        isTrue,
      );
      // The courses themselves keep what was typed.
      expect(courses.first.cost, 300);
    },
  );
}
