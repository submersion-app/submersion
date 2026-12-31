/// Which dives count on a trip cost line, in SQL (issue #5959): one place
/// for the repository, Insights and every total, so they always agree.
///
/// A dive counts on a line while it is a logged dive of the line's own
/// diver, on the line's trip or one of its valid side trips, and the line
/// covers at least one dive. A `trip_cost_dives` row that stops counting (the
/// dive moved to another trip) is ignored but kept, so it counts again if the
/// dive comes back. `TripCost.divesCovered` is the same count in Dart.
///
/// Aliases must not be `c` or `p`, which `side_trip_sql.dart` uses.
library;

import 'package:submersion/features/trips/data/side_trip_sql.dart';

/// How many whole dives the line [cost] (a `trip_costs` alias) covers. The
/// small addend keeps 2.3 of a 10-dive package at 23, not 22.
String tripCostDivesCoveredSql(String cost) =>
    "CAST(CASE $cost.kind "
    "WHEN 'divePackage' THEN $cost.quantity * COALESCE($cost.dives_each, 0) "
    "WHEN 'singleDive' THEN $cost.quantity ELSE 0 END + 0.000001 AS INTEGER)";

/// True when the dive [dive] (a `dives` alias) counts on the line [cost],
/// given a `trip_cost_dives` row linking the two.
String countedTripCostDiveSql({required String cost, required String dive}) =>
    '(${loggedTripDiveSql(dive: dive, diver: '$cost.diver_id', trip: '$cost.trip_id')} '
    'AND ${tripCostDivesCoveredSql(cost)} >= 1)';

/// True when the dive [dive] (a `dives` alias) is a logged dive of [diver] on
/// [trip] or one of its valid side trips; both are SQL expressions.
String loggedTripDiveSql({
  required String dive,
  required String diver,
  required String trip,
}) =>
    '($dive.diver_id = $diver '
    'AND $dive.is_planned = 0 AND $dive.is_draft = 0 '
    'AND ${tripDivesScopeSql(dive, trip)})';

/// True when a paid line covers the dive [dive] (a `dives` alias): the line
/// then sets its cost, and a cost typed on the dive is not counted.
String paidLineCoversDiveSql(String dive) =>
    'EXISTS (SELECT 1 FROM trip_cost_dives tcd '
    'JOIN trip_costs tc ON tc.id = tcd.trip_cost_id '
    "WHERE tcd.dive_id = $dive.id AND tc.status = 'paid' "
    'AND ${countedTripCostDiveSql(cost: 'tc', dive: dive)})';
