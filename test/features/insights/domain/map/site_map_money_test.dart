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

  group('a dive package', () {
    /// 487.20 for eight dives, five of them used.
    SpendingSource boats({
      List<String> dives = const ['a1', 'a2', 'a3', 'a4', 'a5'],
      int covered = 8,
    }) => SpendingSource(
      amount: 487.2,
      currency: 'USD',
      date: DateTime.utc(2025),
      tripId: 't',
      divesCovered: covered,
      lineDiveIds: dives,
    );

    Map<String, SumCount> land(SpendingSource s, List<SiteMapDive> dives) =>
        siteMoneyByCurrency(
          sources: [s],
          loggedDivesByTrip: const {'t': 10},
          parentOfTrip: const {},
          dives: dives,
          defaultCurrency: 'USD',
        )['USD'] ??
        const {};

    final atA = [for (var i = 1; i <= 5; i++) _d('a$i', 'A', 't')];
    final atB = [for (var i = 1; i <= 5; i++) _d('b$i', 'B', 't')];

    test('lands each share on its dive and spreads what is left', () {
      final money = land(boats(), [...atA, ...atB]);
      // 5 x 60.90, and half of the 182.70 left over ten logged dives.
      expect(money['A']!.sum, closeTo(395.85, 1e-9));
      expect(money['B']!.sum, closeTo(91.35, 1e-9));
    });

    test('with none of its dives chosen spreads as any trip money', () {
      final money = land(boats(dives: const []), [...atA, ...atB]);
      expect(money['A']!.sum, closeTo(243.6, 1e-9));
      expect(money['B']!.sum, closeTo(243.6, 1e-9));
    });

    test('with every dive used spreads nothing', () {
      final money = land(boats(covered: 5), [...atA, ...atB]);
      expect(money['A']!.sum, closeTo(487.2, 1e-9));
      expect(money.containsKey('B'), isFalse);
    });

    test('with more dives than it covers still lands its price once', () {
      final money = land(boats(covered: 4), atA);
      expect(money['A']!.sum, closeTo(487.2, 1e-9));
    });

    test("a filtered-out dive's share lands nowhere and raises no "
        'other', () {
      final money = land(boats(), atA.take(1).toList());
      expect(money['A']!.sum, closeTo(60.9 + 18.27, 1e-9));
    });
  });
}
