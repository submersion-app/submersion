import 'package:submersion/features/planner/presentation/planner_navigation.dart';

/// Where the Planning hub lives.
const _planningHubPath = '/planning';

/// Planning tools that were removed, by the id their addresses carried,
/// mapped to the location that took over.
///
/// A tool had two addresses: its own page (`/planning/<id>`) and, on a wide
/// window, the hub with the tool selected (`/planning?tool=<id>`). Both
/// outlive the tool in bookmarks and browser history, so both redirect. The
/// router builds a redirect-only route for each entry's page address, and the
/// hub address goes through [retiredPlanningToolRedirect]. A new entry also
/// needs its page address in `viewOnlyOpenRoutes`, which a test checks.
const Map<String, String> kRetiredPlanningToolLocations = {
  // The Deco Calculator was removed in favour of the Dive Planner, whose
  // Quick plan covers the single-level dive (#6135).
  'deco-calculator': divePlannerLocation,
};

/// Where [uri] goes when it is the Planning hub with a removed tool selected
/// ([kRetiredPlanningToolLocations]), or null for any other address.
///
/// The hub's redirect also runs for every route beneath the hub, so only the
/// hub's own path is answered: a child that happens to carry the same query
/// (the planner itself, say) must not be sent anywhere, least of all back to
/// itself.
String? retiredPlanningToolRedirect(Uri uri) {
  if (uri.path != _planningHubPath) return null;
  return kRetiredPlanningToolLocations[uri.queryParameters['tool']];
}
