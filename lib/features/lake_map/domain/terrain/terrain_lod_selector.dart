import 'dart:math' as math;

import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

/// What the renderer knows about a tile.
enum TileState {
  /// Not loaded and not asked for yet.
  absent,

  /// Loaded and drawable.
  loaded,

  /// Loaded, but the archive has no data there: covered, nothing to draw.
  empty,
}

/// Where the pixels of a (possibly virtual) tile come from.
class TileSource {
  const TileSource(this.archiveTile, this.dz, this.fx, this.fy);

  /// The archive tile to fetch, at the pack's finest zoom or coarser.
  final TileId archiveTile;

  /// Levels below the archive tile; 0 = the tile itself, no cut.
  final int dz;

  /// Column and row of the cut inside the archive tile (0 when [dz] is 0).
  final int fx;
  final int fy;
}

/// The tiles the camera wants right now.
class LodSelection {
  const LodSelection({
    required this.load,
    required this.render,
    required this.limiting,
  });

  /// Everything to keep resident: the drawn tiles and the coarser tiles
  /// above them, which stand in while finer ones load.
  final Set<TileId> load;

  /// The tiles to draw, never overlapping.
  final List<TileId> render;

  /// The budget forced a coarser error than asked for, so a larger budget
  /// would show more.
  final bool limiting;
}

/// Picks the screen-space-error quadtree cut of one archive that the camera
/// needs, without touching any scene: the caller reports which tiles are
/// loaded, draws [LodSelection.render] and fetches the missing ones in the
/// order [missing] gives. Coarse tiles stay resident as stand-ins while finer
/// ones load. Detail follows the distance to the eye in every direction, not
/// the view frustum, so turning the camera on the spot loads nothing; memory
/// is bounded by [maxLive], not by the size of the lake.
class TerrainLodSelector {
  TerrainLodSelector({
    required this.frame,
    required this.roots,
    required this.maxZoom,
    this.resolution = 64,
    this.pixelError = 1.0,
    this.fineLevels = 2,
    this.maxLive = 500,
  }) : assert(roots.isNotEmpty, 'a terrain needs at least one root tile');

  final LocalFrame frame;
  final List<TileId> roots;

  /// The archive's finest zoom.
  final int maxZoom;

  /// Mesh quads per tile edge.
  final int resolution;

  /// Target screen-space error in pixels.
  final double pixelError;

  /// Virtual levels below [maxZoom], cut from its tiles: each halves the mesh
  /// cell, two reach one vertex per data pixel (about 0.8 m at z17), so close
  /// up the shape matches the source grid. Nothing extra is downloaded.
  final int fineLevels;

  /// Live-tile budget; the view adjusts it per device at run time.
  int maxLive;

  /// Factor on [pixelError] that keeps the wanted set within [maxLive].
  /// Without it a wide view to the horizon wants more tiles than the budget,
  /// and since coarse tiles load first the fine ones in front of the camera
  /// never would. Raising the error coarsens the distance first, because far
  /// tiles are closest to the threshold.
  double errorScale = 1.0;

  double get effectivePixelError => pixelError * errorScale;

  /// Height range (local y, metres) of a tile's terrain where it is known,
  /// from the tile itself or a loaded coarser tile above it; null measures
  /// to the water surface. Under water the bed below the camera is close,
  /// while the surface can be 150 m up: measured to the surface, near tiles
  /// were coarsened with the far ones whenever the budget raised the error.
  ({double min, double max})? Function(TileId id)? heightRange;

  /// Finest level the quadtree descends to.
  int get detailZoom => maxZoom + fineLevels;

  /// Zoom level whose tiles carry the water surface (clamped to the pack).
  int get waterZoom => math.min(14, maxZoom);

  /// The archive tile and cut that produce [id].
  TileSource sourceOf(TileId id) {
    final dz = math.max(0, id.z - maxZoom);
    if (dz == 0) return TileSource(id, 0, 0, 0);
    final mask = (1 << dz) - 1;
    return TileSource(
      TileId(maxZoom, id.x >> dz, id.y >> dz),
      dz,
      id.x & mask,
      id.y & mask,
    );
  }

  /// Computes the cut for the camera at [eye] (local metres) and steers
  /// [errorScale] towards 80 % of [maxLive]. A plain hysteresis (raise above
  /// 90 %, relax below 70 %) got stuck on a phone: the raised error itself
  /// kept the set between the two marks, so it is a proportional control.
  LodSelection select({
    required Vec3 eye,
    required double viewportHeight,
    required double fovY,
    required TileState Function(TileId) stateOf,
  }) {
    final load = <TileId>{};
    final render = <TileId>[];
    final halfViewport = viewportHeight / 2;
    final tanHalf = math.tan(fovY / 2);
    for (final root in roots) {
      _cover(root, eye, halfViewport, tanHalf, stateOf, load, render);
    }
    final fill = load.length / (maxLive * 0.8);
    var limiting = errorScale > 1.0;
    if (fill > 1.05 || (fill < 0.95 && errorScale > 1.0)) {
      final step = math.pow(fill, 0.15).toDouble().clamp(0.97, 1.08);
      errorScale = (errorScale * step).clamp(1.0, 32.0);
      limiting = errorScale > 1.0;
    }
    return LodSelection(load: load, render: render, limiting: limiting);
  }

  /// The wanted tiles that are still to fetch, coarse first, nearest first
  /// within a level.
  List<TileId> missing(
    LodSelection selection,
    Vec3 eye,
    TileState Function(TileId) stateOf,
  ) {
    final out = [
      for (final id in selection.load)
        if (stateOf(id) == TileState.absent) id,
    ];
    out.sort((a, b) {
      if (a.z != b.z) return a.z - b.z;
      return _dist(a, eye).compareTo(_dist(b, eye));
    });
    return out;
  }

  /// Whether a coarser tile covering [id] is among [render], so its own
  /// water surface already covers [id].
  bool ancestorShown(TileId id, Set<TileId> render) {
    var t = id;
    while (t.z > roots.first.z) {
      t = TileId(t.z - 1, t.x >> 1, t.y >> 1);
      if (render.contains(t)) return true;
    }
    return false;
  }

  bool _cover(
    TileId node,
    Vec3 eye,
    double halfViewport,
    double tanHalf,
    TileState Function(TileId) stateOf,
    Set<TileId> load,
    List<TileId> render,
  ) {
    load.add(node);
    final state = stateOf(node);
    if (state == TileState.empty) {
      return true; // covered, nothing to draw, no children
    }
    final live = state == TileState.loaded;
    if (!_shouldSubdivide(node, eye, halfViewport, tanHalf)) {
      if (live) {
        render.add(node);
        return true;
      }
      return false;
    }
    final childRender = <TileId>[];
    var allReady = true;
    for (final child in node.children) {
      if (!_cover(
        child,
        eye,
        halfViewport,
        tanHalf,
        stateOf,
        load,
        childRender,
      )) {
        allReady = false;
      }
    }
    if (allReady) {
      render.addAll(childRender);
      return true;
    }
    if (live) {
      render.add(node);
      return true;
    }
    render.addAll(childRender);
    return false;
  }

  bool _shouldSubdivide(
    TileId t,
    Vec3 eye,
    double halfViewport,
    double tanHalf,
  ) {
    if (t.z >= detailZoom) return false;
    final d = math.max(_dist(t, eye), 1.0);
    final geometricError = frame.tileGroundSize(t.z) / resolution;
    return geometricError * halfViewport / (d * tanHalf) > effectivePixelError;
  }

  /// Distance from the eye to the tile's footprint (closest point in XZ,
  /// height difference to the tile's terrain range, or to the water surface
  /// where that is not known).
  double _dist(TileId t, Vec3 eye) {
    final (x0, z0) = frame.tileNorthWest(t);
    final size = frame.tileGroundSize(t.z);
    final dx = eye.x < x0
        ? x0 - eye.x
        : (eye.x > x0 + size ? eye.x - x0 - size : 0.0);
    final dz = eye.z > z0
        ? eye.z - z0
        : (eye.z < z0 - size ? z0 - size - eye.z : 0.0);
    final range = heightRange?.call(t);
    final dy = range == null
        ? eye.y.abs()
        : (eye.y < range.min
              ? range.min - eye.y
              : (eye.y > range.max ? eye.y - range.max : 0.0));
    return math.sqrt(dx * dx + dy * dy + dz * dz);
  }
}

/// A point in the lake's local frame (+X east, +Y up, +Z north), metres. A
/// plain value so the selection needs no vector library.
class Vec3 {
  const Vec3(this.x, this.y, this.z);

  final double x;
  final double y;
  final double z;
}
