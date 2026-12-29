import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/insights/domain/dive_spending.dart';

SpendingSource _src(
  double amount, {
  String? currency = 'EUR',
  DateTime? date,
  String? centerId,
  String? tripId,
  String? diveId,
  bool isFillCard = false,
}) => SpendingSource(
  amount: amount,
  currency: currency,
  date: date ?? DateTime.utc(2026, 11, 3),
  centerId: centerId,
  tripId: tripId,
  diveId: diveId,
  isFillCard: isFillCard,
);

void main() {
  test('per dive divides by costed dives only', () {
    final spending = buildDiveSpending(
      sources: [_src(400, tripId: 't1', centerId: 'c1')],
      loggedDivesByTrip: const {'t1': 10},
      defaultCurrency: 'EUR',
    );
    final eur = spending.byCurrency.single;
    expect(eur.total, 400);
    expect(eur.perDive, 40);
  });

  test('a dive with its own cost on a paid trip counts once', () {
    final spending = buildDiveSpending(
      sources: [
        _src(400, tripId: 't1'),
        _src(45, tripId: 't1', diveId: 'd1'),
        _src(50, diveId: 'd2'),
      ],
      loggedDivesByTrip: const {'t1': 10},
      defaultCurrency: 'EUR',
    );
    final eur = spending.byCurrency.single;
    expect(eur.total, 495);
    expect(eur.perDive, closeTo(495 / 11, 1e-9));
  });

  test('a fill card adds to the totals and not to per dive (#6093)', () {
    final spending = buildDiveSpending(
      sources: [
        _src(400, tripId: 't1', centerId: 'c1'),
        _src(50, diveId: 'd2'),
        _src(75, centerId: 'c1', isFillCard: true),
      ],
      loggedDivesByTrip: const {'t1': 9},
      defaultCurrency: 'EUR',
    );
    final eur = spending.byCurrency.single;
    expect(eur.total, 525);
    expect(eur.perDive, 45);
    expect(eur.byYear, [(2026, 525.0)]);
    expect(eur.byCenter, [('c1', 475.0), (null, 50.0)]);
  });

  test('a fill card alone has a total and no per dive (#6093)', () {
    final spending = buildDiveSpending(
      sources: [_src(75, isFillCard: true)],
      loggedDivesByTrip: const {},
      defaultCurrency: 'EUR',
    );
    expect(spending.byCurrency.single.total, 75);
    expect(spending.byCurrency.single.perDive, isNull);
  });

  test('a side trip with money inside a paid parent counts once', () {
    final spending = buildDiveSpending(
      sources: [
        _src(400, tripId: 'parent'),
        _src(50, tripId: 'side'),
        _src(45, tripId: 'side', diveId: 'own'),
      ],
      // The parent's count already holds its side trip's 3 dives.
      loggedDivesByTrip: const {'parent': 8, 'side': 3},
      parentOfTrip: const {'side': 'parent'},
      defaultCurrency: 'EUR',
    );
    expect(spending.byCurrency.single.perDive, closeTo(495 / 8, 1e-9));
  });

  test('years bucket by date and centres rank by total', () {
    final spending = buildDiveSpending(
      sources: [
        _src(100, date: DateTime.utc(2025, 6), centerId: 'a'),
        _src(300, date: DateTime.utc(2026, 1), centerId: 'b'),
        _src(50, date: DateTime.utc(2026, 2), centerId: 'a'),
        _src(20, date: DateTime.utc(2026, 3)),
      ],
      loggedDivesByTrip: const {},
      defaultCurrency: 'EUR',
    );
    final eur = spending.byCurrency.single;
    expect(eur.byYear, [(2025, 100.0), (2026, 370.0)]);
    expect(eur.byCenter, [('b', 300.0), ('a', 150.0), (null, 20.0)]);
  });

  test('two currencies stay separate, the larger first', () {
    final spending = buildDiveSpending(
      sources: [
        _src(100),
        _src(9000, currency: 'THB'),
        _src(5, currency: null),
      ],
      loggedDivesByTrip: const {},
      defaultCurrency: 'EUR',
    );
    expect(spending.byCurrency.map((c) => (c.currency, c.total)), [
      ('THB', 9000.0),
      ('EUR', 105.0),
    ]);
  });

  test('nothing gives no currencies', () {
    expect(
      buildDiveSpending(
        sources: const [],
        loggedDivesByTrip: const {},
        defaultCurrency: 'EUR',
      ).byCurrency,
      isEmpty,
    );
  });
}
