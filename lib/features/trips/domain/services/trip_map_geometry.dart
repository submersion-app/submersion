import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import 'package:submersion/features/trips/domain/entities/trip_map_point.dart';

/// Below this length the mean of the points' unit vectors has no direction:
/// the points cancel out (two places on opposite sides of the globe).
const double _degenerateMeanLength = 1e-9;

/// Where a trip is pinned on a world map: the centre of [points] on the
/// sphere, the normalised mean of their unit vectors (issue #5886). A plain
/// mean of longitudes would put a trip to Fiji and Samoa near Greenwich;
/// this puts it in the Pacific. Null with no points; the first point when
/// they cancel out.
LatLng? tripMapAnchor(List<TripMapPoint> points) {
  if (points.isEmpty) return null;
  var x = 0.0, y = 0.0, z = 0.0;
  for (final p in points) {
    final lat = p.latitude * math.pi / 180;
    final lon = p.longitude * math.pi / 180;
    x += math.cos(lat) * math.cos(lon);
    y += math.cos(lat) * math.sin(lon);
    z += math.sin(lat);
  }
  final length = math.sqrt(x * x + y * y + z * z);
  if (length < _degenerateMeanLength) {
    return LatLng(points.first.latitude, points.first.longitude);
  }
  final lat = math.asin(z / length) * 180 / math.pi;
  final lon = math.atan2(y, x) * 180 / math.pi;
  return LatLng(lat, lon);
}

/// The trip's itinerary stops in the order it reaches them: by date, not by
/// stored day number, which goes stale when a trip's start moves (issue
/// #2664) and collides between a larger trip and its side trips. A stop at
/// the same place as the one before it is dropped, so two days at one
/// anchorage are one point of the route.
List<TripMapPoint> tripRouteStops(List<TripMapPoint> points) {
  final stops = [
    for (final p in points)
      if (p.isStop && p.date != null) p,
  ]..sort((a, b) => a.date!.compareTo(b.date!));
  final route = <TripMapPoint>[];
  for (final stop in stops) {
    final last = route.isEmpty ? null : route.last;
    if (last != null &&
        last.latitude == stop.latitude &&
        last.longitude == stop.longitude) {
      continue;
    }
    route.add(stop);
  }
  return route;
}

/// The points a map draws a pin for: one per site, a dive there outranking
/// a wish for it, then one per stop place. Sites first, then stops, each in
/// the order first seen.
List<TripMapPoint> tripMapPinPoints(List<TripMapPoint> points) {
  final sites = <String, TripMapPoint>{};
  final stops = <(double, double), TripMapPoint>{};
  for (final p in points) {
    if (p.isStop) {
      stops.putIfAbsent((p.latitude, p.longitude), () => p);
      continue;
    }
    final key = p.siteId ?? '${p.latitude},${p.longitude}';
    final held = sites[key];
    if (held == null ||
        (held.kind == TripMapPointKind.wishedSite &&
            p.kind == TripMapPointKind.diveSite)) {
      sites[key] = p;
    }
  }
  return [...sites.values, ...stops.values];
}
