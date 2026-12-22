import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/features/trips/domain/entities/trip_cylinder_event.dart';
import 'package:submersion/features/trips/domain/services/trip_cost_summary.dart';

TripCost _line(
  String id,
  double amount, {
  double quantity = 1,
  String? currency = 'EUR',
  TripCostStatus status = TripCostStatus.paid,
  String tripId = 't1',
  DateTime? paidOn,
}) => TripCost(
  id: id,
  tripId: tripId,
  diverId: 'd1',
  kind: PriceKind.custom,
  description: id,
  quantity: quantity,
  unitAmount: amount,
  currency: currency,
  status: status,
  paidOn: paidOn,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

TripCylinderEvent _fill(
  String id,
  double? cost, {
  String? currency = 'EUR',
  bool package = false,
}) => TripCylinderEvent(
  id: id,
  tripCylinderId: 'cyl',
  kind: TripCylinderEventKind.fill,
  occurredAt: DateTime.utc(2026, 11, 3),
  cost: cost,
  currency: currency,
  isPackage: package,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

void main() {
  test('paid, planned and per dive come out per currency', () {
    final summary = buildTripCostSummary(
      lines: [
        _line('package', 400),
        _line('rental', 25, quantity: 5),
        _line('nitrox', 8, quantity: 10, status: TripCostStatus.planned),
        _line('park', 150, quantity: 2, currency: 'EGP'),
      ],
      fills: [
        _fill('f1', 8),
        _fill('f2', 8),
        _fill('f3', 8),
        _fill('package-fill', 30, package: true),
        _fill('no-cost', null),
      ],
      diveCosts: const [
        (diveId: 'dv', diveNumber: 413, amount: 45, currency: 'EUR'),
      ],
      loggedDives: 11,
      defaultCurrency: 'EUR',
    );
    final eur = summary.totals.firstWhere((t) => t.currency == 'EUR');
    expect(eur.paid, 594);
    expect(eur.planned, 80);
    expect(eur.perDive, closeTo(54.0, 1e-9));
    final egp = summary.totals.firstWhere((t) => t.currency == 'EGP');
    expect(egp.paid, 300);
    expect(egp.planned, 0);
    expect(summary.totals.first.currency, 'EUR');
    final fills = summary.entries.whereType<TripCostFillEntry>().single;
    expect(fills.fills, 3);
    expect(fills.amount, 24);
    expect(
      summary.entries.whereType<TripCostDiveEntry>().single.diveNumber,
      413,
    );
  });

  test('with no logged dives there is no per-dive figure', () {
    final summary = buildTripCostSummary(
      lines: [_line('package', 400)],
      fills: const [],
      diveCosts: const [],
      loggedDives: 0,
      defaultCurrency: 'EUR',
    );
    expect(summary.totals.single.perDive, isNull);
  });

  test('a line with no currency is in the default currency', () {
    final summary = buildTripCostSummary(
      lines: [_line('x', 10, currency: null), _line('y', 5)],
      fills: const [],
      diveCosts: const [],
      loggedDives: 1,
      defaultCurrency: 'EUR',
    );
    expect(summary.totals.single.paid, 15);
  });

  test('a planned-only currency still shows, with nothing paid', () {
    final summary = buildTripCostSummary(
      lines: [_line('x', 10, status: TripCostStatus.planned, currency: 'USD')],
      fills: const [],
      diveCosts: const [],
      loggedDives: 3,
      defaultCurrency: 'EUR',
    );
    expect(summary.totals.single.paid, 0);
    expect(summary.totals.single.planned, 10);
    expect(summary.totals.single.perDive, isNull);
  });

  test('side trip lines carry their trip name', () {
    final summary = buildTripCostSummary(
      lines: [_line('x', 10, tripId: 'side')],
      fills: const [],
      diveCosts: const [],
      loggedDives: 1,
      defaultCurrency: 'EUR',
      sideTripNames: const {'side': 'Dahab days'},
    );
    final entry = summary.entries.whereType<TripCostLineEntry>().single;
    expect(entry.sideTripName, 'Dahab days');
  });

  test('line rows come sorted, fills and dives after them', () {
    final summary = buildTripCostSummary(
      lines: [
        _line('Old', 10, paidOn: DateTime.utc(2026, 11, 1)),
        _line('Nitrox', 8, status: TripCostStatus.planned),
        _line('New', 20, paidOn: DateTime.utc(2026, 11, 3)),
      ],
      fills: [_fill('f1', 8)],
      diveCosts: const [
        (diveId: 'dv', diveNumber: 7, amount: 45.0, currency: 'EUR'),
      ],
      loggedDives: 1,
      defaultCurrency: 'EUR',
    );
    expect(
      [
        for (final e in summary.entries)
          switch (e) {
            TripCostLineEntry(:final cost) => cost.description,
            TripCostFillEntry() => 'fills',
            TripCostDiveEntry() => 'dive',
          },
      ],
      ['Nitrox', 'New', 'Old', 'fills', 'dive'],
    );
  });

  test('titleOf sets the alphabetical order of the rows', () {
    final summary = buildTripCostSummary(
      lines: [
        _line('a', 1, status: TripCostStatus.planned),
        _line('b', 1, status: TripCostStatus.planned),
      ],
      fills: const [],
      diveCosts: const [],
      loggedDives: 0,
      defaultCurrency: 'EUR',
      titleOf: (c) => c.id == 'a' ? 'Zodiac' : 'Anchor',
    );
    expect(
      [
        for (final e in summary.entries.whereType<TripCostLineEntry>())
          e.cost.id,
      ],
      ['b', 'a'],
    );
  });
}
