import 'dart:math' as math;
import 'dart:typed_data';

import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

/// What a depth grid is to a sea terrain. Where grids overlap, a later
/// kind is preferred over an earlier one.
enum SeaGridKind {
  /// A square of the depth lattice, loaded around where the camera looks.
  lattice,

  /// The place's own square: the grid that decides whether the place has
  /// terrain at all, and the one a view opens on.
  place,

  /// A sharper grid around the place itself, loaded once the camera is
  /// close. A narrower one has a higher [SeaGrid.level].
  patch,
}

/// Quads along the edge of a tile's mesh, as the level-of-detail selector
/// builds it.
const int kSeaMeshQuads = 64;

/// The coarsest zoom at which a cell of a tile's mesh is no larger on the
/// ground than [cellMeters], at [latitude]: there the mesh has between one
/// and two vertices to a grid cell, as a pack lake has one to a pixel at
/// its finest level. One level more would double that at four times the
/// tiles, which a 1 km patch at a 2 m cell cannot afford.
int seaZoomForCells(double cellMeters, double latitude) {
  const finest = 30;
  if (cellMeters <= 0) return finest;
  final ground = 2 * kOrigin * math.cos(latitude * math.pi / 180);
  final tiles = ground / (kSeaMeshQuads * cellMeters);
  // A size or a latitude that is no number asks for nothing finer.
  if (!tiles.isFinite || tiles <= 1) return 0;
  return (math.log(tiles) / math.ln2).ceil().clamp(0, finest);
}

/// Metres to a degree of latitude, as the depth lattice counts them.
const double kMetersPerDegree = 111320;

/// A depth grid ready to be cut into terrain tiles: its depths in a typed
/// list, and the box its cells cover.
///
/// Depths are metres below the water surface, negative above it, NaN where
/// the source measured nothing.
class SeaGrid {
  SeaGrid(BathymetryGrid grid, this.kind, {this.level = 0})
    : sourceId = grid.sourceId,
      rows = grid.rows,
      cols = grid.cols,
      _south = grid.originLat,
      _west = grid.originLon,
      _cellLat = grid.cellSizeLatDeg,
      _cellLon = grid.cellSizeLonDeg,
      _depths = Float32List(grid.depthsMeters.length),
      // The origin is a cell centre, so the cells reach half a cell beyond
      // the outer centres.
      footprint = LakeBbox(
        west: grid.originLon - grid.cellSizeLonDeg / 2,
        south: grid.originLat - grid.cellSizeLatDeg / 2,
        east: grid.originLon + (grid.cols - 0.5) * grid.cellSizeLonDeg,
        north: grid.originLat + (grid.rows - 0.5) * grid.cellSizeLatDeg,
      ) {
    final depths = grid.depthsMeters;
    for (var i = 0; i < depths.length; i++) {
      _depths[i] = depths[i] ?? double.nan;
    }
  }

  final SeaGridKind kind;

  /// Tells grids of one [kind] apart where one is to win over the other: a
  /// narrower patch has the higher level.
  final int level;

  /// Where grids overlap, one of a higher rank is preferred.
  int get rank => kind.index * 8 + level;

  /// The bathymetry source the grid came from, for the credit.
  final String sourceId;
  final int rows;
  final int cols;
  final double _south;
  final double _west;
  final double _cellLat;
  final double _cellLon;
  final Float32List _depths;

  /// The box the grid's cells cover.
  final LakeBbox footprint;

  double get _middleLatitude => (footprint.south + footprint.north) / 2;

  double get _metersPerDegreeEast =>
      kMetersPerDegree * math.cos(_middleLatitude * math.pi / 180);

  /// The smaller side of a cell on the ground, metres. How closely the
  /// grid is spaced, which is not how fine its survey is: a coarse source
  /// can answer in small cells.
  late final double cellMeters = math.min(
    _cellLat * kMetersPerDegree,
    _cellLon * _metersPerDegreeEast,
  );

  /// The shorter side of [footprint] on the ground, metres.
  late final double shortSideMeters = math.min(
    (footprint.north - footprint.south) * kMetersPerDegree,
    (footprint.east - footprint.west) * _metersPerDegreeEast,
  );

  /// The finest zoom at which a tile cut from this grid shows more than
  /// the one above it (see [seaZoomForCells]).
  late final int finestZoom = seaZoomForCells(cellMeters, _middleLatitude);

  /// The depth at a point: between four measured cells it is interpolated,
  /// beside an unmeasured one it is the nearest cell's own value, which is
  /// NaN when that cell is the unmeasured one. NaN outside [footprint].
  ///
  /// The same rule the tile mesh applies to its pixels, so a hole in a
  /// source keeps its shape and is never smoothed over.
  double depthAt(double latitude, double longitude) {
    final rowF = (latitude - _south) / _cellLat;
    final colF = (longitude - _west) / _cellLon;
    if (rowF < -0.5 || rowF > rows - 0.5 || colF < -0.5 || colF > cols - 0.5) {
      return double.nan;
    }
    // In the half cell beyond the outer centres there is no second cell to
    // interpolate with: the outer cell's own value holds.
    final fr = rowF.clamp(0.0, rows - 1.0);
    final fc = colF.clamp(0.0, cols - 1.0);
    final r0 = fr.floor(), c0 = fc.floor();
    final r1 = math.min(r0 + 1, rows - 1), c1 = math.min(c0 + 1, cols - 1);
    final d00 = _depths[r0 * cols + c0];
    final d01 = _depths[r0 * cols + c1];
    final d10 = _depths[r1 * cols + c0];
    final d11 = _depths[r1 * cols + c1];
    if (d00.isNaN || d01.isNaN || d10.isNaN || d11.isNaN) {
      return _depths[fr.round() * cols + fc.round()];
    }
    final tc = fc - c0;
    final south = d00 + (d01 - d00) * tc;
    final north = d10 + (d11 - d10) * tc;
    return south + (north - south) * (fr - r0);
  }

  /// How far inside [footprint] a point lies: the distance to its nearest
  /// edge in metres, negative outside.
  double insetMeters(double latitude, double longitude) {
    final northSouth =
        math.min(latitude - footprint.south, footprint.north - latitude) *
        kMetersPerDegree;
    final eastWest =
        math.min(longitude - footprint.west, footprint.east - longitude) *
        kMetersPerDegree *
        math.cos(latitude * math.pi / 180);
    return math.min(northSouth, eastWest);
  }
}
