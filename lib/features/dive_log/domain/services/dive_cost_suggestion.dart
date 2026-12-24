import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';

/// The centre price a dive's Cost row offers as a one-tap fill (issue
/// #5286): the cheapest single-dive price of the dive's centre. Nothing
/// when the dive already has a cost, or when it [mayBelongToPackage] (a
/// single price would then count it twice). The offer is never stored by
/// itself: only the diver's tap fills the row.
///
/// Amounts are compared only within one currency, as everywhere else: the
/// diver's [defaultCurrency] when the centre prices a single dive in it (a
/// price with no currency is in it), else the currency of the centre's
/// first single-dive price.
DiveCenterPrice? suggestedDivePrice({
  required double? currentCost,
  required List<DiveCenterPrice> centerPrices,
  required bool mayBelongToPackage,
  required String defaultCurrency,
}) {
  if (currentCost != null || mayBelongToPackage) return null;
  final home = defaultCurrency.toUpperCase();
  String code(DiveCenterPrice p) => (p.currency ?? home).toUpperCase();
  final singles = [
    for (final p in centerPrices)
      if (p.kind == PriceKind.singleDive) p,
  ];
  if (singles.isEmpty) return null;
  final currency = singles.any((p) => code(p) == home)
      ? home
      : code(singles.first);
  DiveCenterPrice? best;
  for (final p in singles) {
    if (code(p) != currency) continue;
    if (best == null || p.amount < best.amount) best = p;
  }
  return best;
}

/// Whether a dive is on one of [tripLines], or may still belong on one (issue
/// #5959): a package paid at its centre that has dives left, or that never
/// said how many it covers. Once every such package is used up, a further
/// dive was paid for some other way.
///
/// [tripLines] are those that can cover the dive: on its trip, or on the
/// larger trip that one is a side trip of.
bool mayBelongToPackage({
  required String diveId,
  required String? centerId,
  required List<TripCost> tripLines,
}) => tripLines.any(
  (line) =>
      line.diveIds.contains(diveId) ||
      (centerId != null &&
          line.diveCenterId == centerId &&
          line.isPaid &&
          line.kind == PriceKind.divePackage &&
          (line.divesCovered == 0 || line.divesLeft > 0)),
);
