import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart' show LatLngBounds;
import 'package:latlong2/latlong.dart';

import 'package:submersion/features/bathymetry/data/bathymetry_repository.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_resolver.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/bathymetry/domain/depth_lattice.dart';
import 'package:submersion/features/bathymetry/domain/map_depth_square.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_grid.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_squares.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_terrain_tiles.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_world.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

/// A row of the depth lattice on the ground, metres: 0.06 degrees of
/// latitude.
const double _latticeStepMeters = 0.06 * kMetersPerDegree;

/// The zoom of a sea terrain's root tiles at [latitude]: the coarsest at
/// which a tile is no wider on the ground than a step of the depth lattice
/// (zoom 13 at the equator, where a tile is 4.9 km), so a tile draws on a
/// few grids.
///
/// A tile shrinks with the cosine of the latitude, so one zoom for the
/// whole globe would give a view in the far north several hundred roots,
/// all of them always held: more than a phone's tile budget. Chosen like
/// this a root is between 3.3 and 6.7 km wide wherever it lies.
int seaRootZoomAt(double latitude) {
  final ground = 2 * kOrigin * math.cos(latitude * math.pi / 180);
  if (ground <= _latticeStepMeters) return _coarsestRootZoom;
  final zoom = (math.log(ground / _latticeStepMeters) / math.ln2).ceil();
  return zoom.clamp(_coarsestRootZoom, 13);
}

const int _coarsestRootZoom = 8;

/// The terrain of a place at sea, or in a lake outside the lake pack: the
/// depth grid of the place's own 8 km square, which a view opens on, and
/// the squares of the map's depth lattice around where its camera then
/// looks. Depth is measured from the water surface the grids use, so the
/// water level is 0.
///
/// [load] asks for a square's grid; build it with [seaSquareLoader], once
/// for the session.
///
/// The finest zoom is one below the roots unless [maxZoom] says otherwise:
/// there a mesh cell (52 m at most) is finer than a base square's 67 m
/// cells, so nothing finer would show more.
TerrainWorld seaTerrainOf(
  GeoPoint place, {
  required SeaSquareLoader load,
  int? maxZoom,
}) {
  final cell = BathymetryRepository.quantize(place);
  final centre = BathymetryRepository.cellPoint(cell);
  final rootZoom = seaRootZoomAt(centre.latitude);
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
    rootZoom: rootZoom,
    maxZoom: maxZoom ?? rootZoom + 1,
    // A sea tile is cut from the grids at whatever zoom is asked for, so
    // there is nothing to gain from cutting one tile out of another.
    fineLevels: 0,
    openTiles: () => SeaTerrainTiles(
      home: cell,
      homeBox: box,
      rootZoom: rootZoom,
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
///
/// Near the antimeridian the squares on its far side count as well.
List<SeaCell> seaLatticeAround(double latitude, double longitude) {
  final lat = latitude.clamp(-84.0, 84.0);
  final lon = longitude.clamp(-180.0, 180.0);
  final reach = _latticeReachDeg / math.cos(lat * math.pi / 180);
  final center = LatLng(lat, lon);
  final found = <MapDepthSquare>[
    for (final (west, east) in [
      (math.max(lon - reach, -180.0), math.min(lon + reach, 180.0)),
      if (lon + reach > 180) (-180.0, lon + reach - 360),
      if (lon - reach < -180) (lon - reach + 360, 180.0),
    ])
      ...depthSquaresForView(
        visible: LatLngBounds.unsafe(
          north: lat + _latticeReachDeg,
          south: lat - _latticeReachDeg,
          east: east,
          west: west,
        ),
        center: center,
        zoom: kDepthMinZoom,
      ),
  ];
  const distance = Distance();
  final byDistance = [
    for (final square in found.toSet())
      (cell: square.cell, far: distance(center, square.clip.center)),
  ]..sort((a, b) => a.far.compareTo(b.far));
  return [for (final entry in byDistance.take(kDepthMaxSquares)) entry.cell];
}

/// How many provisional grids a [seaSquareLoader] remembers.
const int kSeaProvisionalKept = 32;

/// A [SeaSquareLoader] over the bathymetry repository's two calls. Build
/// one for the session and hand it to every sea terrain.
///
/// [getGrid] gives a grid or null and never says which kind; whether the
/// cache then holds a row for the square ([hasCachedAnswer]) tells a final
/// answer from a provisional grid or a failure.
///
/// A provisional grid (the best source failed for the moment, a lesser one
/// answered) has no row, so asking for it again would resolve it again, at
/// the very time a source is struggling. The loader therefore remembers
/// the last [kSeaProvisionalKept] of them for as long as it lives, as the
/// grid provider keeps a site's for the session, and every view of the
/// session reads them from here. A failure is not remembered: the view
/// that asked backs off and asks again.
SeaSquareLoader seaSquareLoader({
  required Future<BathymetryGrid?> Function(GeoPoint center) getGrid,
  required Future<bool> Function(GeoPoint center) hasCachedAnswer,
}) {
  // Insertion-ordered: the oldest goes first.
  final provisional = <SeaCell, BathymetryGrid>{};
  return (cell) async {
    final kept = provisional[cell];
    if (kept != null) return SeaSquareAnswer(kept, settled: false);
    final center = BathymetryRepository.cellPoint(cell);
    final grid = await getGrid(center);
    final settled = await hasCachedAnswer(center);
    if (grid != null && !settled) {
      provisional[cell] = grid;
      while (provisional.length > kSeaProvisionalKept) {
        provisional.remove(provisional.keys.first);
      }
    }
    return SeaSquareAnswer(grid, settled: settled);
  };
}
