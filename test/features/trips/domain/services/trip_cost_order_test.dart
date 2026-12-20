import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/features/trips/domain/services/trip_cost_order.dart';

TripCost _cost(
  String id, {
  String? title,
  TripCostStatus status = TripCostStatus.paid,
  DateTime? paidOn,
  DateTime? createdAt,
}) => TripCost(
  id: id,
  tripId: 't1',
  diverId: 'd1',
  kind: PriceKind.custom,
  description: title ?? id,
  unitAmount: 1,
  status: status,
  paidOn: paidOn,
  createdAt: createdAt ?? DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

TripCost _planned(String id, {String? title, DateTime? createdAt}) => _cost(
  id,
  title: title,
  status: TripCostStatus.planned,
  createdAt: createdAt,
);

List<String> _ids(List<TripCost> lines) => [for (final l in lines) l.id];

void main() {
  test('planned lines come first, alphabetically', () {
    final sorted = sortedTripCosts([
      _planned('Nitrox'),
      _cost('Accommodation', paidOn: DateTime.utc(2026, 3, 12)),
      _planned('boat dives'),
    ]);
    expect(_ids(sorted), ['boat dives', 'Nitrox', 'Accommodation']);
  });

  test('paid lines run newest first, A to Z on the same day', () {
    final sorted = sortedTripCosts([
      _cost('Park', paidOn: DateTime.utc(2026, 3, 14)),
      _cost('Deposit', paidOn: DateTime.utc(2026, 1, 2)),
      _cost('Hotel', paidOn: DateTime.utc(2026, 3, 14)),
    ]);
    expect(_ids(sorted), ['Hotel', 'Park', 'Deposit']);
  });

  test('a paid line with no date follows the dated ones', () {
    final sorted = sortedTripCosts([
      _cost('Tip'),
      _cost('Deposit', paidOn: DateTime.utc(2026, 1, 2)),
      _planned('Nitrox'),
    ]);
    expect(_ids(sorted), ['Nitrox', 'Deposit', 'Tip']);
  });

  test('accents and case fold', () {
    final sorted = sortedTripCosts([
      _planned('Zebra'),
      _planned('écueil'),
      _planned('Boat'),
    ]);
    expect(_ids(sorted), ['Boat', 'écueil', 'Zebra']);
  });

  test('full ties fall back to entry order, then id', () {
    final a = _planned(
      'a',
      title: 'Nitrox',
      createdAt: DateTime.utc(2026, 1, 2),
    );
    final b = _planned(
      'b',
      title: 'Nitrox',
      createdAt: DateTime.utc(2026, 1, 1),
    );
    expect(_ids(sortedTripCosts([a, b])), ['b', 'a']);

    final c = _planned('c', title: 'Nitrox');
    final d = _planned('d', title: 'Nitrox');
    expect(_ids(sortedTripCosts([d, c])), ['c', 'd']);
    expect(_ids(sortedTripCosts([c, d])), ['c', 'd']);
  });

  test('titleOf picks the sort title', () {
    final sorted = sortedTripCosts([
      _planned('x', title: ''),
      _planned('y', title: ''),
    ], titleOf: (c) => c.id == 'x' ? 'Rental' : 'Fee');
    expect(_ids(sorted), ['y', 'x']);
  });

  test('the input list is left as it was', () {
    final input = [_planned('b'), _planned('a')];
    sortedTripCosts(input);
    expect(_ids(input), ['b', 'a']);
  });
}
