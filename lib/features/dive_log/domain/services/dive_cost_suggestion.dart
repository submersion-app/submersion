import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';

/// The centre price a dive's Cost row offers as a one-tap fill (issue
/// #5286): the cheapest single-dive price of the dive's centre. Nothing
/// when the dive already has a cost, or when its trip already paid for a
/// dive package from that centre (the dive is then most likely in the
/// package, and offering a single price would count it twice). The offer
/// is never stored by itself: only the diver's tap fills the row.
DiveCenterPrice? suggestedDivePrice({
  required double? currentCost,
  required List<DiveCenterPrice> centerPrices,
  required bool tripHasPaidPackageFromCenter,
}) {
  if (currentCost != null || tripHasPaidPackageFromCenter) return null;
  DiveCenterPrice? best;
  for (final p in centerPrices) {
    if (p.kind != PriceKind.singleDive) continue;
    if (best == null || p.amount < best.amount) best = p;
  }
  return best;
}
