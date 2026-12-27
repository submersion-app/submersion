import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart' show LatLngBounds;
import 'package:latlong2/latlong.dart';

import 'package:submersion/features/bathymetry/data/bathymetry_repository.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_resolver.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/bathymetry/domain/depth_lattice.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_grid.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_squares.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_terrain_tiles.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_world.dart';

/// The zoom of a sea terrain's root tiles: the first at which a tile is
/// never wider than a step of the depth lattice (at most 4.9 km), so a
/// tile draws on a few grids.
const int kSeaRootZoom = 13;

/// The finest zoom of a sea terrain cut from base squares: the first at
/// which a mesh cell (38 m at most) is finer than a square's 67 m cells
/// everywhere, so nothing finer would show more.
const int kSeaMaxZoom = 14;

/// The terrain of a place at sea, or in a lake outside the lake pack: the
/// depth grid of the place's own 8 km square, which a view opens on, and
/// the squares of the map's depth lattice around where its camera then
/// looks. Depth is measured from the water surface the grids use, so the
/// water level is 0.
///
/// [load] asks for a square's grid; build it with [seaSquareLoader].
TerrainWorld seaTerrainOf(
  GeoPoint place, {
  required SeaSquareLoader load,
  int maxZoom = kSeaMaxZoom,
}) {
  final cell = BathymetryRepository.quantize(place);
  final centre = BathymetryRepository.cellPoint(cell);
  const halfLat = BathymetryResolver.defaultSpanMeters / 2 / kMetersPerDegree;
  final halfLon =
      halfLat / math.max(0.01, math.cos(centre.latitude * math.pi / 180));
  final box = LakeBbox(
    west: centre.longitude - halfLon,
    south: centre.latitude - halfLat,
    east: centre.longitude + halfLon,
    north: centre.latitude + halfLat,
  );
  return TerrainWorld(
    id: 'sea:${cell.lat.toStringAsFixed(5)},${cell.lon.toStringAsFixed(5)}',
    // The cache key of the own square: it names the sources' selection
    // rules, so a release that resolves a place differently starts over.
    revision: BathymetryRepository.keyFor(centre),
    bounds: box,
    waterLevelM: 0,
    rootZoom: kSeaRootZoom,
    maxZoom: maxZoom,
    // A sea tile is cut from the grids at whatever zoom is asked for, so
    // there is nothing to gain from cutting one tile out of another.
    fineLevels: 0,
    openTiles: () => SeaTerrainTiles(
      home: cell,
      homeBox: box,
      rootZoom: kSeaRootZoom,
      load: load,
      lattice: seaLatticeAround,
      settle: kDepthSettleDelay,
      maxInFlight: kDepthMaxInFlight,
    ),
  );
}

/// How far around a looked-at point the lattice is searched, in degrees of
/// latitude: five rows either way, several times what the nearest
/// [kDepthMaxSquares] squares reach.
const double _latticeReachDeg = 0.3;

/// The squares of the map's depth lattice nearest a point, nearest first,
/// at most [kDepthMaxSquares]: the same squares the 2D depth layer draws
/// and a downloaded region pins, so both read one cache row.
List<SeaCell> seaLatticeAround(double latitude, double longitude) {
  final lat = latitude.clamp(-84.0, 84.0);
  final lon = longitude.clamp(-180.0, 180.0);
  final lonReach = _latticeReachDeg / math.cos(lat * math.pi / 180);
  return [
    for (final square in depthSquaresForView(
      visible: LatLngBounds.unsafe(
        north: lat + _latticeReachDeg,
        south: lat - _latticeReachDeg,
        east: math.min(lon + lonReach, 180),
        west: math.max(lon - lonReach, -180),
      ),
      center: LatLng(lat, lon),
      zoom: kDepthMinZoom,
    ))
      square.cell,
  ];
}

/// A [SeaSquareLoader] over the bathymetry repository's two calls.
///
/// [getGrid] gives a grid or null and never says which kind; whether the
/// cache then holds a row for the square ([hasCachedAnswer]) tells a final
/// answer from a provisional grid or a failure.
SeaSquareLoader seaSquareLoader({
  required Future<BathymetryGrid?> Function(GeoPoint center) getGrid,
  required Future<bool> Function(GeoPoint center) hasCachedAnswer,
}) => (cell) async {
  final center = BathymetryRepository.cellPoint(cell);
  final grid = await getGrid(center);
  return SeaSquareAnswer(grid, settled: await hasCachedAnswer(center));
};
