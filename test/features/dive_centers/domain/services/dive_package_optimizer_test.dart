import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/dive_centers/domain/services/dive_package_optimizer.dart';

DiveCenterPrice _price(
  String id,
  PriceKind kind,
  double amount, {
  int? dives,
  String? currency = 'EUR',
}) => DiveCenterPrice(
  id: id,
  diveCenterId: 'c',
  kind: kind,
  diveCount: dives,
  unit: kind.defaultUnit,
  amount: amount,
  currency: currency,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

Map<String, int> _counts(DiveMix mix) => {
  for (final item in mix.items) item.price.id: item.count,
};

void main() {
  final single = _price('single', PriceKind.singleDive, 45);
  final tenPack = _price('ten', PriceKind.divePackage, 400, dives: 10);

  test('12 dives take a 10-pack and two singles', () {
    final mix = cheapestDiveMix([single, tenPack], 12, currency: 'EUR')!;
    expect(mix.total, 490);
    expect(_counts(mix), {'ten': 1, 'single': 2});
    expect(mix.divesCovered, 12);
    expect(mix.currency, 'EUR');
  });

  test('overbuying allowed when cheaper', () {
    final cheapPack = _price('ten', PriceKind.divePackage, 300, dives: 10);
    final mix = cheapestDiveMix([single, cheapPack], 7, currency: 'EUR')!;
    expect(_counts(mix), {'ten': 1});
    expect(mix.total, 300);
    expect(mix.divesCovered, 10);
  });

  test('with no packages it buys singles', () {
    final mix = cheapestDiveMix([single], 5, currency: 'EUR')!;
    expect(_counts(mix), {'single': 5});
    expect(mix.total, 225);
  });

  test('mixed currencies stay apart', () {
    final thbPack = _price(
      'thb',
      PriceKind.divePackage,
      12000,
      dives: 10,
      currency: 'THB',
    );
    final mix = cheapestDiveMix([single, thbPack], 12, currency: 'EUR')!;
    expect(_counts(mix), {'single': 12});
    expect(diveMixCurrencies([single, thbPack]), ['EUR', 'THB']);
  });

  test('a null currency matches only null', () {
    final local = _price('local', PriceKind.singleDive, 30, currency: null);
    expect(_counts(cheapestDiveMix([single, local], 2, currency: null)!), {
      'local': 2,
    });
  });

  test('zero dives or no dive prices give nothing', () {
    expect(cheapestDiveMix([single], 0, currency: 'EUR'), isNull);
    final rental = _price('rent', PriceKind.gearRental, 25);
    expect(cheapestDiveMix([rental], 4, currency: 'EUR'), isNull);
    final empty = _price('empty', PriceKind.divePackage, 100, dives: 0);
    expect(cheapestDiveMix([empty], 4, currency: 'EUR'), isNull);
  });

  test('ties go to fewer dives bought', () {
    final fivePack = _price('five', PriceKind.divePackage, 180, dives: 5);
    final mix = cheapestDiveMix([single, fivePack], 4, currency: 'EUR')!;
    expect(_counts(mix), {'single': 4});
    expect(mix.total, 180);
  });

  test('singles only gives the comparison figure', () {
    expect(singlesOnlyMix([single, tenPack], 12, currency: 'EUR')!.total, 540);
    expect(singlesOnlyMix([tenPack], 12, currency: 'EUR'), isNull);
  });

  test('a long trip stays exact', () {
    final mix = cheapestDiveMix([single, tenPack], 203, currency: 'EUR')!;
    expect(_counts(mix), {'ten': 20, 'single': 3});
    expect(mix.total, 8135);
  });

  test('a count past the limit, or a package past its own, is not worked', () {
    expect(
      cheapestDiveMix([single], maxEstimateDives + 1, currency: 'EUR'),
      isNull,
    );
    expect(
      singlesOnlyMix([single], maxEstimateDives + 1, currency: 'EUR'),
      isNull,
    );
    final huge = _price(
      'huge',
      PriceKind.divePackage,
      1,
      dives: maxPackageDives + 1,
    );
    expect(_counts(cheapestDiveMix([single, huge], 3, currency: 'EUR')!), {
      'single': 3,
    });
  });
}
