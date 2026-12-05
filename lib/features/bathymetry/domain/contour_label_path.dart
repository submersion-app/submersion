import 'package:latlong2/latlong.dart';

/// One contour line on the map, in map coordinates, with the depth label
/// the map writes along it (issue #5356).
class ContourLabelPath {
  final List<LatLng> points;
  final String label;
  final bool isMajor;

  const ContourLabelPath({
    required this.points,
    required this.label,
    required this.isMajor,
  });
}
