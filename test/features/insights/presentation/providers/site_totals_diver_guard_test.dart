import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';

import 'map_diver_guard_cases.dart';

/// The site totals and the dives off the map are shown only to the diver
/// they were read for (issue #6431): every bubble, cell and total on the
/// Insights map is drawn from them.
void main() {
  const site = SiteMapAggregate(
    siteId: 's',
    name: 'Salt Pier',
    latitude: 12,
    longitude: -68,
    values: SiteMapValues(diveCount: 1, runtimeSeconds: 0),
  );
  for (final (name, shown) in [
    ('site totals', siteMapAggregatesProvider),
    ('site totals over the whole time track', siteMapTrackAggregatesProvider),
  ]) {
    runDiverGuardCases<List<SiteMapAggregate>>(
      name,
      keyedOverride: (read) => siteMapAggregatesReadProvider.overrideWith(
        (ref, key) => read(key.diverId),
      ),
      shown: shown,
      fixture: (diver) => const [site],
      sitesOf: (data) => {for (final s in data) s.siteId},
    );
  }
  runDiverGuardCases<List<String>>(
    'dives off the map',
    keyedOverride: (read) =>
        offMapDiveIdsReadProvider.overrideWith((ref, diver) => read(diver)),
    shown: offMapDiveIdsProvider,
    fixture: (diver) => const ['d'],
    sitesOf: (data) => data.toSet(),
    add: (seed, diver, depth) =>
        seed.dive(siteId: null, diverId: diver, maxDepth: depth),
  );
}
