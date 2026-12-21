import 'dart:convert';
import 'dart:math' as math;

import 'package:equatable/equatable.dart';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

class LakeOutlineException implements Exception {
  const LakeOutlineException(this.detail);

  final String detail;

  @override
  String toString() => 'LakeOutlineException($detail)';
}

/// One closed area of a lake: its shore and the shores of its islands.
class LakePolygon extends Equatable {
  LakePolygon({
    required List<GeoPoint> outer,
    List<List<GeoPoint>> holes = const [],
  }) : outer = List.unmodifiable(outer),
       holes = List.unmodifiable([
         for (final h in holes) List<GeoPoint>.unmodifiable(h),
       ]);

  /// Closed ring (first point repeated last).
  final List<GeoPoint> outer;
  final List<List<GeoPoint>> holes;

  LakePolygon copyWith({List<GeoPoint>? outer, List<List<GeoPoint>>? holes}) =>
      LakePolygon(outer: outer ?? this.outer, holes: holes ?? this.holes);

  @override
  List<Object?> get props => [outer, holes];
}

/// The outline of a water body from the lake pack's outlines file: where its
/// lake bed was surveyed, so it follows the water line of the survey.
class LakeOutline extends Equatable {
  LakeOutline({
    required this.waterId,
    required this.name,
    required List<LakePolygon> polygons,
  }) : polygons = List.unmodifiable(polygons),
       bounds = _boundsOf(polygons);

  /// The water's manifest id.
  final String waterId;
  final String name;
  final List<LakePolygon> polygons;

  /// Extent of every polygon, for a cheap pre-filter.
  final LakeBbox bounds;

  /// Whether [point] lies on the water: inside a polygon, not on an island.
  bool contains(GeoPoint point) {
    if (!bounds.contains(point.latitude, point.longitude)) return false;
    for (final polygon in polygons) {
      if (_inRing(point, polygon.outer) &&
          !polygon.holes.any((hole) => _inRing(point, hole))) {
        return true;
      }
    }
    return false;
  }

  /// Distance from [point] to the nearest shore line (outer or island), in
  /// metres, on a local flat approximation (fine within a lake).
  double distanceToEdgeMeters(GeoPoint point) {
    final cosLat = math.cos(point.latitude * math.pi / 180);
    var best = double.infinity;
    for (final polygon in polygons) {
      for (final ring in [polygon.outer, ...polygon.holes]) {
        for (var i = 0; i + 1 < ring.length; i++) {
          best = math.min(
            best,
            _segmentMeters(point, ring[i], ring[i + 1], cosLat),
          );
        }
      }
    }
    return best;
  }

  LakeOutline copyWith({
    String? waterId,
    String? name,
    List<LakePolygon>? polygons,
  }) => LakeOutline(
    waterId: waterId ?? this.waterId,
    name: name ?? this.name,
    polygons: polygons ?? this.polygons,
  );

  @override
  List<Object?> get props => [waterId, name, polygons];

  /// Throws [LakeOutlineException] when [source] is not a GeoJSON
  /// FeatureCollection of lake outlines. A ring that encloses no area is
  /// left out (with its polygon when it is the outer ring, and the feature
  /// when no polygon is left) rather than failing every lake of the file.
  static List<LakeOutline> parseCollection(String source) {
    final Object? json;
    try {
      json = jsonDecode(source);
    } on FormatException catch (e) {
      throw LakeOutlineException(e.message);
    }
    if (json is! Map<String, Object?> || json['type'] != 'FeatureCollection') {
      throw const LakeOutlineException('not a FeatureCollection');
    }
    final features = json['features'];
    if (features is! List<Object?>) {
      throw const LakeOutlineException('features is not a list');
    }
    final outlines = [for (final f in features) ?_feature(f)];
    final ids = <String>{};
    for (final o in outlines) {
      if (!ids.add(o.waterId)) {
        throw LakeOutlineException('duplicate outline ${o.waterId}');
      }
    }
    return outlines;
  }
}

const _earthMetresPerDegree = 111195.0;

double _segmentMeters(GeoPoint p, GeoPoint a, GeoPoint b, double cosLat) {
  // Local metres around p: x east, y north.
  double x(GeoPoint q) =>
      (q.longitude - p.longitude) * cosLat * _earthMetresPerDegree;
  double y(GeoPoint q) => (q.latitude - p.latitude) * _earthMetresPerDegree;
  final ax = x(a), ay = y(a), bx = x(b), by = y(b);
  final dx = bx - ax, dy = by - ay;
  final len2 = dx * dx + dy * dy;
  final t = len2 == 0 ? 0.0 : ((-ax * dx - ay * dy) / len2).clamp(0.0, 1.0);
  final cx = ax + t * dx, cy = ay + t * dy;
  return math.sqrt(cx * cx + cy * cy);
}

/// Even-odd ray casting in degrees (lakes are small enough for that).
bool _inRing(GeoPoint p, List<GeoPoint> ring) {
  var inside = false;
  for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    final a = ring[i], b = ring[j];
    if ((a.latitude > p.latitude) != (b.latitude > p.latitude)) {
      final lon =
          a.longitude +
          (p.latitude - a.latitude) /
              (b.latitude - a.latitude) *
              (b.longitude - a.longitude);
      if (p.longitude < lon) inside = !inside;
    }
  }
  return inside;
}

LakeBbox _boundsOf(List<LakePolygon> polygons) {
  var w = double.infinity, s = double.infinity;
  var e = double.negativeInfinity, n = double.negativeInfinity;
  for (final polygon in polygons) {
    for (final p in polygon.outer) {
      w = math.min(w, p.longitude);
      e = math.max(e, p.longitude);
      s = math.min(s, p.latitude);
      n = math.max(n, p.latitude);
    }
  }
  return LakeBbox(west: w, south: s, east: e, north: n);
}

LakeOutline? _feature(Object? value) {
  if (value is! Map<String, Object?> || value['type'] != 'Feature') {
    throw const LakeOutlineException('feature is not a Feature');
  }
  final id = value['id'];
  if (id is! String || id.isEmpty) {
    throw const LakeOutlineException('feature without id');
  }
  final props = value['properties'];
  final name = props is Map<String, Object?> && props['name'] is String
      ? props['name']! as String
      : id;
  final geometry = value['geometry'];
  if (geometry is! Map<String, Object?>) {
    throw LakeOutlineException('$id has no geometry');
  }
  final coords = geometry['coordinates'];
  final polygons = switch (geometry['type']) {
    'Polygon' => [_polygon(coords, id)],
    'MultiPolygon' when coords is List<Object?> => [
      for (final p in coords) _polygon(p, id),
    ],
    _ => throw LakeOutlineException('$id is not a (Multi)Polygon'),
  };
  if (polygons.isEmpty) throw LakeOutlineException('$id has no polygon');
  final withArea = [for (final p in polygons) ?p];
  if (withArea.isEmpty) return null;
  return LakeOutline(waterId: id, name: name, polygons: withArea);
}

/// Null when the outer ring encloses no area; a hole that encloses none is
/// left out.
LakePolygon? _polygon(Object? value, String id) {
  if (value is! List<Object?> || value.isEmpty) {
    throw LakeOutlineException('$id: polygon is not a list of rings');
  }
  final rings = [for (final r in value) _ring(r, id)];
  if (!_enclosesArea(rings.first)) return null;
  return LakePolygon(
    outer: rings.first,
    holes: [
      for (final hole in rings.skip(1))
        if (_enclosesArea(hole)) hole,
    ],
  );
}

List<GeoPoint> _ring(Object? value, String id) {
  if (value is! List<Object?> || value.length < 4) {
    throw LakeOutlineException('$id: ring needs at least four points');
  }
  final ring = [
    for (final p in value)
      if (p is List<Object?> &&
          p.length >= 2 &&
          p[0] is num &&
          p[1] is num &&
          (p[0]! as num).abs() <= 180 &&
          (p[1]! as num).abs() <= 90)
        GeoPoint((p[1]! as num).toDouble(), (p[0]! as num).toDouble())
      else
        throw LakeOutlineException('$id: bad coordinate $p'),
  ];
  // GeoJSON rings repeat their first point; close one that does not, so the
  // shore distance includes the closing edge.
  if (ring.first != ring.last) ring.add(ring.first);
  return ring;
}

/// Whether [ring] has three distinct vertices that are not on one line. A
/// ring of one repeated point, or of points along a line, has no water
/// inside, yet its edges would still count as a shore within reach of the
/// dive sites around it.
bool _enclosesArea(List<GeoPoint> ring) {
  final a = ring.first;
  GeoPoint? b;
  for (final p in ring) {
    if (p == a) continue;
    if (b == null) {
      b = p;
      continue;
    }
    final abx = b.longitude - a.longitude, aby = b.latitude - a.latitude;
    final apx = p.longitude - a.longitude, apy = p.latitude - a.latitude;
    final cross = abx * apy - aby * apx;
    // Compared with the edge lengths, so the rounding of coordinates that
    // lie on one line does not count as a turn.
    final scale = math.sqrt((abx * abx + aby * aby) * (apx * apx + apy * apy));
    if (cross.abs() > 1e-9 * scale) return true;
  }
  return false;
}
