import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';

/// What a cost line covers and what one of its dives costs (issue #5959).
void main() {
  TripCost line({
    PriceKind kind = PriceKind.divePackage,
    double quantity = 1,
    int? divesEach,
    double unitAmount = 100,
    TripCostStatus status = TripCostStatus.paid,
    int dives = 0,
  }) => TripCost(
    id: 'c',
    tripId: 't',
    diverId: 'd',
    kind: kind,
    quantity: quantity,
    unitAmount: unitAmount,
    status: status,
    divesEach: divesEach,
    diveIds: [for (var i = 0; i < dives; i++) 'dive$i'],
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  test('four two-tank trips cover eight dives at an even share', () {
    final boats = line(quantity: 4, divesEach: 2, unitAmount: 121.8, dives: 5);
    expect(boats.divesCovered, 8);
    expect(boats.divesLeft, 3);
    expect(boats.diveShare, closeTo(60.9, 1e-9));
  });

  test('a fractional quantity rounds down to whole dives', () {
    // 2.3 * 10 is 22.999999999999996 in floating point.
    expect(line(quantity: 2.3, divesEach: 10).divesCovered, 23);
    expect(line(quantity: 1.55, divesEach: 10).divesCovered, 15);
    expect(line(quantity: 0.5, divesEach: 1).divesCovered, 0);
    expect(line(quantity: 0.5, divesEach: 1).diveShare, isNull);
  });

  test('a package with no count covers none, a single dive its quantity', () {
    expect(line().divesCovered, 0);
    expect(line().diveShare, isNull);
    expect(line(kind: PriceKind.singleDive, quantity: 3).divesCovered, 3);
    // A count left over from when the line was a package does not count.
    expect(
      line(kind: PriceKind.singleDive, quantity: 3, divesEach: 9).divesCovered,
      3,
    );
    expect(line(kind: PriceKind.boatFee, divesEach: 5).divesCovered, 0);
  });

  test('nine dives on a package of eight never add up to more than its '
      'price', () {
    final over = line(quantity: 4, divesEach: 2, unitAmount: 121.8, dives: 9);
    expect(over.diveShare! * 9, closeTo(over.total, 1e-9));
    expect(over.divesLeft, 0);
  });

  test('only a paid line that covers dives sets their cost', () {
    expect(line(divesEach: 2).setsDiveCost, isTrue);
    expect(line().setsDiveCost, isFalse);
    expect(
      line(divesEach: 2, status: TripCostStatus.planned).setsDiveCost,
      isFalse,
    );
  });

  test('copyWith sets and clears the count and the course', () {
    final set = line().copyWith(divesEach: 4, courseId: 'co', diveIds: ['x']);
    expect((set.divesEach, set.courseId, set.diveIds.single), (4, 'co', 'x'));
    expect(set.copyWith(notes: 'n').divesEach, 4);
    final cleared = set.copyWith(divesEach: null, courseId: null);
    expect((cleared.divesEach, cleared.courseId), (null, null));
    expect(set, isNot(set.copyWith(diveIds: const [])));
  });
}
