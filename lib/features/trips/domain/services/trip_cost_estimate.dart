import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/dive_centers/domain/services/dive_package_optimizer.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';

/// The planned lines an estimate adds to a trip (issue #5286): one per
/// price in the dive [mix], then one per extra price with its quantity.
/// Each line copies its price's amount, currency and notes and names the price
/// it came from, so a later change to the price list leaves it as it was.
/// [nameOf] gives a line its description, [newId] its id.
List<TripCost> plannedLinesFor({
  required String tripId,
  required String diverId,
  required String centerId,
  required DiveMix? mix,
  required Map<DiveCenterPrice, double> extras,
  required String Function(DiveCenterPrice price) nameOf,
  required DateTime now,
  required String Function(DiveCenterPrice price) newId,
}) {
  TripCost line(DiveCenterPrice price, double quantity) => TripCost(
    id: newId(price),
    tripId: tripId,
    diverId: diverId,
    diveCenterId: centerId,
    sourcePriceId: price.id,
    kind: price.kind,
    description: nameOf(price),
    quantity: quantity,
    unitAmount: price.amount,
    currency: price.currency,
    notes: price.notes,
    status: TripCostStatus.planned,
    // Only a package needs it: a single dive line covers its quantity.
    divesEach: price.kind == PriceKind.divePackage ? price.diveCount : null,
    createdAt: now,
    updatedAt: now,
  );
  return [
    for (final item in mix?.items ?? const <DiveMixItem>[])
      line(item.price, item.count.toDouble()),
    for (final MapEntry(key: price, value: quantity) in extras.entries)
      if (quantity > 0) line(price, quantity),
  ];
}

/// Pure. What an extra's quantity starts at in a cost estimate: a day's
/// rental runs the trip's [tripDays] (one day for a trip with no dates,
/// issue #5287), a fill or a per-dive fee every one of the [dives] typed,
/// anything else once.
String estimateDefaultQuantity(
  PriceUnit unit, {
  required int? tripDays,
  required int dives,
}) => switch (unit) {
  PriceUnit.perDay => '${tripDays ?? 1}',
  PriceUnit.perDive || PriceUnit.perFill when dives > 0 => '$dives',
  _ => '1',
};
