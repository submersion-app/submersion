import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/features/trips/presentation/editing/trip_costs_sitting.dart';

/// A dive is on one line at most, in the sitting as in the store
/// (issue #5959).
void main() {
  TripCost line(String id, List<String> dives) => TripCost(
    id: id,
    tripId: 't',
    diverId: 'd',
    kind: PriceKind.divePackage,
    unitAmount: 100,
    status: TripCostStatus.paid,
    divesEach: 10,
    diveIds: dives,
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  Map<String, List<String>> dives(List<TripCost> lines) => {
    for (final l in lines) l.id: l.diveIds,
  };

  test("a dive put on one line leaves the others, new or not", () {
    final held = [
      line('a', ['1', '2']),
      line('b', ['3']),
    ];
    expect(dives(costsWith(held, line('b', ['3', '2']))), {
      'a': ['1'],
      'b': ['3', '2'],
    });
    expect(dives(costsWith(held, line('new', ['1', '3']))), {
      'a': ['2'],
      'b': <String>[],
      'new': ['1', '3'],
    });
  });

  test('lines that share no dive are left as they are', () {
    final other = line('a', ['1']);
    final after = costsWith([other, line('b', [])], line('b', ['2']));
    expect(after.first, same(other));
    expect(dives(after), {
      'a': ['1'],
      'b': ['2'],
    });
  });
}
