import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/dive_log/domain/services/dive_cost_suggestion.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';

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
        mayBelongToPackage: false,
        defaultCurrency: 'EUR',
      )?.id,
      'single45',
    );
  });

  test('offers nothing for a dive that may be in a package', () {
    expect(
      suggestedDivePrice(
        currentCost: null,
        centerPrices: prices,
        mayBelongToPackage: true,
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
        mayBelongToPackage: false,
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
        mayBelongToPackage: false,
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
        mayBelongToPackage: false,
        defaultCurrency: 'EUR',
      )?.id,
      'eur',
    );
    expect(
      suggestedDivePrice(
        currentCost: null,
        centerPrices: mixed,
        mayBelongToPackage: false,
        defaultCurrency: 'USD',
      )?.id,
      'usd',
    );
  });

  group('a dive may belong to a package', () {
    TripCost package({
      int? divesEach = 8,
      int used = 0,
      TripCostStatus status = TripCostStatus.paid,
      String center = 'c',
      PriceKind kind = PriceKind.divePackage,
    }) => TripCost(
      id: 'p$divesEach$used$center',
      tripId: 't',
      diverId: 'd',
      diveCenterId: center,
      kind: kind,
      unitAmount: 400,
      status: status,
      divesEach: divesEach,
      diveIds: [for (var i = 0; i < used; i++) 'dive$i'],
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

    bool may(List<TripCost> lines, {String dive = 'ninth'}) =>
        mayBelongToPackage(diveId: dive, centerId: 'c', tripLines: lines);

    test('while one there has dives left, or never said how many', () {
      expect(may([package(used: 7)]), isTrue);
      expect(may([package(divesEach: null)]), isTrue);
      expect(may([package(used: 8), package(divesEach: 4)]), isTrue);
    });

    test('but not once every one is used up', () {
      expect(may([package(used: 8)]), isFalse);
      expect(may([package(used: 9)]), isFalse);
    });

    test('nor for one planned, elsewhere, or no package', () {
      expect(may([package(status: TripCostStatus.planned)]), isFalse);
      expect(may([package(center: 'other')]), isFalse);
      expect(may([package(kind: PriceKind.gearRental)]), isFalse);
      expect(may(const []), isFalse);
    });

    test('and does when it is on any line', () {
      expect(may([package(used: 8, center: 'other')], dive: 'dive3'), isTrue);
    });
  });
}
