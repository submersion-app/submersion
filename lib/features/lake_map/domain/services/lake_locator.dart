import 'dart:math' as math;

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_outline.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

/// Finds the water body of the lake pack a point belongs to.
///
/// A dive site counts as in a lake when it lies on the water or within
/// [shoreToleranceMeters] of the shore: sites are often logged at the entry
/// point on land, a few dozen metres from the water line of the survey.
class LakeLocator {
  LakeLocator({
    required this.manifest,
    required List<LakeOutline> outlines,
    this.shoreToleranceMeters = 150,
  }) : _outlines = {
         for (final o in outlines)
           if (manifest.waterById(o.waterId) != null) o.waterId: o,
       };

  final LakePackManifest manifest;
  final double shoreToleranceMeters;
  final Map<String, LakeOutline> _outlines;

  /// The outline of [waterId], if the pack has one.
  LakeOutline? outlineOf(String waterId) => _outlines[waterId];

  /// Every outline of a water in the manifest, for drawing on a map.
  Iterable<LakeOutline> get outlines => _outlines.values;

  /// The water [point] lies in or next to, or null. With overlapping
  /// candidates (never in practice) the one containing the point wins, then
  /// the nearest shore.
  LakeWater? waterAt(GeoPoint point) {
    // Twice the tolerance as slack; a degree of longitude shrinks with the
    // latitude, so its margin is wider.
    final margin = shoreToleranceMeters / 111195 * 2;
    final cosLat = math.cos(point.latitude * math.pi / 180).abs();
    final lonMargin = cosLat < 0.01 ? 180.0 : margin / cosLat;
    LakeWater? nearest;
    var nearestDistance = double.infinity;
    for (final water in manifest.waters) {
      final outline = _outlines[water.id];
      if (outline == null) continue;
      if (!outline.bounds.contains(
        point.latitude,
        point.longitude,
        marginDegrees: margin,
        marginLonDegrees: lonMargin,
      )) {
        continue;
      }
      if (outline.contains(point)) return water;
      final d = outline.distanceToEdgeMeters(point);
      if (d <= shoreToleranceMeters && d < nearestDistance) {
        nearest = water;
        nearestDistance = d;
      }
    }
    return nearest;
  }

  /// The water whose outline crosses most of the square [halfSpanMeters]
  /// around [center], or null when none does. Only an outline that reaches
  /// the square counts (an extent can span tens of kilometres of land, as a
  /// diagonal river reach does). Of several, the one whose water covers
  /// more of the square wins, measured on a grid of points across it, then
  /// the larger overlap of the extents (two thin reaches the grid misses).
  /// For a request whose centre lies off the water: an 8 km map square that
  /// a narrow lake crosses away from its middle (issue #1511).
  LakeWater? waterNear(GeoPoint center, double halfSpanMeters) {
    final dLat = halfSpanMeters / 111195;
    final cosLat = math.cos(center.latitude * math.pi / 180).abs();
    final dLon = cosLat < 0.01 ? 180.0 : dLat / cosLat;
    final south = center.latitude - dLat, north = center.latitude + dLat;
    final west = center.longitude - dLon, east = center.longitude + dLon;
    final reaching = <(LakeWater, LakeOutline, double)>[];
    for (final water in manifest.waters) {
      final outline = _outlines[water.id];
      if (outline == null) continue;
      final b = outline.bounds;
      final width = math.min(east, b.east) - math.max(west, b.west);
      final height = math.min(north, b.north) - math.max(south, b.south);
      if (width <= 0 || height <= 0) continue;
      if (_reaches(outline, center, halfSpanMeters, south, north, west, east)) {
        reaching.add((water, outline, width * height));
      }
    }
    if (reaching.length < 2) return reaching.firstOrNull?.$1;
    // Rare (two lakes in one square), so the grid is only sampled then.
    int covered(LakeOutline outline) {
      var inside = 0;
      for (var i = 0; i < _samples; i++) {
        final lat = south + (i + 0.5) * (north - south) / _samples;
        for (var j = 0; j < _samples; j++) {
          final lon = west + (j + 0.5) * (east - west) / _samples;
          if (outline.contains(GeoPoint(lat, lon))) inside++;
        }
      }
      return inside;
    }

    (LakeWater, int, double)? best;
    for (final (water, outline, area) in reaching) {
      final score = covered(outline);
      if (best == null ||
          score > best.$2 ||
          (score == best.$2 && area > best.$3)) {
        best = (water, score, area);
      }
    }
    return best!.$1;
  }

  /// Points per side of the grid [waterNear] measures water on.
  static const _samples = 12;

  /// Whether [outline] itself reaches the box from [south] to [north] and
  /// [west] to [east] around [center]: a shore point inside the box, the
  /// centre on the water, or the shore within [halfSpanMeters] of the
  /// centre (an edge crossing the box between two points outside it).
  static bool _reaches(
    LakeOutline outline,
    GeoPoint center,
    double halfSpanMeters,
    double south,
    double north,
    double west,
    double east,
  ) {
    for (final polygon in outline.polygons) {
      for (final p in polygon.outer) {
        if (p.latitude >= south &&
            p.latitude <= north &&
            p.longitude >= west &&
            p.longitude <= east) {
          return true;
        }
      }
    }
    return outline.contains(center) ||
        outline.distanceToEdgeMeters(center) <= halfSpanMeters;
  }
}
