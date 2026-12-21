import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/dive_centers/presentation/price_labels.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

TripCost _cost(String description, PriceKind kind) => TripCost(
  id: 'c',
  tripId: 't1',
  diverId: 'd1',
  kind: kind,
  description: description,
  unitAmount: 1,
  status: TripCostStatus.planned,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  test('a cost line is titled by its trimmed description', () {
    expect(
      tripCostTitle(l10n, _cost('  Boat transfer ', PriceKind.custom)),
      'Boat transfer',
    );
  });

  test('a cost line with no description is titled by its kind', () {
    expect(
      tripCostTitle(l10n, _cost('   ', PriceKind.gearRental)),
      l10n.diveCenters_prices_kind_gearRental,
    );
  });
}
