import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';

void main() {
  DiveCenterPrice price(PriceKind kind, double amount, {int? dives}) =>
      DiveCenterPrice(
        id: 'p',
        diveCenterId: 'c',
        kind: kind,
        diveCount: dives,
        unit: kind.defaultUnit,
        amount: amount,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

  test('a 10-dive package of 400 is 40 a dive', () {
    expect(price(PriceKind.divePackage, 400, dives: 10).perDiveAmount, 40);
    expect(price(PriceKind.singleDive, 45).perDiveAmount, 45);
  });

  test('a package with no dive count has no per-dive price', () {
    expect(price(PriceKind.divePackage, 400, dives: 0).perDiveAmount, isNull);
    expect(price(PriceKind.divePackage, 400).divesCovered, isNull);
    expect(price(PriceKind.nitrox, 8).perDiveAmount, isNull);
  });

  test('unknown stored names read as custom and each', () {
    expect(DiveCenterPrice.kindFromName('liveaboardBerth'), PriceKind.custom);
    expect(DiveCenterPrice.kindFromName(null), PriceKind.custom);
    expect(DiveCenterPrice.unitFromName('perWeek'), PriceUnit.each);
    expect(DiveCenterPrice.kindFromName('nitrox'), PriceKind.nitrox);
  });

  test('default units follow the kind', () {
    expect(PriceKind.singleDive.defaultUnit, PriceUnit.perDive);
    expect(PriceKind.divePackage.defaultUnit, PriceUnit.each);
    expect(PriceKind.gearRental.defaultUnit, PriceUnit.perDay);
    expect(PriceKind.nitrox.defaultUnit, PriceUnit.perFill);
  });

  test('copyWith clears a nullable field', () {
    final p = price(PriceKind.divePackage, 400, dives: 10);
    expect(p.copyWith(diveCount: null).diveCount, isNull);
    expect(p.copyWith(amount: 380).diveCount, 10);
  });
}
