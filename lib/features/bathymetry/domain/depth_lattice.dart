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

/// How long the camera must rest before a view asks for the squares of
/// where it now looks, so a pan or a fling does not fire a burst of
/// requests at the free bathymetry sources.
const Duration kDepthSettleDelay = Duration(milliseconds: 250);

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
  return _nearestFirst(_latticeSquares(visible), center, maxSquares);
}

/// The most depth squares one downloaded region keeps offline, about
/// 160 by 160 km.
const int kRegionDepthMaxSquares = 400;

/// The depth squares a region download saves: every lattice square under
/// [region], nearest its centre first, at most [kRegionDepthMaxSquares].
///
/// Only a window around the centre is walked: an ocean-sized region holds
/// millions of squares, and walking them all would stall the app. The
/// window starts [_regionWindowSquares] squares out each way and doubles
/// until it holds the cap or covers the region, so a long narrow region
/// (a coastline) is followed along its length, and the count is always the
/// one [regionDepthSquareCount] gives.
List<MapDepthSquare> depthSquaresForRegion(LatLngBounds region) {
  final center = region.center;
  final lonQuanta = _lonQuantaAt(center.latitude);
  for (var half = _regionWindowSquares; ; half *= 2) {
    final latHalf = half * _latQuanta * _quantum;
    final lonHalf = half * lonQuanta * _quantum;
    final north = math.min(region.north, center.latitude + latHalf);
    final south = math.max(region.south, center.latitude - latHalf);
    final east = math.min(region.east, center.longitude + lonHalf);
    final west = math.max(region.west, center.longitude - lonHalf);
    final covers =
        north >= region.north &&
        south <= region.south &&
        east >= region.east &&
        west <= region.west;
    final squares = _latticeSquares(
      LatLngBounds.unsafe(north: north, south: south, east: east, west: west),
    ).toList();
    if (covers || squares.length >= kRegionDepthMaxSquares) {
      return _nearestFirst(squares, center, kRegionDepthMaxSquares);
    }
  }
}

/// Squares from the centre to the edge of [depthSquaresForRegion]'s first
/// window: the 400 nearest squares fill a disc about 11 squares across its
/// radius.
const int _regionWindowSquares = 14;

/// How many depth squares a download of [region] keeps. Stops counting at
/// the cap.
int regionDepthSquareCount(LatLngBounds region) =>
    _latticeSquares(region).take(kRegionDepthMaxSquares).length;

/// Whether [region] has more squares than a download keeps, so its depth
/// covers only the middle. Stops counting at the cap.
bool regionDepthIsPartial(LatLngBounds region) =>
    _latticeSquares(region).skip(kRegionDepthMaxSquares).isNotEmpty;

List<MapDepthSquare> _nearestFirst(
  Iterable<MapDepthSquare> squares,
  LatLng center,
  int limit,
) {
  const distance = Distance();
  final byDistance = [
    for (final s in squares) (square: s, d: distance(center, s.clip.center)),
  ]..sort((a, b) => a.d.compareTo(b.d));
  return [for (final e in byDistance.take(limit)) e.square];
}

/// Every lattice square whose tile meets [bounds], row by row.
Iterable<MapDepthSquare> _latticeSquares(LatLngBounds bounds) sync* {
  const latStep = _latQuanta * _quantum;

  // Row r's tiles span [r * latStep - 0.02, r * latStep + 0.04]: centred on
  // the cell centre r * latStep + 0.01.
  final firstRow = ((bounds.south + _quantum) / latStep).floor();
  final lastRow = ((bounds.north + _quantum) / latStep).floor();
  for (var row = firstRow; row <= lastRow; row++) {
    final centerLat = row * latStep + _quantum / 2;
    final south = math.max(centerLat - latStep / 2, -85.0);
    final north = math.min(centerLat + latStep / 2, 85.0);
    if (north <= south) continue;
    final lonStep = _lonQuantaAt(centerLat) * _quantum;
    for (final range in _longitudeRanges(bounds)) {
      final first = ((range.west + 180 - _quantum / 2 + lonStep / 2) / lonStep)
          .floor();
      final last = ((range.east + 180 - _quantum / 2 + lonStep / 2) / lonStep)
          .floor();
      for (var col = first; col <= last; col++) {
        final centerLon = -180 + col * lonStep + _quantum / 2;
        final west = math.max(centerLon - lonStep / 2, -180.0);
        final east = math.min(centerLon + lonStep / 2, 180.0);
        if (east <= west || centerLon >= 180) continue;
        yield MapDepthSquare(
          cell: BathymetryRepository.quantize(GeoPoint(centerLat, centerLon)),
          clip: LatLngBounds.unsafe(
            north: north,
            south: south,
            east: east,
            west: west,
          ),
        );
      }
    }
  }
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
