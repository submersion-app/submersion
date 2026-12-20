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
  /// around [center] (by the outlines' extents), or null when none does.
  /// For a request whose centre lies off the water: an 8 km map square
  /// that a narrow lake crosses away from its middle (issue #1511).
  LakeWater? waterNear(GeoPoint center, double halfSpanMeters) {
    final dLat = halfSpanMeters / 111195;
    final cosLat = math.cos(center.latitude * math.pi / 180).abs();
    final dLon = cosLat < 0.01 ? 180.0 : dLat / cosLat;
    final south = center.latitude - dLat, north = center.latitude + dLat;
    final west = center.longitude - dLon, east = center.longitude + dLon;
    LakeWater? best;
    var bestArea = 0.0;
    for (final water in manifest.waters) {
      final b = _outlines[water.id]?.bounds;
      if (b == null) continue;
      final width = math.min(east, b.east) - math.max(west, b.west);
      final height = math.min(north, b.north) - math.max(south, b.south);
      if (width <= 0 || height <= 0) continue;
      final area = width * height;
      if (area > bestArea) {
        best = water;
        bestArea = area;
      }
    }
    return best;
  }
}
