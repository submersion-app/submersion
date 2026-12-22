import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/dive_log/domain/services/dive_cost_suggestion.dart';

DiveCenterPrice _price(
  String id,
  PriceKind kind,
  double amount, {
  int? dives,
  String currency = 'EUR',
}) => DiveCenterPrice(
  id: id,
  diveCenterId: 'c',
  kind: kind,
  diveCount: dives,
  unit: kind.defaultUnit,
  amount: amount,
  currency: currency,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

void main() {
  final prices = [
    _price('ten', PriceKind.divePackage, 400, dives: 10),
    _price('single50', PriceKind.singleDive, 50),
    _price('single45', PriceKind.singleDive, 45),
  ];

  test('offers the cheapest single dive when the dive has no cost', () {
    expect(
      suggestedDivePrice(
        currentCost: null,
        centerPrices: prices,
        tripHasPaidPackageFromCenter: false,
        defaultCurrency: 'EUR',
      )?.id,
      'single45',
    );
  });

  test('offers nothing when the trip already paid a package there', () {
    expect(
      suggestedDivePrice(
        currentCost: null,
        centerPrices: prices,
        tripHasPaidPackageFromCenter: true,
        defaultCurrency: 'EUR',
      ),
      isNull,
    );
  });

  test('offers nothing when the dive already has a cost', () {
    expect(
      suggestedDivePrice(
        currentCost: 30,
        centerPrices: prices,
        tripHasPaidPackageFromCenter: false,
        defaultCurrency: 'EUR',
      ),
      isNull,
    );
  });

  test('offers nothing without a single-dive price', () {
    expect(
      suggestedDivePrice(
        currentCost: null,
        centerPrices: [prices.first],
        tripHasPaidPackageFromCenter: false,
        defaultCurrency: 'EUR',
      ),
      isNull,
    );
  });

  test('never compares amounts across currencies', () {
    final mixed = [
      _price('eur', PriceKind.singleDive, 45),
      _price('usd', PriceKind.singleDive, 10, currency: 'USD'),
    ];
    expect(
      suggestedDivePrice(
        currentCost: null,
        centerPrices: mixed,
        tripHasPaidPackageFromCenter: false,
        defaultCurrency: 'EUR',
      )?.id,
      'eur',
    );
    expect(
      suggestedDivePrice(
        currentCost: null,
        centerPrices: mixed,
        tripHasPaidPackageFromCenter: false,
        defaultCurrency: 'USD',
      )?.id,
      'usd',
    );
  });
}
