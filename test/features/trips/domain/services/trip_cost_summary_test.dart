import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost_dive.dart';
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
  PriceKind kind = PriceKind.custom,
  int? divesEach,
  List<String> dives = const [],
  String? center,
}) => TripCost(
  id: id,
  tripId: tripId,
  diverId: 'd1',
  kind: kind,
  diveCenterId: center,
  divesEach: divesEach,
  diveIds: dives,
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

TripCostDive _dive(
  String id, {
  int? number,
  double? cost,
  String? currency = 'EUR',
  String tripId = 't1',
  String? center,
}) => TripCostDive(
  id: id,
  number: number,
  dateTime: DateTime.utc(2026, 11, 3),
  tripId: tripId,
  centerId: center,
  cost: cost,
  currency: currency,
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
      dives: [
        _dive('dv', number: 413, cost: 45),
        for (var i = 0; i < 10; i++) _dive('free$i'),
      ],
      tabTripId: 't1',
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
      dives: const [],
      tabTripId: 't1',
      defaultCurrency: 'EUR',
    );
    expect(summary.totals.single.perDive, isNull);
  });

  test('a line with no currency is in the default currency', () {
    final summary = buildTripCostSummary(
      lines: [_line('x', 10, currency: null), _line('y', 5)],
      fills: const [],
      dives: [_dive('x0')],
      tabTripId: 't1',
      defaultCurrency: 'EUR',
    );
    expect(summary.totals.single.paid, 15);
  });

  test('a planned-only currency still shows, with nothing paid', () {
    final summary = buildTripCostSummary(
      lines: [_line('x', 10, status: TripCostStatus.planned, currency: 'USD')],
      fills: const [],
      dives: [_dive('x0'), _dive('x1'), _dive('x2')],
      tabTripId: 't1',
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
      dives: [_dive('x0')],
      tabTripId: 't1',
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
      dives: [_dive('dv', number: 7, cost: 45)],
      tabTripId: 't1',
      defaultCurrency: 'EUR',
    );
    expect(
      [
        for (final e in summary.entries)
          switch (e) {
            TripCostLineEntry(:final cost) => cost.description,
            TripCostFillEntry() => 'fills',
            TripCostDiveEntry() => 'dive',
            TripCostCoveredDiveEntry() => 'covered',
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
      dives: const [],
      tabTripId: 't1',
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

  group('a dive package', () {
    /// Four two-tank boat dives, five of the eight dives used.
    TripCost boats({
      TripCostStatus status = TripCostStatus.paid,
      List<String> dives = const ['a', 'b', 'c', 'd', 'e'],
      String tripId = 't1',
    }) => _line(
      'boats',
      121.8,
      quantity: 4,
      status: status,
      kind: PriceKind.divePackage,
      divesEach: 2,
      dives: dives,
      center: 'blue',
      tripId: tripId,
    );

    TripCostSummary summary(
      List<TripCost> lines,
      List<TripCostDive> dives, {
      List<TripCost> parentLines = const [],
      String? parentTripName = 'Red Sea',
      String tabTripId = 't1',
    }) => buildTripCostSummary(
      lines: lines,
      fills: const [],
      dives: dives,
      parentLines: parentLines,
      parentTripName: parentTripName,
      tabTripId: tabTripId,
      defaultCurrency: 'EUR',
    );

    final five = [
      _dive('a', number: 1, cost: 60.9),
      for (final id in ['b', 'c', 'd', 'e']) _dive(id),
    ];

    test('counts once, with the dives on it set aside', () {
      final s = summary([boats()], five);
      expect(s.totals.single.paid, closeTo(487.2, 1e-9));
      expect(s.totals.single.perDive, closeTo(97.44, 1e-9));
      expect(s.packageDivesLeft, 3);
      expect(s.entries.whereType<TripCostDiveEntry>(), isEmpty);
    });

    test('that is only planned leaves the typed cost counted', () {
      final s = summary([boats(status: TripCostStatus.planned)], five);
      expect(s.totals.single.paid, closeTo(60.9, 1e-9));
      expect(s.totals.single.planned, closeTo(487.2, 1e-9));
      expect(s.packageDivesLeft, 0);
      expect(s.entries.whereType<TripCostDiveEntry>().single.diveId, 'a');
    });

    test('leaves a dive on no line with its own cost', () {
      final s = summary([boats()], [...five, _dive('own', cost: 45)]);
      expect(s.totals.single.paid, closeTo(532.2, 1e-9));
      expect(s.entries.whereType<TripCostDiveEntry>().single.diveId, 'own');
    });

    test("on the larger trip shows on the side trip's tab without an "
        'amount', () {
      final s = summary(
        const [],
        [
          _dive('a', number: 1, cost: 60.9, tripId: 'side'),
          _dive('own', cost: 45, tripId: 'side'),
        ],
        parentLines: [boats()],
        tabTripId: 'side',
      );
      final covered = s.entries.whereType<TripCostCoveredDiveEntry>().single;
      expect((covered.diveId, covered.diveNumber), ('a', 1));
      expect(covered.line.id, 'boats');
      expect(covered.tripName, 'Red Sea');
      expect(s.totals.single.paid, 45);
      expect(s.packageDivesLeft, 0);
    });

    test('on a larger trip the diver cannot see has no trip to name', () {
      final s = summary(
        const [],
        [_dive('a', cost: 60.9, tripId: 'side')],
        parentLines: [boats()],
        parentTripName: null,
        tabTripId: 'side',
      );
      final covered = s.entries.whereType<TripCostCoveredDiveEntry>().single;
      expect(covered.tripName, isNull);
      expect(s.totals, isEmpty);
    });

    test("a planned line on the larger trip does not cover the side trip's "
        'dives', () {
      final s = summary(
        const [],
        [_dive('a', cost: 60.9, tripId: 'side')],
        parentLines: [boats(status: TripCostStatus.planned)],
        tabTripId: 'side',
      );
      expect(s.entries.whereType<TripCostCoveredDiveEntry>(), isEmpty);
      expect(s.totals.single.paid, 60.9);
    });

    test("a dive just moved to the side trip's own line is not the larger "
        "trip's", () {
      final s = summary(
        [
          boats(dives: ['a'], tripId: 'side').copyWith(id: 'mine'),
        ],
        [_dive('a', tripId: 'side')],
        parentLines: [boats()],
        tabTripId: 'side',
      );
      expect(s.entries.whereType<TripCostCoveredDiveEntry>(), isEmpty);
    });

    test('a line says how many more dives at its center could go on it', () {
      final s = summary(
        [boats(), _line('park', 20)],
        [
          ...five,
          _dive('f', center: 'blue'),
          _dive('g', center: 'blue'),
          _dive('paidBySelf', center: 'blue', cost: 30),
          _dive('elsewhere', center: 'other'),
        ],
      );
      final lines = {
        for (final e in s.entries.whereType<TripCostLineEntry>())
          e.cost.id: e.moreAtCenter,
      };
      expect(lines, {'boats': 2, 'park': 0});
    });
  });
}
