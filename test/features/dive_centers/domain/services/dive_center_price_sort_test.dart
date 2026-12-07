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

void main() {
  test('the default currency first, then others by code, none last', () {
    final prices = <DiveCenterPrice?>[
      null,
      _single('thb', 1500, 'THB'),
      _single('eur45', 45, 'EUR'),
      _single('aud', 90, 'AUD'),
      _single('eur40', 40, 'EUR'),
    ];
    final sorted = [...prices]
      ..sort((a, b) => compareBySingleDivePrice(a, b, defaultCurrency: 'EUR'));
    expect(sorted.map((p) => p?.diveCenterId), [
      'eur40',
      'eur45',
      'aud',
      'thb',
      null,
    ]);
  });

  test('a price with no currency counts as the default currency', () {
    final local = _single('local', 42, null);
    final eur = _single('eur', 45, 'EUR');
    expect(compareBySingleDivePrice(local, eur, defaultCurrency: 'EUR'), -1);
  });

  test(
    'the cheapest single dive of each centre, the default currency first',
    () {
      final picked = cheapestSingleDiveByCenter([
        _single('a', 50, 'EUR'),
        _single('a', 45, 'EUR'),
        _single('b', 1200, 'THB'),
        _single('b', 60, 'EUR'),
        DiveCenterPrice(
          id: 'pkg',
          diveCenterId: 'c',
          kind: PriceKind.divePackage,
          diveCount: 10,
          unit: PriceUnit.each,
          amount: 300,
          currency: 'EUR',
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        ),
      ], defaultCurrency: 'EUR');
      expect(picked.keys, unorderedEquals(['a', 'b']));
      expect(picked['a']!.amount, 45);
      expect(picked['b']!.currency, 'EUR');
    },
  );
}
