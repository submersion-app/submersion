import 'dart:math' as math;

import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/dive_centers/domain/services/dive_center_price_sort.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

// The words each price kind, unit and cost status brings to the screens
// (issue #5286). One exhaustive switch per phrase, so a new member does not
// compile until it has its wording.

/// The kind's name: "Single dive", "Dive package".
String priceKindName(AppLocalizations l10n, PriceKind kind) => switch (kind) {
  PriceKind.singleDive => l10n.diveCenters_prices_kind_singleDive,
  PriceKind.divePackage => l10n.diveCenters_prices_kind_divePackage,
  PriceKind.gearRental => l10n.diveCenters_prices_kind_gearRental,
  PriceKind.nitrox => l10n.diveCenters_prices_kind_nitrox,
  PriceKind.boatFee => l10n.diveCenters_prices_kind_boatFee,
  PriceKind.parkFee => l10n.diveCenters_prices_kind_parkFee,
  PriceKind.course => l10n.diveCenters_prices_kind_course,
  PriceKind.custom => l10n.diveCenters_prices_kind_custom,
};

/// What follows an amount: "per dive", "per day".
String priceUnitSuffix(AppLocalizations l10n, PriceUnit unit) => switch (unit) {
  PriceUnit.perDive => l10n.diveCenters_prices_unit_perDive,
  PriceUnit.perDay => l10n.diveCenters_prices_unit_perDay,
  PriceUnit.perFill => l10n.diveCenters_prices_unit_perFill,
  PriceUnit.each => l10n.diveCenters_prices_unit_each,
};

/// A cost line's status: "Planned", "Paid".
String tripCostStatusName(AppLocalizations l10n, TripCostStatus status) =>
    switch (status) {
      TripCostStatus.planned => l10n.trips_costs_status_planned,
      TripCostStatus.paid => l10n.trips_costs_status_paid,
    };

/// The name a price shows: the diver's own label, else the kind's name.
String priceDisplayName(AppLocalizations l10n, DiveCenterPrice price) {
  final label = price.label?.trim();
  if (label != null && label.isNotEmpty) return label;
  final dives = price.divesCovered;
  if (price.kind == PriceKind.divePackage && dives != null) {
    return l10n.diveCenters_prices_packageName(dives);
  }
  return priceKindName(l10n, price.kind);
}

/// The widest a centre's price label grows on a list tile, so a long
/// translation such as "a partir de R\$ 1.500,00 por mergulho" leaves room
/// for the centre's name and place (issue #5671).
const double kListPriceLabelMaxWidth = 160;

/// The most of a list tile's row a price label takes, so on a narrow phone
/// or list pane the centre's name and place keep most of it (issue #5671).
const double kListPriceLabelMaxShare = 0.35;

/// How wide a price label may grow on a list tile whose row is [rowWidth]
/// wide: [kListPriceLabelMaxWidth], or [kListPriceLabelMaxShare] of a row
/// too narrow for that.
double listPriceLabelMaxWidth(double rowWidth) => rowWidth.isFinite
    ? math.min(kListPriceLabelMaxWidth, rowWidth * kListPriceLabelMaxShare)
    : kListPriceLabelMaxWidth;

/// A centre's price per dive as the list shows it, in its own currency or
/// [defaultCurrency]: "€45.00 a dive", or "from €35.00 a dive" when it is a
/// package's rate (issue #5671). Null when the centre has none.
String? centerListPriceLabel(
  AppLocalizations l10n,
  CenterListPrice? price,
  String defaultCurrency,
) {
  if (price == null) return null;
  final amount = formatMoney(price.perDive, price.currency ?? defaultCurrency);
  return price.fromPackage
      ? l10n.diveCenters_prices_fromPerDive(amount)
      : l10n.diveCenters_prices_perDive(amount);
}

/// The title a cost line's row shows: its description, or the name of its
/// kind when it has none. The Costs list sorts by it too.
String tripCostTitle(AppLocalizations l10n, TripCost cost) {
  final description = cost.description.trim();
  return description.isEmpty ? priceKindName(l10n, cost.kind) : description;
}
