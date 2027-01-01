import 'dart:math' as math;

import 'package:collection/collection.dart';

import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

/// What the renderer knows about a tile.
enum TileState {
  /// Not loaded and not asked for yet.
  absent,

  /// Loaded and drawable.
  loaded,

  /// Loaded, but the archive has no data there: covered, nothing to draw.
  empty,

  /// Loaded with data too thin for a single triangle at this level: never
  /// drawn and no stand-in for its children, which may be able to draw it.
  thin,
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

/// Pixels along the edge of the map picture a tile drapes: a map tile.
const int kMapPicturePixels = 256;

/// How many times its size a map picture may be drawn before its tile is
/// split for it. At 1 a camera near the ground wants four times the tiles
/// (about 1,650 against 410 in a view 1,300 pixels high), more than a
/// phone's budget, and each is a map tile to fetch; right in front of the
/// camera both end at the terrain's finest zoom anyway.
const double kMapPictureStretch = 2;

/// Picks the screen-space-error quadtree cut of one archive that the camera
/// needs, without touching any scene: the caller reports which tiles are
/// loaded, draws [LodSelection.render] and fetches the missing ones in the
/// order [missing] gives. Coarse tiles stay resident as stand-ins while finer
/// ones load. Detail follows the distance to the eye in every direction, not
/// the view frustum, so turning the camera on the spot loads nothing; memory
/// is bounded by [maxLive], not by the size of the lake.
class TerrainLodSelector {
  /// Throws an [ArgumentError] for [roots] that cannot be drawn (see the
  /// setter), in every build mode.
  TerrainLodSelector({
    required this.frame,
    required List<TileId> roots,
    required this.maxZoom,
    this.resolution = 64,
    this.pixelError = 1.0,
    this.fineLevels = 2,
    this.maxLive = 500,
  }) {
    this.roots = roots;
  }

  final LocalFrame frame;

  /// The coarsest tiles, always held. A terrain whose data arrives while it
  /// is on screen sets them anew between selections; the tiles under a root
  /// that went are then no longer wanted. Never empty, and all at one zoom:
  /// the selection walks down from that zoom.
  List<TileId> get roots => _roots;
  late List<TileId> _roots;
  set roots(List<TileId> value) {
    if (identical(value, _rootsGiven)) return;
    if (value.isEmpty) {
      throw ArgumentError.value(value, 'roots', 'a terrain needs a root tile');
    }
    if (value.any((id) => id.z != value.first.z)) {
      throw ArgumentError.value(value, 'roots', 'roots of more than one zoom');
    }
    _rootsGiven = value;
    _roots = List.unmodifiable(value);
  }

  /// The list last given, so that handing the same one over every frame
  /// costs nothing.
  List<TileId>? _rootsGiven;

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

  /// Finest level the quadtree descends to.
  int get detailZoom => maxZoom + fineLevels;

  /// Zoom level whose tiles carry the water surface (clamped to the pack).
  int get waterZoom => 14.clamp(roots.first.z, maxZoom);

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

  /// Computes the cut for the camera at [eye] (local metres), never more
  /// than [maxLive] tiles (unless the roots alone are more), and steers
  /// [errorScale] towards 80 % of [maxLive]. A plain hysteresis (raise above
  /// 90 %, relax below 70 %) got stuck on a phone: the raised error itself
  /// kept the set between the two marks, so it is a proportional control.
  /// The control only takes effect from the next call; the cap holds in this
  /// one, so a renderer never fetches or keeps more than its budget.
  ///
  /// [heightsOf] gives a loaded tile's height range in the frame's units
  /// (the mesh's minY and maxY); see [TileHeights].
  ///
  /// A tile [refines] answers false for has nothing finer to show in its
  /// terrain. Null splits wherever the error asks.
  ///
  /// Such a tile is still split for the map picture on it where [drapes]
  /// answers true (its children drape finer pictures), but only once it is
  /// drawn [kMapPictureStretch] times as wide as the picture: a picture
  /// needs far fewer tiles to look sharp than the shape of the ground does.
  /// Without [drapes] it is never split.
  LodSelection select({
    required Vec3 eye,
    required double viewportHeight,
    required double fovY,
    required TileState Function(TileId) stateOf,
    TileHeights? Function(TileId)? heightsOf,
    bool Function(TileId id)? refines,
    bool Function(TileId id)? drapes,
  }) {
    final halfViewport = viewportHeight / 2;
    final tanHalf = math.tan(fovY / 2);
    final (:load, :split, :capped) = _refine(
      eye,
      halfViewport,
      tanHalf,
      stateOf,
      heightsOf,
      refines,
      drapes,
    );
    final render = <TileId>[];
    for (final root in roots) {
      _draw(root, split, stateOf, render);
    }
    final fill = load.length / (maxLive * 0.8);
    var limiting = errorScale > 1.0;
    if (fill > 1.05 || (fill < 0.95 && errorScale > 1.0)) {
      final step = math.pow(fill, 0.15).toDouble().clamp(0.97, 1.08);
      errorScale = (errorScale * step).clamp(1.0, 32.0);
      limiting = errorScale > 1.0;
    }
    return LodSelection(
      load: load,
      render: render,
      limiting: limiting || capped,
    );
  }

  /// The wanted tiles that are still to fetch, coarse first, nearest first
  /// within a level.
  List<TileId> missing(
    LodSelection selection,
    Vec3 eye,
    TileState Function(TileId) stateOf, {
    TileHeights? Function(TileId)? heightsOf,
  }) {
    final out = [
      for (final id in selection.load)
        if (stateOf(id) == TileState.absent) id,
    ];
    out.sort((a, b) {
      if (a.z != b.z) return a.z - b.z;
      return _dist(a, eye, heightsOf).compareTo(_dist(b, eye, heightsOf));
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

  /// The tiles to keep and the ones to split, within [maxLive]: a tile is
  /// split while its screen error exceeds the target (a looser one for a
  /// tile split for its picture alone, see [select]), the largest error
  /// first, and only while its four children still fit. With a tight budget
  /// the detail goes where the error is largest (in front of the camera,
  /// not at the horizon); [capped] says the budget stopped a wanted split.
  ({Set<TileId> load, Set<TileId> split, bool capped}) _refine(
    Vec3 eye,
    double halfViewport,
    double tanHalf,
    TileState Function(TileId) stateOf,
    TileHeights? Function(TileId)? heightsOf,
    bool Function(TileId id)? refines,
    bool Function(TileId id)? drapes,
  ) {
    // The error at which a tile's picture is stretched as far as it may
    // be: the error is a mesh cell's width on screen, and a tile has
    // [resolution] of them.
    final pictureError =
        effectivePixelError *
        kMapPicturePixels *
        kMapPictureStretch /
        resolution;
    final load = <TileId>{...roots};
    final split = <TileId>{};
    final queue = HeapPriorityQueue<(TileId, double)>(
      (a, b) => b.$2.compareTo(a.$2),
    );
    void consider(TileId tile) {
      // An empty tile is covered: nothing to draw, no children.
      if (stateOf(tile) == TileState.empty) return;
      final shaped = refines == null || refines(tile);
      if (!shaped && (drapes == null || !drapes(tile))) return;
      final error = _screenError(tile, eye, halfViewport, tanHalf, heightsOf);
      final target = shaped ? effectivePixelError : pictureError;
      if (error > target) queue.add((tile, error));
    }

    roots.forEach(consider);
    var capped = false;
    while (queue.isNotEmpty) {
      final (tile, _) = queue.removeFirst();
      if (load.length + 4 > maxLive) {
        capped = true;
        break;
      }
      split.add(tile);
      for (final child in tile.children) {
        load.add(child);
        consider(child);
      }
    }
    return (load: load, split: split, capped: capped);
  }

  /// Draws the cut under [node]: a split tile shows its children once all
  /// of them are ready, and stands in for them until then.
  bool _draw(
    TileId node,
    Set<TileId> split,
    TileState Function(TileId) stateOf,
    List<TileId> render,
  ) {
    final state = stateOf(node);
    if (state == TileState.empty) {
      return true; // covered, nothing to draw, no children
    }
    final live = state == TileState.loaded;
    if (!split.contains(node)) {
      if (live) {
        render.add(node);
        return true;
      }
      // A thin tile has nothing to show at the level asked for.
      return state == TileState.thin;
    }
    final childRender = <TileId>[];
    var allReady = true;
    for (final child in node.children) {
      if (!_draw(child, split, stateOf, childRender)) allReady = false;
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

  /// Screen-space error of [t] in pixels; 0 at the finest level.
  double _screenError(
    TileId t,
    Vec3 eye,
    double halfViewport,
    double tanHalf,
    TileHeights? Function(TileId)? heightsOf,
  ) {
    if (t.z >= detailZoom) return 0;
    final d = math.max(_dist(t, eye, heightsOf), 1.0);
    final geometricError = frame.tileGroundSize(t.z) / resolution;
    return geometricError * halfViewport / (d * tanHalf);
  }

  /// Distance from the eye to the tile: the closest point of its footprint
  /// in XZ, and in height its range of heights, so a camera close above
  /// high shore ground counts as close to it. A tile without a range takes
  /// its nearest ancestor's (which bounds it), else the water surface.
  double _dist(TileId t, Vec3 eye, TileHeights? Function(TileId)? heightsOf) {
    final (x0, z0) = frame.tileNorthWest(t);
    final size = frame.tileGroundSize(t.z);
    final dx = eye.x < x0
        ? x0 - eye.x
        : (eye.x > x0 + size ? eye.x - x0 - size : 0.0);
    final dz = eye.z > z0
        ? eye.z - z0
        : (eye.z < z0 - size ? z0 - size - eye.z : 0.0);
    final range = _heightsAt(t, heightsOf);
    final low = range?.min ?? 0.0, high = range?.max ?? 0.0;
    final dy = eye.y < low ? low - eye.y : (eye.y > high ? eye.y - high : 0.0);
    return math.sqrt(dx * dx + dy * dy + dz * dz);
  }

  TileHeights? _heightsAt(TileId t, TileHeights? Function(TileId)? heightsOf) {
    if (heightsOf == null) return null;
    for (var tile = t; ; tile = TileId(tile.z - 1, tile.x >> 1, tile.y >> 1)) {
      final range = heightsOf(tile);
      if (range != null) return range;
      if (tile.z <= roots.first.z) return null;
    }
  }
}

/// The range of heights a loaded tile covers, in the frame's units (the
/// mesh's minY and maxY, exaggeration included): its terrain can lie far
/// above the water, on the shore ring.
typedef TileHeights = ({double min, double max});

/// A point in the lake's local frame (+X east, +Y up, +Z north), metres. A
/// plain value so the selection needs no vector library.
class Vec3 {
  const Vec3(this.x, this.y, this.z);

  final double x;
  final double y;
  final double z;
}
