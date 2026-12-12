/// A dive's time of day, from sunrise and sunset at its site, for the query
/// language (issue #5623).
///
/// The Time Patterns chart buckets dives with `TimeOfDayClassifier` (issue
/// #3340). Sun times depend on the site and the date, which SQL cannot work
/// out, so a query, a rule or an agent reaches the same classifier through
/// [kDiveTimeOfDayFunction], and every caller gets the chart's answer.
library;

import 'package:submersion/features/dive_log/data/repositories/dive_times_sql.dart';
import 'package:submersion/features/insights/data/time_of_day_sql_function.dart';

export 'package:submersion/features/insights/data/time_of_day_sql_function.dart'
    show kDiveTimeOfDayFunction;

/// The tables [diveTimeOfDaySql] reads besides `dives`, for a query field's
/// change ticks: the site's coordinates and what the exit is estimated from.
const List<String> kDiveTimeOfDayTables = [
  'dive_sites',
  ...measuredRuntimeTables,
];

/// The time of day of the `dives` row aliased [dive], as the Time Patterns
/// chart reads it: its start and exit (`diveStartMillisSql`,
/// `diveExitMillisSql`) and its site's coordinates.
String diveTimeOfDaySql(String dive) =>
    '$kDiveTimeOfDayFunction('
    '${diveStartMillisSql(dive)}, '
    '${diveExitMillisSql(dive)}, '
    '(SELECT tod_s.latitude FROM dive_sites tod_s '
    'WHERE tod_s.id = $dive.site_id), '
    '(SELECT tod_s.longitude FROM dive_sites tod_s '
    'WHERE tod_s.id = $dive.site_id))';
