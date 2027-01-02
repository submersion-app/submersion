import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/features/insights/domain/map/map_ring_records.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_catalogue.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_geometry.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_layer.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_ring_providers.dart';

/// Fixtures for the layers drawn around a site (issue #6412).

const kRingHome = LatLng(12.1, -68.28);

SiteMapAggregate ringSite(
  String id, {
  LatLng at = kRingHome,
  int dives = 4,
  String? name,
}) => SiteMapAggregate(
  siteId: id,
  name: name ?? 'Site $id',
  latitude: at.latitude,
  longitude: at.longitude,
  values: SiteMapValues(diveCount: dives, runtimeSeconds: 600),
);

/// Twelve counts from [byMonth], 1 for January.
List<int> ringMonths(Map<int, int> byMonth) => [
  for (var m = 1; m <= 12; m++) byMonth[m] ?? 0,
];

/// The sites on the map and the layers that are on.
List<Object> ringOverrides({
  required List<SiteMapAggregate> sites,
  required Set<String> on,
  Map<String, List<int>>? months,
}) => [
  siteMapAggregatesProvider.overrideWith((ref) async => sites),
  enabledInsightsMapLayersProvider.overrideWith((ref) => on),
  if (months != null)
    mapSeasonsProvider.overrideWith(
      (ref) async => MapSeasons(diverId: null, bySite: months),
    ),
];

Finder get ringMarks => find.byType(SiteAnchoredMark);

/// What the mark [of] the site (or the only mark) paints, inside to
/// outside.
List<SiteMarkPart> partsOf(WidgetTester tester, [Finder? of]) {
  final paint = find.descendant(
    of: of ?? ringMarks,
    matching: find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is SiteMarkPainter,
    ),
  );
  if (paint.evaluate().isEmpty) return const [];
  return (tester.widget<CustomPaint>(paint).painter! as SiteMarkPainter).parts;
}

/// The mark of the site [id].
Finder ringMarkOf(String id) => find.byWidgetPredicate(
  (w) =>
      w is SiteAnchoredMark && w.siteIds.length == 1 && w.siteIds.single == id,
);
