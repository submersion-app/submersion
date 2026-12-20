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
  ///
  /// [toleranceMeters] replaces [shoreToleranceMeters] for one query, for a
  /// point that may lie farther from the dive site it stands for.
  LakeWater? waterAt(GeoPoint point, {double? toleranceMeters}) {
    final tolerance = toleranceMeters ?? shoreToleranceMeters;
    // Twice the tolerance as slack; a degree of longitude shrinks with the
    // latitude, so its margin is wider.
    final margin = tolerance / 111195 * 2;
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
      if (d <= tolerance && d < nearestDistance) {
        nearest = water;
        nearestDistance = d;
      }
    }
    return nearest;
  }
}
