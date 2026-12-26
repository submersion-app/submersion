import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

/// A part of the map around a centre, in degrees: what a view shows, or a
/// wider area kept ready around it.
///
/// Held as a centre and half its size, not as edges: across the date line
/// the west edge lies east of the east edge, and a camera moved past it can
/// report longitudes beyond 180.
class MapReach {
  const MapReach({
    required this.latitude,
    required this.longitude,
    required this.halfHeight,
    required this.halfWidth,
  });

  final double latitude;
  final double longitude;
  final double halfHeight;
  final double halfWidth;

  /// The same place, [factor] times as wide and high.
  MapReach scaled(double factor) => MapReach(
    latitude: latitude,
    longitude: longitude,
    halfHeight: halfHeight * factor,
    halfWidth: halfWidth * factor,
  );

  /// Whether any of [box] lies in it.
  bool touches(LakeBbox box) =>
      (latitude - (box.south + box.north) / 2).abs() <=
          halfHeight + (box.north - box.south) / 2 &&
      _turn(longitude, (box.west + box.east) / 2) <=
          halfWidth + (box.east - box.west) / 2;

  /// Whether all of [other] lies in it.
  bool covers(MapReach other) =>
      (latitude - other.latitude).abs() + other.halfHeight <= halfHeight &&
      _turn(longitude, other.longitude) + other.halfWidth <= halfWidth;

  /// The degrees between two longitudes, the short way round.
  static double _turn(double a, double b) => ((a - b + 180) % 360 - 180).abs();
}
