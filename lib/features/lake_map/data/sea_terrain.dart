import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart' show LatLngBounds;
import 'package:latlong2/latlong.dart';

import 'package:submersion/features/bathymetry/data/bathymetry_repository.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_resolver.dart';
import 'package:submersion/features/bathymetry/data/sources/noaa_dem_source.dart';
import 'package:submersion/features/bathymetry/data/sources/swissbathy3d_source.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_lod.dart';
import 'package:submersion/features/bathymetry/domain/depth_lattice.dart';
import 'package:submersion/features/bathymetry/domain/map_depth_square.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/data/lake_pack_source.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/terrain/look_point.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_grid.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_patches.dart';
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

/// How far from its place the camera of a sea view may travel north, east
/// and west, and how far around it the diver's other sites are shown. To
/// the south the camera has more room: the start pose of a box stands
/// south of it, and the room reaches there.
const double kSeaRoamMeters = 30000;

/// The highest the camera of a sea view may go: a lake camera's least
/// ceiling. From there a chart shows 17 km from top to bottom, within the
/// squares held around the point looked at.
const double kSeaCeilingMeters = 15000;

/// The latitude the depth lattice ends at, north and south.
const double kSeaMaxLatitude = 84;

/// Whether the lake renderer can draw the sea around [place]. Its tiles
/// and its flat frame end at the antimeridian, Web Mercator is no number
/// at the poles, and the depth lattice ends at [kSeaMaxLatitude]. A place
/// whose camera room (see [kSeaRoamMeters]) crosses any of these keeps the
/// seascape it has.
///
/// Towards the antimeridian the terrain reaches further than the camera:
/// the point looked at lies up to [kLookReachMeters] beyond the room, and
/// the lattice is searched [_latticeReachDeg] around that point. Squares
/// from across the line would be loaded where nothing draws them, in
/// place of ones on this side.
bool seaTerrainReaches(GeoPoint place) {
  final room = _boxAround(place, kSeaRoamMeters);
  final east = math.max(0.01, math.cos(place.latitude * math.pi / 180));
  final beyond =
      (kLookReachMeters / kMetersPerDegree + _latticeReachDeg) / east;
  // Each side stated as what holds, so a coordinate that is no number
  // fails.
  return room.south >= -kSeaMaxLatitude &&
      room.north <= kSeaMaxLatitude &&
      room.west - beyond >= -180 &&
      room.east + beyond <= 180;
}

/// The id of the sea terrain of [place]: the place, not its cache cell.
/// Two sites in one cell share the square but each has patches of its own.
String seaTerrainIdOf(GeoPoint place) =>
    'sea:${place.latitude.toStringAsFixed(5)},'
    '${place.longitude.toStringAsFixed(5)}';

/// The box [halfMeters] to every side of [centre].
LakeBbox _boxAround(GeoPoint centre, double halfMeters) {
  final halfLat = halfMeters / kMetersPerDegree;
  final halfLon =
      halfLat / math.max(0.01, math.cos(centre.latitude * math.pi / 180));
  return LakeBbox(
    west: centre.longitude - halfLon,
    south: centre.latitude - halfLat,
    east: centre.longitude + halfLon,
    north: centre.latitude + halfLat,
  );
}

/// How far below its roots a sea terrain can be drawn: as fine as a pack
/// lake's finest virtual level (a mesh cell of 1.6 to 3.3 m), which is
/// about what the sharpest sources resolve.
const int kSeaDetailLevels = 5;

/// The bathymetry sources whose data is finer than a base square's cells,
/// so that a patch around a place shows more than the square does: the
/// NOAA coastal DEM and swissBATHY3D. No other source gains from one.
const Set<String> kSeaSharperSources = {
  NoaaDemSource.sourceId,
  SwissBathy3dSource.sourceId,
};

/// Whether a patch from the source [sourceId] names shows more than a base
/// square does: one of [kSeaSharperSources], or the lake pack, which
/// serves finer cells for a smaller span. A place beside a pack lake but
/// past its shore tolerance has its square from the pack, and the seascape
/// gives it patches today.
bool seaSourceSharpens(String sourceId) =>
    kSeaSharperSources.contains(sourceId) ||
    sourceId.startsWith(LakePackSource.gridSourcePrefix);

/// The patches a place can have, widest first: the seascape's stages, so
/// both views read the same cache rows.
List<SeaPatchStage> seaPatchStages() => [
  for (final stage in BathymetryLodStage.values)
    if (stage != BathymetryLodStage.overview)
      SeaPatchStage(spanMeters: stage.spanMeters, maxCells: stage.maxGridDim),
];

/// Asks for the grid of [stage] around [place].
typedef SeaPatchSource =
    Future<SeaSquareAnswer> Function(GeoPoint place, SeaPatchStage stage);

/// A [SeaPatchSource] over the bathymetry repository's two calls, the ones
/// the seascape's patches use: the grid at the place's exact coordinate
/// for the stage's span and cell cap, and whether the cache then holds a
/// row for it.
///
/// Nothing is remembered here. A view asks for a stage once unless the
/// request fails outright (see `SeaPatches`), and the seascape, too,
/// resolves a provisional patch again each time it comes into use.
SeaPatchSource seaPatchLoader({
  required Future<BathymetryGrid?> Function(
    GeoPoint center,
    double spanMeters, {
    int? maxDim,
  })
  getGridForSpan,
  required Future<bool> Function(GeoPoint center, {double? spanMeters})
  hasCachedAnswer,
}) => (place, stage) async {
  final grid = await getGridForSpan(
    place,
    stage.spanMeters,
    maxDim: stage.maxCells,
  );
  return SeaSquareAnswer(
    grid,
    settled: await hasCachedAnswer(place, spanMeters: stage.spanMeters),
  );
};

/// The terrain of a place at sea, or in a lake outside the lake pack: the
/// depth grid of the place's own 8 km square, which a view opens on, and
/// the squares of the map's depth lattice around where its camera then
/// looks. Depth is measured from the water surface the grids use, so the
/// water level is 0.
///
/// Close to the place it also draws the sharper patches the seascape
/// loads, where the own square comes from a source [seaSourceSharpens]
/// names.
///
/// [load] asks for a square's grid and [loadPatch] for a patch; build them
/// with [seaSquareLoader] and [seaPatchLoader], once for the session.
/// [onSources] is told, for each view's tiles, which bathymetry sources
/// the grids it holds come from, as that changes; none once it closes.
///
/// The zoom range ends [kSeaDetailLevels] below the roots, but a tile is
/// split only where a grid has cells finer than its mesh (see
/// `SeaTerrainTiles.finerThan`): over a base square one level at most, and
/// not at all where its cells are no finer than a root's mesh; further
/// only inside a patch.
///
/// [generation] counts the times the bathymetry cache was cleared or read
/// again. It is part of the terrain's revision: a view holds the grids it
/// opened with for as long as it lives, so a scene still on screen after
/// the diver had the data read again starts a view anew on the new depths.
TerrainWorld seaTerrainOf(
  GeoPoint place, {
  required SeaSquareLoader load,
  required SeaPatchSource loadPatch,
  void Function(Object view, Set<String> sourceIds)? onSources,
  int generation = 0,
}) {
  final cell = BathymetryRepository.quantize(place);
  final centre = BathymetryRepository.cellPoint(cell);
  final rootZoom = seaRootZoomAt(centre.latitude);
  final box = _boxAround(centre, BathymetryResolver.defaultSpanMeters / 2);
  return TerrainWorld(
    id: seaTerrainIdOf(place),
    // The cache key of the own square: it names the sources' selection
    // rules, so a release that resolves a place differently starts over.
    // And the count of cache clears, so a view opened before one does too.
    revision: '${BathymetryRepository.keyFor(centre)}#$generation',
    // The room the camera has, not the terrain's extent: a view starts at
    // the place (its host gives it as the focus) and may fly a coast from
    // there. The terrain itself follows the camera.
    bounds: _boxAround(place, kSeaRoamMeters),
    ceilingM: kSeaCeilingMeters,
    waterLevelM: 0,
    rootZoom: rootZoom,
    maxZoom: rootZoom + kSeaDetailLevels,
    // A sea tile is cut from the grids at whatever zoom is asked for, so
    // there is nothing to gain from cutting one tile out of another.
    fineLevels: 0,
    openTiles: () {
      // Named before it exists: it reports itself as the view.
      late final SeaTerrainTiles tiles;
      return tiles = SeaTerrainTiles(
        home: cell,
        homeBox: box,
        rootZoom: rootZoom,
        load: load,
        lattice: seaLatticeAround,
        settle: kDepthSettleDelay,
        maxInFlight: kDepthMaxInFlight,
        place: (lat: place.latitude, lon: place.longitude),
        patchStages: seaPatchStages(),
        loadPatch: (stage) => loadPatch(place, stage),
        sharpens: seaSourceSharpens,
        onSources: onSources == null
            ? null
            : (sourceIds) => onSources(tiles, sourceIds),
      );
    },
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
  final lat = latitude.clamp(-kSeaMaxLatitude, kSeaMaxLatitude);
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
/// the last [kSeaProvisionalKept] of them, as the grid provider keeps a
/// site's for the session, and every view of the session reads them from
/// here. A failure is not remembered: the view that asked backs off and
/// asks again.
///
/// A remembered grid stands in only until there is something better. A
/// grid [held] now comes before it, and once the cache holds a row for the
/// square (a reload of the map data reached the better source) it is let
/// go and the square is read from the cache: a view opened after that
/// draws the better depths, under their own credit.
///
/// [held] gives a grid already in memory for a cell, if there is one: the
/// place's own square, which whoever chose the sea terrain has just read.
/// It is used in place of [getGrid], so opening a view asks for nothing.
///
/// [generation] counts the times the cache was cleared. When it has moved
/// on, every remembered grid is let go: the diver cleared the cache to
/// have the data read again, and its rows, which would have shown that
/// there is better, are gone with it. A request the clear overtakes (asked
/// before it, answered after) reads again: what it was given is from
/// before the clear, and remembering it would put back what was let go.
SeaSquareLoader seaSquareLoader({
  required Future<BathymetryGrid?> Function(GeoPoint center) getGrid,
  required Future<bool> Function(GeoPoint center) hasCachedAnswer,
  BathymetryGrid? Function(SeaCell cell)? held,
  int Function()? generation,
}) {
  // Insertion-ordered: the oldest goes first.
  final provisional = <SeaCell, BathymetryGrid>{};
  var remembered = generation?.call();
  return (cell) async {
    final center = BathymetryRepository.cellPoint(cell);
    while (true) {
      final now = generation?.call();
      if (now != remembered) {
        remembered = now;
        provisional.clear();
      }
      bool overtaken() => generation?.call() != now;
      final current = held?.call(cell);
      final kept = current == null ? provisional[cell] : null;
      if (kept != null) {
        final answered = await hasCachedAnswer(center);
        if (overtaken()) continue;
        // Still the best there is: no newer grid is held and the cache has
        // no answer of its own.
        if (!answered) return SeaSquareAnswer(kept, settled: false);
      }
      final grid = current ?? await getGrid(center);
      final settled = await hasCachedAnswer(center);
      if (overtaken()) continue;
      if (settled) {
        provisional.remove(cell);
      } else if (grid != null) {
        provisional[cell] = grid;
        while (provisional.length > kSeaProvisionalKept) {
          provisional.remove(provisional.keys.first);
        }
      }
      return SeaSquareAnswer(grid, settled: settled);
    }
  };
}
