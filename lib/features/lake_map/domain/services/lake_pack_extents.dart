import 'dart:convert';
import 'dart:math' as math;

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

/// Where the lake pack has waters, known without the network: the extents
/// of the last manifest read on this device, or the region of release v0
/// before any was read.
///
/// A bathymetry request outside them never waits for the pack's manifest
/// (issue #1511, PR review): without this every ocean site's request waited
/// on GitHub before the pack could decline it, and a failed wait kept the
/// site's grid from being cached.
class LakePackExtents {
  const LakePackExtents(this.boxes);

  /// One extent per water.
  final List<LakeBbox> boxes;

  /// Slack around each extent, about 2 km: a point the bathymetry cache
  /// resolves may be its cell's centre, up to about 1.3 km from the dive
  /// site, and LakePackSource takes a water within 1.5 km of it.
  static const marginDegrees = 0.02;

  /// Release v0, which the pack updates in place, holds lakes in
  /// Switzerland and Austria (the Austrian Danube among them), north-east
  /// Germany and Finland: one envelope per region. Until a manifest has
  /// been read, a point in them may be in a pack water. A water outside
  /// them is declined until then, and its first grid may come from another
  /// source and stay cached, so a region the pack adds belongs here too.
  static const releaseV0 = LakePackExtents([
    LakeBbox(west: 5.9, south: 45.8, east: 17.2, north: 48.9),
    LakeBbox(west: 11.4, south: 51.3, east: 14.7, north: 53.6),
    LakeBbox(west: 22.7, south: 59.8, east: 31.4, north: 69.7),
  ]);

  /// Whether [point] may lie in or next to a pack water.
  bool mayCover(GeoPoint point) {
    final cosLat = math.cos(point.latitude * math.pi / 180).abs();
    final lonMargin = cosLat < 0.01 ? 180.0 : marginDegrees / cosLat;
    return boxes.any(
      (b) => b.contains(
        point.latitude,
        point.longitude,
        marginDegrees: marginDegrees,
        marginLonDegrees: lonMargin,
      ),
    );
  }

  /// The extents of every water in [manifest].
  factory LakePackExtents.of(LakePackManifest manifest) => LakePackExtents(
    List.unmodifiable([for (final w in manifest.waters) w.bbox]),
  );

  /// JSON: a list of `[west, south, east, north]`.
  String encode() => jsonEncode([
    for (final b in boxes) [b.west, b.south, b.east, b.north],
  ]);

  /// Null for nothing stored or anything [encode] did not write.
  static LakePackExtents? decode(String? source) {
    if (source == null) return null;
    final Object? json;
    try {
      json = jsonDecode(source);
    } on FormatException {
      return null;
    }
    if (json is! List<Object?>) return null;
    final boxes = <LakeBbox>[];
    for (final entry in json) {
      if (entry is! List<Object?> ||
          entry.length != 4 ||
          entry.any((v) => v is! num)) {
        return null;
      }
      final [w, s, e, n] = [for (final v in entry) (v! as num).toDouble()];
      boxes.add(LakeBbox(west: w, south: s, east: e, north: n));
    }
    return LakePackExtents(List.unmodifiable(boxes));
  }
}
