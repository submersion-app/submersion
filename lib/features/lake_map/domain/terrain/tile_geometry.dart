import 'dart:math' as math;

import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

/// Web Mercator half world width in metres.
const double kOrigin = 20037508.342789244;

/// A Web Mercator XYZ tile address (y grows southward).
class TileId {
  const TileId(this.z, this.x, this.y);

  final int z;
  final int x;
  final int y;

  List<TileId> get children => [
    TileId(z + 1, 2 * x, 2 * y),
    TileId(z + 1, 2 * x + 1, 2 * y),
    TileId(z + 1, 2 * x, 2 * y + 1),
    TileId(z + 1, 2 * x + 1, 2 * y + 1),
  ];

  @override
  bool operator ==(Object other) =>
      other is TileId && other.z == z && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(z, x, y);

  @override
  String toString() => '$z/$x/$y';
}

double tileMercSize(int z) => 2 * kOrigin / (1 << z);

double lonToMercX(double lon) => lon * kOrigin / 180.0;

/// Web Mercator ends at about 85.0511 degrees; beyond it y is infinite.
const double kMaxLatitude = 85.0511287798066;

double latToMercY(double lat) {
  final clamped = lat.clamp(-kMaxLatitude, kMaxLatitude);
  return math.log(math.tan((90 + clamped) * math.pi / 360.0)) *
      kOrigin /
      math.pi;
}

double mercXToLon(double x) => x * 180.0 / kOrigin;

double mercYToLat(double y) =>
    (2 * math.atan(math.exp(y * math.pi / kOrigin)) - math.pi / 2) *
    180.0 /
    math.pi;

/// Whether tile [id] and [box] share any point, their edges included.
bool tileMeets(TileId id, LakeBbox box) {
  final size = tileMercSize(id.z);
  final west = -kOrigin + id.x * size;
  final north = kOrigin - id.y * size;
  return lonToMercX(box.west) <= west + size &&
      lonToMercX(box.east) >= west &&
      latToMercY(box.south) <= north &&
      latToMercY(box.north) >= north - size;
}

/// A flat local frame around a reference point: +X east, +Z north, metres on
/// the ground (Mercator metres scaled by cos(lat0), fine for one lake).
class LocalFrame {
  LocalFrame(double lon0, double lat0)
    : mercX0 = lonToMercX(lon0),
      mercY0 = latToMercY(lat0),
      scale = math.cos(lat0 * math.pi / 180.0);

  final double mercX0;
  final double mercY0;
  final double scale;

  /// Ground metres per tile edge at zoom [z].
  double tileGroundSize(int z) => tileMercSize(z) * scale;

  /// Local (x east, z north) of a tile's north-west corner.
  (double, double) tileNorthWest(TileId t) {
    final size = tileMercSize(t.z);
    final mx = -kOrigin + t.x * size;
    final my = kOrigin - t.y * size;
    return ((mx - mercX0) * scale, (my - mercY0) * scale);
  }

  /// The tile at [zoom] containing local point (x, z), plus the point's
  /// fractional position inside it (u east, v south, 0..1).
  (TileId, double, double) tileAt(double x, double z, int zoom) {
    final size = tileMercSize(zoom);
    final mx = x / scale + mercX0 + kOrigin;
    final my = kOrigin - (z / scale + mercY0);
    final fx = mx / size, fy = my / size;
    final tx = fx.floor(), ty = fy.floor();
    return (TileId(zoom, tx, ty), fx - tx, fy - ty);
  }

  /// Local (x east, z north) of a WGS84 point.
  (double, double) toLocal(double lon, double lat) =>
      ((lonToMercX(lon) - mercX0) * scale, (latToMercY(lat) - mercY0) * scale);

  /// The WGS84 longitude and latitude of a local point: [toLocal] reversed.
  (double, double) toGeo(double x, double z) {
    final mx = x / scale + mercX0, my = z / scale + mercY0;
    return (
      mx * 180 / kOrigin,
      math.atan(math.exp(my * math.pi / kOrigin)) * 360 / math.pi - 90,
    );
  }

  /// Local (x, z) of a tile's centre.
  (double, double) tileCenter(TileId t) {
    final (x, z) = tileNorthWest(t);
    final half = tileGroundSize(t.z) / 2;
    return (x + half, z - half);
  }
}

/// All tiles at [z] covering a WGS84 bounding box.
List<TileId> tilesCovering(
  double west,
  double south,
  double east,
  double north,
  int z,
) {
  final size = tileMercSize(z);
  final last = (1 << z) - 1;
  int tx(double lon) =>
      ((lonToMercX(lon) + kOrigin) / size).floor().clamp(0, last);
  int ty(double lat) =>
      ((kOrigin - latToMercY(lat)) / size).floor().clamp(0, last);
  final out = <TileId>[];
  for (var y = ty(north); y <= ty(south); y++) {
    for (var x = tx(west); x <= tx(east); x++) {
      out.add(TileId(z, x, y));
    }
  }
  return out;
}
