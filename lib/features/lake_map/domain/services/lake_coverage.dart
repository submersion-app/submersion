import 'dart:math' as math;

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

/// Where the published pack's waters lie (Swiss lakes, Woerthersee), for a
/// device that never kept a manifest. Wide enough for the release it was
/// written for; once a manifest is kept, its own extents decide.
const lakePackFallbackCoverage = [
  LakeBbox(west: 5.8, south: 45.5, east: 15.2, north: 48.0),
];

/// How far outside a water's extent a point may still be in it: beyond the
/// locator's shore tolerance and the bathymetry resolver's quantized fetch
/// centres, which can lie a cache cell away from the site.
const double lakeCoverageMarginMeters = 2500;

const _metresPerDegree = 111195.0;

/// Whether [point] may lie in or next to one of the waters whose extents
/// are [boxes]: a cheap test, without the network or the outlines, that
/// lets a point far from every lake skip the lake pack altogether.
bool mayLieInLake(GeoPoint point, Iterable<LakeBbox> boxes) {
  const margin = lakeCoverageMarginMeters / _metresPerDegree;
  final cosLat = math.cos(point.latitude * math.pi / 180).abs();
  final lonMargin = cosLat < 0.01 ? 180.0 : margin / cosLat;
  return boxes.any(
    (b) => b.contains(
      point.latitude,
      point.longitude,
      marginDegrees: margin,
      marginLonDegrees: lonMargin,
    ),
  );
}
