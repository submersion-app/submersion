import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost_dive.dart';
import 'package:submersion/features/trips/domain/services/trip_cost_dive_choice.dart';

/// Which dives a cost line may take, and which it is offered (issue #5959).
void main() {
  TripCostDive dive(
    String id,
    int day, {
    String tripId = 'trip',
    String? center = 'blue',
    double? cost,
  }) => TripCostDive(
    id: id,
    number: day,
    dateTime: DateTime.utc(2026, 11, day),
    tripId: tripId,
    centerId: center,
    cost: cost,
  );

  TripCost line({
    String id = 'line',
    String tripId = 'trip',
    String? center = 'blue',
    int divesEach = 2,
    List<String> dives = const [],
  }) => TripCost(
    id: id,
    tripId: tripId,
    diverId: 'd',
    diveCenterId: center,
    kind: PriceKind.divePackage,
    unitAmount: 100,
    status: TripCostStatus.paid,
    divesEach: divesEach,
    diveIds: dives,
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  List<String> ids(List<TripCostDive> dives) => [for (final d in dives) d.id];

  test("the trip's own line takes side trips' dives too, oldest first", () {
    final dives = [
      dive('late', 9),
      dive('side', 5, tripId: 'side'),
      dive('early', 2),
    ];
    expect(ids(assignableDives(line(), dives, tabTripId: 'trip')), [
      'early',
      'side',
      'late',
    ]);
    expect(
      ids(assignableDives(line(tripId: 'side'), dives, tabTripId: 'trip')),
      ['side'],
    );
  });

  test('suggests the oldest free dives at the center, up to the count', () {
    final dives = [
      dive('typed', 1, cost: 45),
      dive('taken', 2),
      dive('elsewhere', 3, center: 'other'),
      dive('noCenter', 4, center: null),
      dive('one', 5),
      dive('two', 6),
      dive('three', 7),
    ];
    List<String> suggest(TripCost l) => suggestedPackageDives(
      line: l,
      assignable: dives,
      otherLines: [
        line(id: 'other', dives: ['taken']),
      ],
    );
    expect(suggest(line()), ['one', 'two']);
    expect(suggest(line(dives: ['one'])), ['two']);
    expect(suggest(line(dives: ['one', 'two'])), isEmpty);
    expect(suggest(line(center: null)), isEmpty);
    expect(suggest(line(divesEach: 0)), isEmpty);
  });
}
