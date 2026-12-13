import 'package:submersion/core/utils/geo_math.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/nav_track/domain/entities/nav_track_point.dart';
import 'package:submersion/features/nav_track/domain/nav_track_corrector.dart';
import 'package:submersion/features/nav_track/domain/nav_track_georef.dart';

/// How far apart a GPS fix and a sample may be in time and still describe
/// the same moment.
const int kSeacraftEncFixMatchSeconds = 2;

/// How long before the recording a fix still says where the dive began.
const int kSeacraftEncPreDiveFixSeconds = 30 * 60;

/// How far the plan-based anchor may lie from that fix before the plan is
/// not trusted.
const double kSeacraftEncPlanToleranceMetres = 150;

/// Where an anchor from the console came from.
enum SeacraftEncAnchorSource { gpsFix, planOrigin }

/// A GPS fix in the same time base as the points it is matched against.
typedef SeacraftEncFix = ({int timestamp, GeoPoint position});

/// Where the dive began according to the console itself, in the frame
/// [rebaseOnActiveStart] produces, or null when the console cannot tell
/// (design spec 2026-12-09-seacraft-enc-ble-import-design.md, D4).
///
/// [points] are as recorded, not yet rebased: their north/east is the
/// console's own frame. [fixes] use the same time base as [points].
///
/// 1. Fixes taken during the recording, each within
///    [kSeacraftEncFixMatchSeconds] of a sample, give the anchor as the fix
///    minus that sample's offset from the dive's start; the median wins.
/// 2. Otherwise the plan's `$` point, the origin of the frame, moved to the
///    dive's start. When a fix was taken up to [kSeacraftEncPreDiveFixSeconds]
///    before the recording, the plan anchor must lie within
///    [kSeacraftEncPlanToleranceMetres] of the last one, or it is dropped.
({GeoPoint position, SeacraftEncAnchorSource source})? seacraftEncAnchor({
  required List<NavTrackPoint> points,
  required List<SeacraftEncFix> fixes,
  GeoPoint? planOrigin,
}) {
  if (points.isEmpty) return null;
  final start = points[NavTrackCorrector.activeRange(points).start];
  final first = points.first.timestamp;
  final last = points.last.timestamp;

  final lats = <double>[];
  final lons = <double>[];
  for (final fix in fixes) {
    if (fix.timestamp < first - kSeacraftEncFixMatchSeconds) continue;
    if (fix.timestamp > last + kSeacraftEncFixMatchSeconds) continue;
    final sample = _nearest(points, fix.timestamp);
    if ((sample.timestamp - fix.timestamp).abs() >
        kSeacraftEncFixMatchSeconds) {
      continue;
    }
    final anchor = offsetToGeoPoint(
      fix.position,
      east: start.east - sample.east,
      north: start.north - sample.north,
    );
    lats.add(anchor.latitude);
    lons.add(anchor.longitude);
  }
  if (lats.isNotEmpty) {
    return (
      position: GeoPoint(_median(lats), _medianLongitude(lons)),
      source: SeacraftEncAnchorSource.gpsFix,
    );
  }

  if (planOrigin == null) return null;
  final planAnchor = offsetToGeoPoint(
    planOrigin,
    east: start.east,
    north: start.north,
  );
  SeacraftEncFix? lastBefore;
  for (final fix in fixes) {
    if (fix.timestamp >= first) continue;
    if (fix.timestamp < first - kSeacraftEncPreDiveFixSeconds) continue;
    if (lastBefore == null || fix.timestamp >= lastBefore.timestamp) {
      lastBefore = fix;
    }
  }
  if (lastBefore != null &&
      distanceMeters(planAnchor, lastBefore.position) >
          kSeacraftEncPlanToleranceMetres) {
    return null;
  }
  return (position: planAnchor, source: SeacraftEncAnchorSource.planOrigin);
}

/// The sample closest in time to [timestamp]; [points] are in time order.
NavTrackPoint _nearest(List<NavTrackPoint> points, int timestamp) {
  var lo = 0;
  var hi = points.length - 1;
  while (lo < hi) {
    final mid = (lo + hi) ~/ 2;
    if (points[mid].timestamp < timestamp) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  if (lo > 0 &&
      (timestamp - points[lo - 1].timestamp).abs() <
          (points[lo].timestamp - timestamp).abs()) {
    return points[lo - 1];
  }
  return points[lo];
}

/// The median of [longitudes], taken around the first of them, so fixes on
/// both sides of the antimeridian (179.99 and -179.99) give a longitude
/// next to them, not one near 0. A route's fixes lie metres apart, well
/// within half the globe of each other.
double _medianLongitude(List<double> longitudes) {
  final reference = longitudes.first;
  final unwrapped = [
    for (final longitude in longitudes)
      reference + longitudeDelta(reference, longitude),
  ];
  return normalizeLongitude(_median(unwrapped));
}

double _median(List<double> values) {
  final sorted = [...values]..sort();
  final mid = sorted.length ~/ 2;
  return sorted.length.isOdd
      ? sorted[mid]
      : (sorted[mid - 1] + sorted[mid]) / 2;
}
