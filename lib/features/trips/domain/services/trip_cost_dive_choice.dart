import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost_dive.dart';

/// The dives that may go on [line], oldest first (issue #5959), from the
/// [dives] the trip [tabTripId] counts: all of them for the trip's own line,
/// and only its own trip's for a line on one of its side trips. The same
/// rule as `countedTripCostDiveSql`.
List<TripCostDive> assignableDives(
  TripCost line,
  List<TripCostDive> dives, {
  required String tabTripId,
}) => [
  for (final d in dives)
    if (line.tripId == tabTripId || d.tripId == line.tripId) d,
]..sort(_byDate);

/// The dives to offer for [line] without being asked: those at its centre
/// with no cost of their own and on no other line, oldest first, as many as
/// the line has left. A line with no centre is offered none.
List<String> suggestedPackageDives({
  required TripCost line,
  required List<TripCostDive> assignable,
  required List<TripCost> otherLines,
}) {
  final centerId = line.diveCenterId;
  if (centerId == null || line.divesLeft == 0) return const [];
  final taken = {
    ...line.diveIds,
    for (final other in otherLines) ...other.diveIds,
  };
  return [
    for (final d in assignable)
      if (d.centerId == centerId && d.cost == null && !taken.contains(d.id))
        d.id,
  ].take(line.divesLeft).toList();
}

int _byDate(TripCostDive a, TripCostDive b) {
  final byDate = a.dateTime.compareTo(b.dateTime);
  if (byDate != 0) return byDate;
  final byNumber = (a.number ?? 0).compareTo(b.number ?? 0);
  return byNumber != 0 ? byNumber : a.id.compareTo(b.id);
}
