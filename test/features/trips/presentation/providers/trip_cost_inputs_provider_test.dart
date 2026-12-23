import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_cost_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// The Costs tab counts logged dives as the spending report does: planned
/// dives and open drafts are left out, with their own costs (issue #5286).
void main() {
  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  test('planned dives and open drafts are not logged dives', () async {
    Dive dive(String id, {bool planned = false, bool draft = false}) =>
        createTestDiveWithBottomTime().copyWith(
          id: id,
          isPlanned: planned,
          isDraft: draft,
          cost: 45,
          costCurrency: 'EUR',
        );
    final container = ProviderContainer(
      overrides: [
        validatedCurrentDiverIdProvider.overrideWith((ref) async => 'd1'),
        divesForTripProvider('t1').overrideWith(
          (ref) async => [
            dive('logged'),
            dive('plan', planned: true),
            dive('draft', draft: true),
          ],
        ),
      ],
    );
    addTearDown(container.dispose);
    final inputs = await container.read(tripCostInputsProvider('t1').future);
    expect(inputs.dives.map((d) => (d.id, d.cost)), [('logged', 45)]);
    expect(inputs.parentLines, isEmpty);
    expect(inputs.parentTripName, isNull);
  });

  Future<TripCostInputs> sideTripInputs({List<String> extra = const []}) async {
    final db = DatabaseService.instance.database;
    for (final sql in [
      for (final d in ['d1', 'd2'])
        "INSERT INTO divers (id, name, created_at, updated_at) "
            "VALUES ('$d', '$d', 0, 0)",
      for (final (id, parent) in [('big', 'NULL'), ('side', "'big'")])
        "INSERT INTO trips (id, name, start_date, end_date, created_at, "
            "updated_at, diver_id, parent_trip_id, is_shared) "
            "VALUES ('$id', '$id', 0, 0, 0, 0, 'd2', $parent, 1)",
      for (final (id, diver) in [('mine', 'd1'), ('theirs', 'd2')])
        "INSERT INTO trip_costs (id, trip_id, diver_id, kind, unit_amount, "
            "status, dives_each, created_at, updated_at) "
            "VALUES ('$id', 'big', '$diver', 'divePackage', 400, 'paid', 10, "
            "0, 0)",
      ...extra,
    ]) {
      await db.customStatement(sql);
    }
    final container = ProviderContainer(
      overrides: [
        validatedCurrentDiverIdProvider.overrideWith((ref) async => 'd1'),
        divesForTripProvider('side').overrideWith((ref) async => const []),
      ],
    );
    addTearDown(container.dispose);
    return container.read(tripCostInputsProvider('side').future);
  }

  test("a side trip reads the active diver's lines on its larger "
      'trip', () async {
    final inputs = await sideTripInputs();
    expect(inputs.parentLines.map((l) => l.id), ['mine']);
    expect(inputs.parentTripName, 'big');
  });

  // Their package there still pays for their dives here.
  test('and keeps reading them, unnamed, once the diver cannot see that '
      'trip', () async {
    final inputs = await sideTripInputs(
      extra: [
        "INSERT INTO trip_hides (id, trip_id, diver_id, created_at) "
            "VALUES ('h', 'big', 'd1', 0)",
      ],
    );
    expect(inputs.parentLines.map((l) => l.id), ['mine']);
    expect(inputs.parentTripName, isNull);
  });
}
