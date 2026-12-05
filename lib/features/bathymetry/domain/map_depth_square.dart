import 'package:flutter_map/flutter_map.dart' show LatLngBounds;

/// One square of the map's depth layer: the bathymetry [cell] it draws from
/// and the lattice tile ([clip]) it is cut to (issue #5356).
class MapDepthSquare {
  final ({double lat, double lon}) cell;
  final LatLngBounds clip;

  const MapDepthSquare({required this.cell, required this.clip});

  @override
  bool operator ==(Object other) =>
      other is MapDepthSquare &&
      other.cell == cell &&
      other.clip.southWest == clip.southWest &&
      other.clip.northEast == clip.northEast;

  @override
  int get hashCode => Object.hash(cell, clip.southWest, clip.northEast);
}
