import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/domain/services/course_trip_cost.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';

/// What trip cost lines make a course cost (issue #5959).
void main() {
  TripCost line(
    double amount, {
    String? currency = 'EUR',
    TripCostStatus status = TripCostStatus.paid,
    String trip = 't1',
  }) => TripCost(
    id: 'l$amount$currency$trip',
    tripId: trip,
    diverId: 'd1',
    kind: PriceKind.course,
    unitAmount: amount,
    currency: currency,
    status: status,
    courseId: 'k1',
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );
  final typed = Course(
    id: 'k1',
    diverId: 'd1',
    name: 'Rescue',
    agency: 'padi',
    startDate: DateTime(2026),
    cost: 300,
    costCurrency: 'USD',
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );
  const names = {'t1': 'Bonaire', 't2': 'Red Sea'};

  test('a deposit and a balance add up', () {
    final costs = courseTripCosts(
      [line(100), line(250, trip: 't2')],
      names,
      'USD',
    );
    expect(costs.paid.amounts, [(currency: 'EUR', amount: 350.0)]);
    expect(costs.paid.trips, [
      (id: 't1', name: 'Bonaire'),
      (id: 't2', name: 'Red Sea'),
    ]);
    expect(costs.planned.amounts, isEmpty);
    final shown = courseShowingTripCost(typed, costs);
    expect((shown.cost, shown.costCurrency), (350, 'EUR'));
  });

  test('currencies stay apart, in code order, a missing one the default', () {
    final costs = courseTripCosts(
      [line(250, currency: null), line(100), line(50, currency: ' usd ')],
      names,
      'USD',
    );
    expect(costs.paid.amounts, [
      (currency: 'EUR', amount: 100.0),
      (currency: 'USD', amount: 300.0),
    ]);
    expect(costs.paid.trips, [(id: 't1', name: 'Bonaire')]);
    final shown = courseShowingTripCost(typed, costs);
    expect((shown.cost, shown.costCurrency), (100, 'EUR'));
  });

  test('a planned line leaves the typed cost', () {
    final costs = courseTripCosts(
      [line(400, status: TripCostStatus.planned)],
      names,
      'USD',
    );
    expect(costs.paid.amounts, isEmpty);
    expect(costs.planned.amounts, [(currency: 'EUR', amount: 400.0)]);
    expect(courseShowingTripCost(typed, costs), typed);
    expect(courseShowingTripCost(typed, null), typed);
  });
}
