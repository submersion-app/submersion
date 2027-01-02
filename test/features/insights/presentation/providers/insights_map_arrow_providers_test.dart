import 'package:submersion/features/insights/domain/map/map_arrow_records.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_arrow_providers.dart';

import 'map_diver_guard_cases.dart';

/// The Current and Wind layers' providers, over the real repository (issue
/// #6412).
void main() {
  MapArrows fixture(String diver) =>
      MapArrows(diverId: diver, bySite: const {'s': MapArrowTally(none: 1)});
  runDiverGuardCases<MapArrows>(
    'current',
    raw: mapCurrentsProvider,
    shown: mapCurrentsShownProvider,
    fixture: fixture,
    sitesOf: (data) => data.bySite.keys.toSet(),
  );
  runDiverGuardCases<MapArrows>(
    'wind',
    raw: mapWindsProvider,
    shown: mapWindsShownProvider,
    fixture: fixture,
    sitesOf: (data) => data.bySite.keys.toSet(),
  );
}
