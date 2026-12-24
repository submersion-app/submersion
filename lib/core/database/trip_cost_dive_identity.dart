import 'package:uuid/uuid.dart';

/// The id of the `trip_cost_dives` row for [diveId] (issue #5959).
///
/// Derived from the dive alone, because a dive is on one cost line at most:
/// two devices that put the same dive on different lines hold one row, and
/// sync keeps the newer. The name string is frozen: changing it would fork
/// every link in a synced fleet.
String tripCostDiveId(String diveId) =>
    const Uuid().v5(Namespace.url.value, 'submersion:trip-cost-dive:$diveId');
