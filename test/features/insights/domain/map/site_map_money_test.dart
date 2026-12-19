import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/insights/domain/dive_spending.dart';
import 'package:submersion/features/insights/domain/map/site_map_money.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';

SpendingSource _trip(String trip, double amount, {String? currency = 'USD'}) =>
    SpendingSource(
      amount: amount,
      currency: currency,
      date: DateTime.utc(2025),
      tripId: trip,
    );

SpendingSource _dive(String dive, double amount, {String? currency = 'USD'}) =>
    SpendingSource(
      amount: amount,
      currency: currency,
      date: DateTime.utc(2025),
      diveId: dive,
    );

SiteMapDive _d(String id, String site, [String? trip]) =>
    (diveId: id, siteId: site, tripId: trip);

void main() {
  test("a dive's own cost lands at its site", () {
    final money = siteMoneyByCurrency(
      sources: [_dive('d1', 80)],
      loggedDivesByTrip: const {},
      parentOfTrip: const {},
      dives: [_d('d1', 's1')],
      defaultCurrency: 'USD',
    );
    expect(money, {
      'USD': {'s1': const SumCount(80, 1)},
    });
  });

  test("trip money splits evenly over the trip's logged dives", () {
    // Four logged dives, one of them off the map, so not in [dives].
    final money = siteMoneyByCurrency(
      sources: [_trip('t', 400)],
      loggedDivesByTrip: const {'t': 4},
      parentOfTrip: const {},
      dives: [_d('d1', 's1', 't'), _d('d2', 's1', 't'), _d('d3', 's1', 't')],
      defaultCurrency: 'USD',
    );
    expect(money['USD']!['s1'], const SumCount(300, 3));
  });

  test('filter does not inflate shares', () {
    final money = siteMoneyByCurrency(
      sources: [_trip('t', 400)],
      loggedDivesByTrip: const {'t': 4},
      parentOfTrip: const {},
      dives: [_d('d1', 's1', 't')],
      defaultCurrency: 'USD',
    );
    expect(money['USD']!['s1'], const SumCount(100, 1));
  });

  test("a trip none of whose dives is kept lands nothing, and leaves other "
      "trips' shares alone", () {
    final money = siteMoneyByCurrency(
      sources: [_trip('t1', 200), _trip('t2', 100)],
      loggedDivesByTrip: const {'t1': 2, 't2': 2},
      parentOfTrip: const {},
      dives: [_d('d3', 's2', 't2')],
      defaultCurrency: 'USD',
    );
    expect(money, {
      'USD': {'s2': const SumCount(50, 1)},
    });
  });

  test("a side trip's dive takes shares of its own and its parent's money", () {
    // P's count holds S's dives too, as the spending report counts them.
    final money = siteMoneyByCurrency(
      sources: [_trip('P', 400), _trip('S', 50)],
      loggedDivesByTrip: const {'P': 4, 'S': 2},
      parentOfTrip: const {'S': 'P'},
      dives: [_d('d1', 's1', 'S')],
      defaultCurrency: 'USD',
    );
    expect(money['USD']!['s1'], const SumCount(125, 1));
  });

  test('a trip with no logged dives lands nothing', () {
    final money = siteMoneyByCurrency(
      sources: [_trip('t', 400)],
      loggedDivesByTrip: const {},
      parentOfTrip: const {},
      dives: [_d('d1', 's1')],
      defaultCurrency: 'USD',
    );
    expect(money, isEmpty);
  });

  test('currencies stay apart and a null currency is the default', () {
    final money = siteMoneyByCurrency(
      sources: [
        _dive('d1', 80, currency: null),
        _dive('d1', 50, currency: 'EUR'),
      ],
      loggedDivesByTrip: const {},
      parentOfTrip: const {},
      dives: [_d('d1', 's1')],
      defaultCurrency: 'USD',
    );
    expect(money.keys, unorderedEquals(['USD', 'EUR']));
    expect(money['USD']!['s1'], const SumCount(80, 1));
    expect(money['EUR']!['s1'], const SumCount(50, 1));
  });

  test('currency codes are normalized as the spending report does', () {
    final money = siteMoneyByCurrency(
      sources: [
        _dive('d1', 10, currency: 'usd'),
        _dive('d1', 20, currency: ' '),
        _dive('d1', 30, currency: null),
        _dive('d1', 40, currency: 'eur '),
      ],
      loggedDivesByTrip: const {},
      parentOfTrip: const {},
      dives: [_d('d1', 's1')],
      defaultCurrency: 'USD',
    );
    expect(money.keys, unorderedEquals(['USD', 'EUR']));
    expect(money['USD']!['s1'], const SumCount(60, 1));
    expect(money['EUR']!['s1'], const SumCount(40, 1));
  });

  test('currenciesByTotal orders largest first, ties by code', () {
    expect(
      currenciesByTotal({
        'EUR': {'s1': const SumCount(50, 1)},
        'USD': {'s1': const SumCount(80, 1), 's2': const SumCount(20, 1)},
        'AUD': {'s1': const SumCount(50, 1)},
      }),
      ['USD', 'AUD', 'EUR'],
    );
  });
}
