import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_scene/gpu.dart' as gpu;
import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/lake_map/domain/terrain/lake_terrain_look.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_lod_selector.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrarium_decoder.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_cut.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_mesh.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_mesh_pool.dart';
import 'package:submersion/features/lake_map/presentation/render/terrain_tile_reader.dart';

const _log = LoggerService('lakeTerrain');

/// The terrain material, built by flutter_scene's material hook from
/// `assets/materials/lake_terrain.fmat`.
const lakeTerrainMaterialPath = 'assets/materials/lake_terrain.fmat';

/// Tile texture sampling. Mipmaps: distant tiles sample a pre-shrunk level
/// instead of skipping texels, so the relief does not shimmer.
const _tileSampling = TextureSampling(
  mipmaps: true,
  addressMode: gpu.SamplerAddressMode.clampToEdge,
);

/// Running numbers for a debug overlay and the tile budget.
class TerrainStats {
  int fetched = 0;
  int failed = 0;
  int vertices = 0;
  int triangles = 0;
}

class _Live {
  _Live(
    this.node,
    this.vertices,
    this.triangles, [
    this.heights,
    this.size = 0,
    this.water,
    this.material,
    this.range,
  ]) : sparse = false;

  /// A tile without a mesh: no data there, or none that a mesh at its level
  /// catches.
  _Live.empty({this.sparse = false})
    : node = null,
      vertices = 0,
      triangles = 0,
      heights = null,
      size = 0,
      water = null,
      material = null,
      range = null;

  /// Null for a tile without a mesh.
  final Node? node;

  /// True when the tile has data but too little for a mesh at its level, so
  /// its finer tiles are still worth asking for.
  final bool sparse;

  /// The tile's terrain material, to restyle it in place.
  final PreprocessedMaterial? material;

  /// Water surface node, only on tiles at the selector's water zoom (or a
  /// coarser stand-in): the surface is flat, so one coarse level covers the
  /// lake in a few draws, and terrain above it hides the part over the shore.
  final Node? water;
  final int vertices;
  final int triangles;
  final Float32List? heights;
  final int size;

  /// The mesh's lowest and highest point, for the detail selection.
  final TileHeights? range;
}

class _Ready {
  _Ready(this.id, this.mesh, this.material);
  final TileId id;
  final TileMeshData mesh;
  final PreprocessedMaterial material;
}

/// Streams the level-of-detail cut of one lake's archive into a [Scene].
///
/// [TerrainLodSelector] decides which tiles the camera needs; this class
/// fetches them, has the worker pool build their meshes, uploads at most
/// [applyBudget] a frame and drops the tiles the camera no longer needs.
/// Recently dropped tiles stay detached for re-use, so zooming back costs
/// nothing.
class TerrainStreamer {
  TerrainStreamer({
    required this.scene,
    required this.selector,
    required this.tiles,
    required this.waterLevel,
    this.exaggeration = 1.0,
    LakeTerrainLook look = const LakeTerrainLook(),
    this.pool,
    this.maxInFlight = 6,
    this.applyBudget = 4,
    this.maxDropped = 120,
  }) : _look = look;

  final Scene scene;
  final TerrainLodSelector selector;
  final TerrainTileReader tiles;

  /// The lake's reference water level, metres above sea level (y = 0).
  final double waterLevel;
  final double exaggeration;
  final TileMeshPool? pool;
  final int maxInFlight;
  final int applyBudget;
  final int maxDropped;

  final stats = TerrainStats();
  final Map<TileId, _Live> _live = {};
  final Map<TileId, _Live> _dropped = {};
  final Set<TileId> _inFlight = {};

  /// Tiles meshed and waiting for their upload: not live yet, but not to be
  /// fetched again either.
  final Set<TileId> _waiting = {};

  /// Tiles whose last fetch or upload failed, with when to try again and how
  /// often it failed: an unreachable tile is asked for again after 1, 2,
  /// 4 ... up to 60 seconds, not every frame.
  final Map<TileId, ({DateTime retryAt, int failures})> _failed = {};
  final List<_Ready> _ready = [];
  Set<TileId> _render = {};
  bool _limiting = false;
  bool _disposed = false;

  /// Shared translucent water surface, visible from above and below.
  final UnlitMaterial _waterMaterial = UnlitMaterial()
    ..baseColorFactor = vm.Vector4(0.10, 0.32, 0.38, 0.22)
    ..alphaMode = AlphaMode.blend
    ..doubleSided = true;

  LakeTerrainLook _look;

  /// Contours, walls and ramp of the terrain; a change restyles every tile
  /// in place, without fetching or meshing again.
  LakeTerrainLook get look => _look;
  set look(LakeTerrainLook value) {
    if (value == _look) return;
    _look = value;
    for (final live in [..._live.values, ..._dropped.values]) {
      final material = live.material;
      if (material != null) applyLakeTerrainLook(material.parameters, value);
    }
  }

  bool _showWater = true;

  /// Whether the translucent water surface is drawn.
  bool get showWater => _showWater;
  set showWater(bool value) {
    if (value == _showWater) return;
    _showWater = value;
    for (final entry in _live.entries) {
      entry.value.water?.visible = _waterVisible(entry.key);
    }
  }

  LocalFrame get frame => selector.frame;
  int get liveCount => _live.length;
  int get renderCount => _render.length;
  int get pendingCount => _inFlight.length + _ready.length;

  /// The budget made the detail coarser than asked for.
  bool get limiting => _limiting;

  /// True until the first tile has been drawn.
  bool get loading => _render.isEmpty;

  /// Failed tries at a root tile after which it counts as out of reach.
  static const int unreachableAfterFailures = 2;

  /// True when nothing is drawn and nothing can be: every root tile holds no
  /// data or failed [unreachableAfterFailures] times, so the view would stay
  /// empty while the fetches retry (no connection, a lake whose tiles are
  /// out of reach). The host can then show terrain of its own.
  bool get unavailable =>
      _render.isEmpty &&
      selector.unreachable(
        _stateOf,
        (id) => (_failed[id]?.failures ?? 0) >= unreachableAfterFailures,
      );

  /// Updates the wanted tile set for the camera at [eye] and starts the
  /// fetches it needs. Call once per frame, before [applyReady].
  void update({
    required vm.Vector3 eye,
    required double viewportHeight,
    required double fovY,
  }) {
    if (_disposed) return;
    final at = Vec3(eye.x, eye.y, eye.z);
    final selection = selector.select(
      eye: at,
      viewportHeight: viewportHeight,
      fovY: fovY,
      stateOf: _stateOf,
      heightsOf: _heightsOf,
    );
    _limiting = selection.limiting;
    _render = selection.render.toSet();

    for (final id in _live.keys.toList()) {
      if (!selection.load.contains(id)) _remove(id);
    }
    for (final entry in _live.entries) {
      final shown = _render.contains(entry.key);
      entry.value.node?.visible = shown;
      entry.value.water?.visible = _waterVisible(entry.key);
    }

    if (_live.length >= selector.maxLive) return;
    final now = DateTime.now();
    final missing = selector.missing(
      selection,
      at,
      _stateOf,
      heightsOf: _heightsOf,
    );
    for (final id in missing) {
      if (_inFlight.contains(id) || _waiting.contains(id)) continue;
      final failed = _failed[id];
      if (failed != null && now.isBefore(failed.retryAt)) continue;
      final cached = _dropped.remove(id);
      if (cached != null) {
        _attach(id, cached);
        continue;
      }
      if (_inFlight.length >= maxInFlight) break;
      unawaited(_fetch(id));
    }
  }

  TileState _stateOf(TileId id) {
    final live = _live[id];
    if (live == null) return TileState.absent;
    if (live.node != null) return TileState.loaded;
    return live.sparse ? TileState.sparse : TileState.empty;
  }

  /// The heights a live tile covers, so the selector measures distances to
  /// the terrain rather than to the water surface: close above high shore
  /// ground or deep in the lake, the tiles there would stay coarse.
  TileHeights? _heightsOf(TileId id) => _live[id]?.range;

  /// A live tile at the water zoom carries the surface unless a coarser
  /// stand-in above it already does; coarser tiles only when drawn.
  bool _waterVisible(TileId id) =>
      _showWater &&
      (id.z == selector.waterZoom
          ? !selector.ancestorShown(id, _render)
          : _render.contains(id));

  /// Decoded archive tiles at the finest zoom, kept so the virtual levels
  /// below it are cut without fetching and decoding again. Insertion-ordered
  /// LRU.
  final Map<TileId, Future<DecodedTile?>> _decoded = {};
  static const _maxDecoded = 32;

  Future<DecodedTile?> _decode(TileId id) {
    final cached = _decoded.remove(id);
    if (cached != null) {
      _decoded[id] = cached; // most recently used
      return cached;
    }
    final future = tiles.tile(id);
    if (id.z == selector.maxZoom) {
      _decoded[id] = future;
      // A failed read must not stay cached: the tile is tried again later.
      future.then<void>(
        (_) {},
        onError: (Object _) {
          if (identical(_decoded[id], future)) _decoded.remove(id);
        },
      );
      while (_decoded.length > _maxDecoded) {
        _decoded.remove(_decoded.keys.first);
      }
    }
    return future;
  }

  Future<void> _fetch(TileId id) async {
    _inFlight.add(id);
    try {
      final source = selector.sourceOf(id);
      final decoded = await _decode(source.archiveTile);
      if (_disposed) return;
      if (decoded == null) {
        _failed.remove(id);
        _live[id] = _Live.empty();
        return;
      }
      var rgba = decoded.rgba;
      var size = decoded.size;
      var pad = 0;
      if (source.dz > 0) {
        (rgba, size) = cutTile(rgba, size, source.dz, source.fx, source.fy);
        pad = 1;
      }
      final mesh = await runTileMeshJob(
        TileMeshJob(
          rgba: rgba,
          size: size,
          groundSize: frame.tileGroundSize(id.z),
          resolution: selector.resolution,
          waterLevel: waterLevel,
          exaggeration: exaggeration,
          zoom: id.z,
          pad: pad,
        ),
        pool,
      );
      if (_disposed) return;
      stats.fetched++;
      if (mesh.isEmpty) {
        // Nothing to draw at this level. A tile with data all the same, a
        // pond a few pixels wide in a coarse tile, is sparse: its finer
        // tiles may draw it.
        _failed.remove(id);
        _live[id] = _Live.empty(sparse: terrariumHasData(rgba, size, pad: pad));
        return;
      }
      final material = await loadFmatMaterial(lakeTerrainMaterialPath);
      if (_disposed) return;
      _waiting.add(id);
      _ready.add(_Ready(id, mesh, material));
    } on Object catch (e) {
      _noteFailure(id, e);
    } finally {
      _inFlight.remove(id);
    }
  }

  /// A tile that fails stays absent and is asked for again later; the
  /// coarser stand-in keeps the view covered meanwhile.
  void _noteFailure(TileId id, Object error) {
    stats.failed++;
    final failures = (_failed[id]?.failures ?? 0) + 1;
    final wait = Duration(seconds: 1 << (failures - 1).clamp(0, 6));
    _failed[id] = (
      retryAt: DateTime.now().add(
        wait > const Duration(seconds: 60) ? const Duration(seconds: 60) : wait,
      ),
      failures: failures,
    );
    // One line per tile, not one per retry.
    if (failures == 1) _log.warning('Lake tile $id failed', error: error);
  }

  /// Uploads up to [applyBudget] meshes to the GPU. Call once per frame.
  void applyReady() {
    var applied = 0;
    while (!_disposed && _ready.isNotEmpty && applied < applyBudget) {
      final r = _ready.removeAt(0);
      _waiting.remove(r.id);
      if (_live.containsKey(r.id)) continue;
      applied++;
      try {
        _upload(r);
        // Only now: a tile that is fetched fine but never fits on the GPU
        // has to add up its failures too.
        _failed.remove(r.id);
      } on Object catch (e) {
        // Short of graphics memory. This runs in the scene's tick, and a
        // ticker whose callback throws schedules no further frame: the view
        // would stay frozen for good.
        _noteFailure(r.id, e);
      }
    }
  }

  /// Adds nothing to the scene unless all of the tile could be created.
  void _upload(_Ready r) {
    final geometry = MeshGeometry.fromArrays(
      positions: r.mesh.positions,
      normals: r.mesh.normals,
      texCoords: r.mesh.texCoords,
      indices: r.mesh.indices,
      retainCpuData: false,
    );
    final texture = Texture2D.fromPixels(
      r.mesh.texture,
      r.mesh.textureSize,
      r.mesh.textureSize,
      sampling: _tileSampling,
    );
    final material = r.material;
    material.parameters
      ..setTexture(
        'tile_texture',
        texture.gpuTexture,
        sampler: _tileSampling.toSamplerOptions(),
      )
      ..setFloat('exaggeration', exaggeration);
    applyLakeTerrainLook(material.parameters, _look);
    final (x, z) = frame.tileNorthWest(r.id);
    final node = Node(name: 'tile_${r.id}', mesh: Mesh(geometry, material))
      ..localTransform = vm.Matrix4.translationValues(x, 0, z)
      ..visible = _render.contains(r.id);
    Node? waterNode;
    if (r.id.z <= selector.waterZoom && r.mesh.waterIndices.isNotEmpty) {
      final water = MeshGeometry.fromArrays(
        positions: r.mesh.waterPositions,
        indices: r.mesh.waterIndices,
        retainCpuData: false,
      );
      waterNode = Node(name: 'water_${r.id}', mesh: Mesh(water, _waterMaterial))
        ..localTransform = vm.Matrix4.translationValues(x, 0, z)
        ..visible = _waterVisible(r.id);
    }
    if (waterNode != null) scene.add(waterNode);
    scene.add(node);
    final verts = r.mesh.positions.length ~/ 3;
    final tris = r.mesh.indices.length ~/ 3;
    stats.vertices += verts;
    stats.triangles += tris;
    _live[r.id] = _Live(
      node,
      verts,
      tris,
      r.mesh.heightGrid,
      r.mesh.gridSize,
      waterNode,
      material,
      (min: r.mesh.minY, max: r.mesh.maxY),
    );
  }

  /// Terrain height (local y) under local point (x, z) from the finest live
  /// tile there, or null when nothing is loaded or the point has no data.
  double? groundAt(double x, double z) {
    for (
      var zoom = selector.detailZoom;
      zoom >= selector.roots.first.z;
      zoom--
    ) {
      final (id, u, v) = frame.tileAt(x, z, zoom);
      final live = _live[id];
      final h = live?.heights;
      if (h == null) continue;
      final n = live!.size;
      final ix = (u * (n - 1)).round().clamp(0, n - 1);
      final iz = (v * (n - 1)).round().clamp(0, n - 1);
      final y = h[iz * n + ix];
      return y.isNaN ? null : y;
    }
    return null;
  }

  void _remove(TileId id) {
    final live = _live.remove(id);
    if (live == null) return;
    if (live.water != null) scene.remove(live.water!);
    if (live.node != null) {
      scene.remove(live.node!);
      stats.vertices -= live.vertices;
      stats.triangles -= live.triangles;
    }
    _dropped[id] = live;
    while (_dropped.length > maxDropped) {
      _dropped.remove(_dropped.keys.first);
    }
  }

  void _attach(TileId id, _Live live) {
    _live[id] = live;
    if (live.water != null) scene.add(live.water!);
    if (live.node != null) {
      live.node!.visible = _render.contains(id);
      scene.add(live.node!);
      stats.vertices += live.vertices;
      stats.triangles += live.triangles;
    }
  }

  /// Detaches every tile and stops accepting results still on their way.
  void dispose() {
    _disposed = true;
    for (final id in _live.keys.toList()) {
      final live = _live.remove(id)!;
      if (live.water != null) scene.remove(live.water!);
      if (live.node != null) scene.remove(live.node!);
    }
    _dropped.clear();
    _ready.clear();
    _waiting.clear();
    _failed.clear();
    _decoded.clear();
  }
}

/// Sets the material parameters of [look] (see `lake_terrain.fmat`).
void applyLakeTerrainLook(MaterialParameters params, LakeTerrainLook look) {
  // Four levels per vector; -1 marks an unused slot.
  double level(int i) =>
      i < look.levels.length ? look.levels[i].depthMeters : -1.0;
  vm.Vector4 levelsFrom(int start) => vm.Vector4(
    level(start),
    level(start + 1),
    level(start + 2),
    level(start + 3),
  );
  params
    ..setFloat('contour_strength', look.contours ? 1 : 0)
    ..setFloat('contour_major', look.contourMajorMeters)
    ..setFloat('contour_minor', look.contourMinorMeters)
    ..setVec4('levels_a', levelsFrom(0))
    ..setVec4('levels_b', levelsFrom(4))
    ..setFloat('wall_angle', look.wallAngleDeg)
    ..setFloat('ramp_max', look.rampMaxMeters)
    ..setFloat('ramp_bands', look.rampBands.toDouble());
  for (var i = 0; i < LakeTerrainLook.maxLevels; i++) {
    final argb = i < look.levels.length ? look.levels[i].colorArgb : null;
    params.setVec4(
      'level_color_$i',
      argb == null
          ? vm.Vector4.zero()
          : vm.Vector4(
              ((argb >> 16) & 0xff) / 255,
              ((argb >> 8) & 0xff) / 255,
              (argb & 0xff) / 255,
              ((argb >> 24) & 0xff) / 255,
            ),
    );
  }
}
