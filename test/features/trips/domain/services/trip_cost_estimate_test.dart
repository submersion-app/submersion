import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/dive_centers/domain/services/dive_package_optimizer.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/features/trips/domain/services/trip_cost_estimate.dart';

DiveCenterPrice _price(
  String id,
  PriceKind kind,
  double amount, {
  int? dives,
  String notes = '',
}) => DiveCenterPrice(
  id: id,
  diveCenterId: 'c1',
  kind: kind,
  diveCount: dives,
  unit: kind.defaultUnit,
  amount: amount,
  currency: 'EUR',
  notes: notes,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

void main() {
  final single = _price('single', PriceKind.singleDive, 45);
  final tenPack = _price('ten', PriceKind.divePackage, 400, dives: 10);
  final rental = _price(
    'rental',
    PriceKind.gearRental,
    25,
    notes: 'Includes BCD and regulator',
  );

  List<TripCost> lines({Map<DiveCenterPrice, double> extras = const {}}) =>
      plannedLinesFor(
        tripId: 't1',
        diverId: 'd1',
        centerId: 'c1',
        mix: cheapestDiveMix([single, tenPack], 12, currency: 'EUR'),
        extras: extras,
        nameOf: (p) => p.id,
        now: DateTime.utc(2026, 12, 4),
        newId: (p) => 'line-${p.id}',
      );

  test('12 dives become a 10-pack line and a line of two singles', () {
    final made = lines();
    expect(made.map((l) => (l.sourcePriceId, l.quantity, l.unitAmount)), [
      ('ten', 1, 400),
      ('single', 2, 45),
    ]);
    expect(made.every((l) => l.status == TripCostStatus.planned), isTrue);
    expect(made.every((l) => l.diveCenterId == 'c1'), isTrue);
    expect(made.first.kind, PriceKind.divePackage);
    expect(made.first.currency, 'EUR');
    // The package line knows how many dives it covers (issue #5959).
    expect(made.map((l) => l.divesEach), [10, null]);
    expect(made.map((l) => l.divesCovered), [10, 2]);
  });

  test('extras follow with their quantities', () {
    final made = lines(extras: {rental: 5});
    expect(made.last.sourcePriceId, 'rental');
    expect(made.last.quantity, 5);
    expect(made.last.total, 125);
    expect(made.last.notes, 'Includes BCD and regulator');
  });

  test('planned line keeps its amount after price edit', () {
    final made = lines();
    final edited = single.copyWith(amount: 50);
    expect(edited.amount, 50);
    expect(made.last.unitAmount, 45);
  });

  test('no mix and no extras make no lines', () {
    expect(
      plannedLinesFor(
        tripId: 't1',
        diverId: 'd1',
        centerId: 'c1',
        mix: null,
        extras: const {},
        nameOf: (p) => p.id,
        now: DateTime.utc(2026),
        newId: (p) => p.id,
      ),
      isEmpty,
    );
  });

  // Issue #5287: a trip with no dates has no length to rent for, so a
  // per-day extra starts at one day, never at "null".
  group('estimateDefaultQuantity', () {
    test('a per-day extra runs the trip, or one day with no dates', () {
      expect(
        estimateDefaultQuantity(PriceUnit.perDay, tripDays: 8, dives: 0),
        '8',
      );
      expect(
        estimateDefaultQuantity(PriceUnit.perDay, tripDays: null, dives: 0),
        '1',
      );
    });

    test('per-dive and per-fill extras follow the dives typed', () {
      expect(
        estimateDefaultQuantity(PriceUnit.perDive, tripDays: null, dives: 12),
        '12',
      );
      expect(
        estimateDefaultQuantity(PriceUnit.perFill, tripDays: 3, dives: 0),
        '1',
      );
      expect(
        estimateDefaultQuantity(PriceUnit.each, tripDays: 3, dives: 4),
        '1',
      );
    });
  });
}
