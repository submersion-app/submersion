import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart' show LatLngBounds;
import 'package:latlong2/latlong.dart';

import 'package:submersion/features/bathymetry/data/bathymetry_repository.dart';
import 'package:submersion/features/bathymetry/domain/map_depth_square.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

/// The map draws depth from this zoom in (issue #5356). Further out a view
/// would need more squares than the free bathymetry sources should be asked
/// for on every pan.
const double kDepthMinZoom = 12;

/// The most squares one view loads, nearest its centre first.
const int kDepthMaxSquares = 16;

/// The most squares loading at once.
const int kDepthMaxInFlight = 4;

/// The quantum every lattice step is a whole number of.
const double _quantum = BathymetryRepository.quantumDeg;

/// Half the side of the square the repository serves around a cell centre.
const double _halfSpanMeters = 4000;
const double _metersPerDegreeLat = 111320;

/// Lattice rows are 3 quanta (0.06 degrees, 6.7 km) apart: the most whole
/// quanta that fit inside an 8 km square's 0.072 degrees of latitude.
const int _latQuanta = 3;

/// Every lattice square under [visible], cut to its tile, nearest [center]
/// first and at most [maxSquares] of them; none below [kDepthMinZoom].
///
/// The lattice is fixed on the globe, so a square chosen for one view is the
/// same square in any view that overlaps it, and panning back reads the
/// cache. Each tile is centred on a quantized cell's centre (where the
/// repository centres that cell's 8 km square) and is as wide as the most
/// whole quanta that fit inside the square at that latitude, so tiles meet
/// edge to edge and always lie inside the square they are cut from.
/// Longitudes count from -180, and a tile is clamped at the antimeridian.
List<MapDepthSquare> depthSquaresForView({
  required LatLngBounds visible,
  required LatLng center,
  required double zoom,
  int maxSquares = kDepthMaxSquares,
}) {
  if (zoom < kDepthMinZoom || maxSquares <= 0) return const [];
  final squares = <MapDepthSquare>[];
  const latStep = _latQuanta * _quantum;

  // Row r's tiles span [r * latStep - 0.02, r * latStep + 0.04]: centred on
  // the cell centre r * latStep + 0.01.
  final firstRow = ((visible.south + _quantum) / latStep).floor();
  final lastRow = ((visible.north + _quantum) / latStep).floor();
  for (var row = firstRow; row <= lastRow; row++) {
    final centerLat = row * latStep + _quantum / 2;
    final south = math.max(centerLat - latStep / 2, -85.0);
    final north = math.min(centerLat + latStep / 2, 85.0);
    if (north <= south) continue;
    final lonQuanta = _lonQuantaAt(centerLat);
    final lonStep = lonQuanta * _quantum;
    for (final range in _longitudeRanges(visible)) {
      final first = ((range.west + 180 - _quantum / 2 + lonStep / 2) / lonStep)
          .floor();
      final last = ((range.east + 180 - _quantum / 2 + lonStep / 2) / lonStep)
          .floor();
      for (var col = first; col <= last; col++) {
        final centerLon = -180 + col * lonStep + _quantum / 2;
        final west = math.max(centerLon - lonStep / 2, -180.0);
        final east = math.min(centerLon + lonStep / 2, 180.0);
        if (east <= west || centerLon >= 180) continue;
        squares.add(
          MapDepthSquare(
            cell: BathymetryRepository.quantize(GeoPoint(centerLat, centerLon)),
            clip: LatLngBounds.unsafe(
              north: north,
              south: south,
              east: east,
              west: west,
            ),
          ),
        );
      }
    }
  }
  const distance = Distance();
  final byDistance = [
    for (final s in squares) (square: s, d: distance(center, s.clip.center)),
  ]..sort((a, b) => a.d.compareTo(b.d));
  return [for (final e in byDistance.take(maxSquares)) e.square];
}

/// How many quanta wide a tile is at [lat]: the most that fit inside the
/// 8 km square there, at least one.
int _lonQuantaAt(double lat) {
  final cosLat = math.cos(lat.abs().clamp(0, 85) * math.pi / 180);
  final spanDeg = 2 * _halfSpanMeters / (_metersPerDegreeLat * cosLat);
  return math.max(1, (spanDeg / _quantum + 1e-9).floor());
}

/// The view's longitudes as one or two ranges inside [-180, 180]: a view
/// across the antimeridian reports its true extent through its centre and
/// width, while its east and west clamp at 180.
List<({double west, double east})> _longitudeRanges(LatLngBounds b) {
  final half = b.longitudeWidth / 2;
  final west = b.longitudeCenter - half;
  final east = b.longitudeCenter + half;
  if (b.longitudeWidth >= 360) return const [(west: -180, east: 180)];
  return [
    if (west < -180) (west: west + 360, east: 180.0),
    if (east > 180) (west: -180.0, east: east - 360),
    (west: math.max(west, -180), east: math.min(east, 180)),
  ];
}
