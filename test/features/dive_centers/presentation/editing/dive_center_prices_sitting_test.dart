import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_prices_sitting.dart';

DiveCenterPrice _p(String id, {String? currency = 'EUR'}) => DiveCenterPrice(
  id: id,
  diveCenterId: 'c',
  kind: PriceKind.singleDive,
  unit: PriceUnit.perDive,
  amount: 45,
  currency: currency,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

void main() {
  test('an edit replaces in place, a new price goes last, a removal goes', () {
    final list = [_p('a'), _p('b')];
    final edited = _p('a').copyWith(amount: 50);
    expect(
      pricesAfter(list, (price: edited, removed: false)).map((p) => p.amount),
      [50, 45],
    );
    expect(
      pricesAfter(list, (price: _p('c'), removed: false)).map((p) => p.id),
      ['a', 'b', 'c'],
    );
    expect(
      pricesAfter(list, (price: _p('a'), removed: true)).map((p) => p.id),
      ['b'],
    );
  });

  test('reorder moves a price to its final place', () {
    final list = [_p('a'), _p('b'), _p('c')];
    expect(pricesReordered(list, 0, 2).map((p) => p.id), ['b', 'c', 'a']);
    expect(pricesReordered(list, 2, 0).map((p) => p.id), ['c', 'a', 'b']);
  });

  test('a new price starts in the last price currency, else the default', () {
    expect(newPriceCurrency([_p('a', currency: 'EGP'), _p('b')], 'USD'), 'EUR');
    expect(newPriceCurrency([_p('a', currency: null)], 'USD'), 'USD');
    expect(newPriceCurrency(const [], 'USD'), 'USD');
  });
}
