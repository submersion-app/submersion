import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/dive_centers/domain/services/dive_center_price_sort.dart';

DiveCenterPrice _single(String center, double amount, String? currency) =>
    DiveCenterPrice(
      id: '$center-$amount',
      diveCenterId: center,
      kind: PriceKind.singleDive,
      unit: PriceUnit.perDive,
      amount: amount,
      currency: currency,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

DiveCenterPrice _package(
  String center,
  double amount,
  int? dives,
  String? currency,
) => DiveCenterPrice(
  id: '$center-pkg-$amount',
  diveCenterId: center,
  kind: PriceKind.divePackage,
  diveCount: dives,
  unit: PriceUnit.each,
  amount: amount,
  currency: currency,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

CenterListPrice _list(double perDive, String? currency) =>
    CenterListPrice(perDive: perDive, currency: currency);

void main() {
  test('the default currency first, then others by code, none last', () {
    final prices = <(String, CenterListPrice?)>[
      ('none', null),
      ('thb', _list(1500, 'THB')),
      ('eur45', _list(45, 'EUR')),
      ('aud', _list(90, 'AUD')),
      ('eur40', _list(40, 'EUR')),
    ];
    final sorted = [...prices]
      ..sort((a, b) => compareListPrices(a.$2, b.$2, defaultCurrency: 'EUR'));
    expect(sorted.map((p) => p.$1), ['eur40', 'eur45', 'aud', 'thb', 'none']);
  });

  test('a price with no currency counts as the default currency', () {
    expect(
      compareListPrices(
        _list(42, null),
        _list(45, 'EUR'),
        defaultCurrency: 'EUR',
      ),
      -1,
    );
  });

  test('the cheapest single dive of each centre, the default currency '
      'first', () {
    final picked = listPriceByCenter([
      _single('a', 50, 'EUR'),
      _single('a', 45, 'EUR'),
      _single('b', 1200, 'THB'),
      _single('b', 60, 'EUR'),
    ], defaultCurrency: 'EUR');
    expect(picked.keys, unorderedEquals(['a', 'b']));
    expect(picked['a'], const CenterListPrice(perDive: 45, currency: 'EUR'));
    expect(picked['b']!.currency, 'EUR');
  });

  test('a centre with only packages shows its cheapest per-dive rate, '
      'marked as from a package (issue #5671)', () {
    final picked = listPriceByCenter([
      _package('blue', 80, 2, 'EUR'),
      _package('blue', 700, 20, 'EUR'),
      _package('blue', 360, 10, 'EUR'),
    ], defaultCurrency: 'EUR');
    expect(
      picked['blue'],
      const CenterListPrice(perDive: 35, currency: 'EUR', fromPackage: true),
    );
  });

  test('a single-dive price wins over a cheaper package rate', () {
    final picked = listPriceByCenter([
      _package('malta', 300, 10, 'EUR'),
      _single('malta', 75, 'EUR'),
    ], defaultCurrency: 'EUR');
    expect(
      picked['malta'],
      const CenterListPrice(perDive: 75, currency: 'EUR'),
    );
  });

  test('a package with no dive count gives no price, and other kinds are '
      'ignored', () {
    final picked = listPriceByCenter([
      _package('a', 200, null, 'EUR'),
      _package('a', 200, 0, 'EUR'),
      DiveCenterPrice(
        id: 'gear',
        diveCenterId: 'b',
        kind: PriceKind.gearRental,
        unit: PriceUnit.perDay,
        amount: 15,
        currency: 'EUR',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
    ], defaultCurrency: 'EUR');
    expect(picked, isEmpty);
  });

  test('package rates in the default currency come before others', () {
    final picked = listPriceByCenter([
      _package('c', 3000, 10, 'THB'),
      _package('c', 400, 10, null),
    ], defaultCurrency: 'EUR');
    expect(
      picked['c'],
      const CenterListPrice(perDive: 40, currency: null, fromPackage: true),
    );
  });

  test('copyWith keeps what it is not given and can clear the currency', () {
    const price = CenterListPrice(perDive: 35, currency: 'EUR');
    expect(
      price.copyWith(fromPackage: true),
      const CenterListPrice(perDive: 35, currency: 'EUR', fromPackage: true),
    );
    expect(price.copyWith(currency: null).currency, isNull);
  });
}
