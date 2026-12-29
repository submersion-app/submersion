import 'dart:math' as math;
import 'dart:typed_data';

import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

/// The vertex heights of one tile's mesh, row-major from the north-west,
/// [size] x [size]; NaN where there is no data.
typedef TileHeightGrid = ({Float32List heights, int size});

/// Height of the mesh surface at ([u], [v]) in the tile (0 to 1, from the
/// north-west), or null where the mesh has no triangle.
///
/// Interpolated on the triangles `buildTileMesh` makes, not taken from the
/// nearest vertex: a cell of a coarse tile is hundreds of metres wide, so
/// the nearest vertex can lie far below the slope that is on screen.
double? heightOnGrid(TileHeightGrid grid, double u, double v) {
  final n = grid.size;
  final h = grid.heights;
  final fx = u.clamp(0.0, 1.0) * (n - 1);
  final fy = v.clamp(0.0, 1.0) * (n - 1);
  final ix = math.min(fx.floor(), n - 2);
  final iy = math.min(fy.floor(), n - 2);
  final tx = fx - ix, ty = fy - iy;
  final i0 = iy * n + ix;
  final ne = h[i0 + 1], sw = h[i0 + n];
  final double y;
  if (tx + ty <= 1) {
    final nw = h[i0];
    y = nw + (ne - nw) * tx + (sw - nw) * ty;
  } else {
    final se = h[i0 + n + 1];
    y = se + (sw - se) * (1 - tx) + (ne - se) * (1 - ty);
  }
  return y.isNaN ? null : y;
}

/// Terrain height under local point ([x], [z]) on the terrain being drawn,
/// from the finest zoom to the coarsest; null where nothing is drawn.
///
/// [drawnGrid] answers only for tiles on screen. A finer tile that is loaded
/// but still hidden behind its coarser stand-in must not count: where it
/// lies lower, the camera would sink through the terrain the diver sees.
double? drawnGroundAt({
  required LocalFrame frame,
  required double x,
  required double z,
  required int minZoom,
  required int maxZoom,
  required TileHeightGrid? Function(TileId id) drawnGrid,
}) => drawnGround(
  frame: frame,
  x: x,
  z: z,
  minZoom: minZoom,
  maxZoom: maxZoom,
  drawnGrid: drawnGrid,
)?.height;

/// The terrain of [drawnGroundAt] with the zoom it is drawn at: the higher,
/// the closer the height is to the survey.
typedef DrawnGround = ({double height, int zoom});

DrawnGround? drawnGround({
  required LocalFrame frame,
  required double x,
  required double z,
  required int minZoom,
  required int maxZoom,
  required TileHeightGrid? Function(TileId id) drawnGrid,
}) {
  for (var zoom = maxZoom; zoom >= minZoom; zoom--) {
    final (id, u, v) = frame.tileAt(x, z, zoom);
    final grid = drawnGrid(id);
    if (grid == null) continue;
    final y = heightOnGrid(grid, u, v);
    if (y != null) return (height: y, zoom: zoom);
  }
  return null;
}
