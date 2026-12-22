import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_scene/gpu.dart' as gpu;
import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_appearance.dart';
import 'package:submersion/features/lake_map/domain/terrain/imagery_tile.dart';
import 'package:submersion/features/lake_map/domain/terrain/lake_terrain_look.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_lod_selector.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrarium_decoder.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_cut.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_mesh.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_mesh_pool.dart';

const _log = LoggerService('lakeTerrain');

/// Reads the bytes of an archive tile, null where the archive has none.
typedef TileBytesReader = Future<Uint8List?> Function(int z, int x, int y);

/// The map imagery the terrain can drape: a reader for map tile bytes (null
/// where there is none to have) and the finest zoom it serves.
typedef LakeImagerySource = ({TileBytesReader read, int maxZoom});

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
      material = null;

  /// Null for a tile without a mesh.
  final Node? node;

  /// True when the tile has data but too little for a mesh at its level, so
  /// its finer tiles are still worth asking for.
  final bool sparse;

  /// The map imagery is set on [material]; until then the tile draws its
  /// depth colours whatever the surface mode.
  bool hasImagery = false;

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
}

class _Ready {
  _Ready(this.id, this.mesh, this.material, this.imagery);
  final TileId id;
  final TileMeshData mesh;
  final PreprocessedMaterial material;

  /// The map imagery fetched with the tile, null without.
  final _Imagery? imagery;
}

/// A map tile on the GPU and the part of it one terrain tile covers.
class _Imagery {
  _Imagery(this.texture, this.ref, this.generation);
  final Texture2D texture;
  final ImageryTileRef ref;

  /// The imagery source it came from (see `TerrainStreamer._generation`).
  final int generation;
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
    required this.readTile,
    required this.waterLevel,
    this.exaggeration = 1.0,
    LakeTerrainLook look = const LakeTerrainLook(),
    LakeImagerySource? imagery,
    this.pool,
    this.maxInFlight = 6,
    this.applyBudget = 4,
    this.maxDropped = 120,
  }) : _look = look,
       _imagery = imagery;

  final Scene scene;
  final TerrainLodSelector selector;
  final TileBytesReader readTile;

  /// The lake's reference water level, metres above sea level (y = 0).
  final double waterLevel;
  final double exaggeration;

  LakeImagerySource? _imagery;

  /// Counts imagery source swaps: a map tile of an older source, still on
  /// its way or queued with a tile, is neither drawn nor taken as failed.
  int _generation = 0;

  /// Map tiles for the imagery surface; null draws depth colours only. A
  /// new source (another map style) takes the imagery off every tile, which
  /// then asks the new one, without fetching or meshing the terrain again.
  LakeImagerySource? get imagery => _imagery;
  set imagery(LakeImagerySource? value) {
    if (value == _imagery) return;
    _imagery = value;
    _generation++;
    _imageryTextures.clear();
    _imageryRetryAt.clear();
    for (final live in [..._live.values, ..._dropped.values]) {
      live.hasImagery = false;
      _applyImageryMode(live);
    }
  }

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

  /// Tiles whose last fetch failed, with when to try again and how often it
  /// failed: an unreachable tile is asked for again after 1, 2, 4 ... up to
  /// 60 seconds, not every frame.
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
      if (material == null) continue;
      applyLakeTerrainLook(material.parameters, value);
      _applyImageryMode(live);
    }
  }

  bool get _wantsImagery => imagery != null && _look.wantsImagery;

  /// The shader's imagery mode for [live]: off until its imagery is there.
  void _applyImageryMode(_Live live) {
    live.material?.parameters.setFloat(
      'imagery_mode',
      live.hasImagery ? imageryModeOf(_look.surface) : 0,
    );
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

  /// Tiles or their imagery are being fetched, built or uploaded: parts of
  /// the view may still be missing.
  bool get busy =>
      _inFlight.isNotEmpty ||
      _waiting.isNotEmpty ||
      _ready.isNotEmpty ||
      _imageryInFlight.isNotEmpty;

  /// The budget made the detail coarser than asked for.
  bool get limiting => _limiting;

  /// True until the first tile has been drawn.
  bool get loading => _render.isEmpty;

  /// Nothing has been drawn and nothing is on its way: every root tile has
  /// no data or failed at its last try (the archive cannot be read, the
  /// material did not load). The tiles are still retried; this lets the
  /// view say so instead of showing an empty scene.
  bool get unavailable => terrainUnavailable(
    roots: selector.roots,
    stateOf: _stateOf,
    failed: _failed.containsKey,
    drawn: _render.isNotEmpty,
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
    if (_wantsImagery) _requestImagery();

    if (_live.length >= selector.maxLive) return;
    final now = DateTime.now();
    for (final id in selector.missing(selection, at, _stateOf)) {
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
    final future = _decodeUncached(id);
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

  /// Null only where the archive has no tile. Bytes that do not decode
  /// throw, so the tile is retried with the fetch backoff instead of being
  /// taken for a tile without data (and leaving a hole for good).
  Future<DecodedTile?> _decodeUncached(TileId id) async {
    final bytes = await readTile(id.z, id.x, id.y);
    if (bytes == null) return null;
    final decoded = await decodeWithPlatformCodec(bytes);
    if (decoded == null) throw StateError('lake tile $id does not decode');
    return decoded;
  }

  /// Drawn tiles still without their imagery (the surface mode changed, or
  /// the map tile failed earlier) ask for it, a few at a time.
  void _requestImagery() {
    final now = DateTime.now();
    for (final id in _render) {
      if (_imageryInFlight.length >= maxInFlight) return;
      final live = _live[id];
      if (live == null || live.node == null || live.hasImagery) continue;
      if (_imageryInFlight.contains(id)) continue;
      final retryAt = _imageryRetryAt[id];
      if (retryAt != null && now.isBefore(retryAt)) continue;
      unawaited(_fetchImagery(id));
    }
  }

  final Set<TileId> _imageryInFlight = {};

  /// Tiles whose map tile failed, with when to ask again: offline, every
  /// drawn tile would otherwise ask every frame.
  final Map<TileId, DateTime> _imageryRetryAt = {};

  Future<void> _fetchImagery(TileId id) async {
    _imageryInFlight.add(id);
    final generation = _generation;
    try {
      final result = await _imageryFor(id);
      if (_disposed || generation != _generation) return;
      final live = _live[id] ?? _dropped[id];
      if (live == null) return;
      if (result == null) {
        _imageryRetryAt[id] = DateTime.now().add(_imageryRetry);
        return;
      }
      _imageryRetryAt.remove(id);
      _setImagery(live, result);
    } finally {
      _imageryInFlight.remove(id);
    }
  }

  static const _imageryRetry = Duration(seconds: 30);

  /// How long a new terrain tile waits for its map tile, so it usually
  /// appears with its imagery rather than switching over a moment later.
  /// Never longer: on a slow or hanging connection the terrain (perhaps
  /// from an offline lake) must not wait for the map.
  static const _imageryWait = Duration(milliseconds: 800);

  /// The imagery for a new terrain tile if it arrives within
  /// [_imageryWait]. One still on its way is picked up by [_requestImagery]
  /// once the tile is drawn; one that failed waits for the retry.
  Future<_Imagery?> _imageryAtOnce(TileId id) {
    final generation = _generation;
    final result = Completer<_Imagery?>();
    final timer = Timer(_imageryWait, () {
      if (!result.isCompleted) result.complete(null);
    });
    _imageryFor(id).then((imagery) {
      timer.cancel();
      if (result.isCompleted) return;
      if (imagery == null && generation == _generation && !_disposed) {
        _imageryRetryAt[id] = DateTime.now().add(_imageryRetry);
      }
      result.complete(imagery);
    });
    return result.future;
  }

  /// Map tiles on the GPU, shared by the terrain tiles below the map's
  /// finest zoom that drape parts of them. Insertion-ordered LRU; a texture
  /// a tile still uses stays alive through its material.
  final Map<TileId, Future<Texture2D?>> _imageryTextures = {};
  static const _maxImageryTextures = 64;

  /// The imagery for terrain tile [id], null where the map has none or it
  /// cannot be had right now. Never throws.
  Future<_Imagery?> _imageryFor(TileId id) async {
    final source = imagery;
    if (source == null) return null;
    final ref = imageryTileFor(id, maxZoom: source.maxZoom);
    final key = ref.tile;
    var future = _imageryTextures.remove(key);
    if (future == null) {
      future = _loadImageryTexture(source, key);
      future.then((texture) {
        if (texture == null && identical(_imageryTextures[key], future)) {
          _imageryTextures.remove(key);
        }
      });
    }
    _imageryTextures[key] = future; // most recently used
    while (_imageryTextures.length > _maxImageryTextures) {
      _imageryTextures.remove(_imageryTextures.keys.first);
    }
    final texture = await future;
    // A map tile of a source swapped out meanwhile must not land.
    if (texture == null || source != _imagery) return null;
    return _Imagery(texture, ref, _generation);
  }

  Future<Texture2D?> _loadImageryTexture(
    LakeImagerySource source,
    TileId tile,
  ) async {
    try {
      final bytes = await source.read(tile.z, tile.x, tile.y);
      if (bytes == null || _disposed) return null;
      final decoded = await decodeWithPlatformCodec(bytes);
      if (decoded == null || _disposed) return null;
      return Texture2D.fromPixels(
        decoded.rgba,
        decoded.size,
        decoded.size,
        sampling: _tileSampling,
      );
    } on Object catch (e) {
      _log.warning('Lake imagery tile $tile failed', error: e);
      return null;
    }
  }

  void _setImagery(_Live live, _Imagery imagery) {
    final material = live.material;
    if (material == null) return;
    final ref = imagery.ref;
    material.parameters
      ..setTexture(
        'imagery_texture',
        imagery.texture.gpuTexture,
        sampler: _tileSampling.toSamplerOptions(),
      )
      ..setVec4('imagery_rect', vm.Vector4(ref.u0, ref.v0, ref.scale, 0));
    live.hasImagery = true;
    _applyImageryMode(live);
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
        // A tile with data whose mesh caught none of it, a pond a few
        // pixels wide in a coarse tile, is sparse: its finer tiles may draw
        // it. A tile without any data is empty and not looked into.
        _failed.remove(id);
        _live[id] = _Live.empty(sparse: terrariumHasData(rgba));
        return;
      }
      final material = await loadFmatMaterial(lakeTerrainMaterialPath);
      final imagery = _wantsImagery ? await _imageryAtOnce(id) : null;
      if (_disposed) return;
      _failed.remove(id);
      _waiting.add(id);
      _ready.add(_Ready(id, mesh, material, imagery));
    } on Object catch (e) {
      // A tile that fails stays absent and is asked for again later; the
      // coarser stand-in keeps the view covered meanwhile.
      stats.failed++;
      final failures = (_failed[id]?.failures ?? 0) + 1;
      final wait = Duration(seconds: 1 << (failures - 1).clamp(0, 6));
      _failed[id] = (
        retryAt: DateTime.now().add(
          wait > const Duration(seconds: 60)
              ? const Duration(seconds: 60)
              : wait,
        ),
        failures: failures,
      );
      // One line per tile, not one per retry.
      if (failures == 1) _log.warning('Lake tile $id failed', error: e);
    } finally {
      _inFlight.remove(id);
    }
  }

  /// Uploads up to [applyBudget] meshes to the GPU. Call once per frame.
  void applyReady() {
    var applied = 0;
    while (!_disposed && _ready.isNotEmpty && applied < applyBudget) {
      final r = _ready.removeAt(0);
      _waiting.remove(r.id);
      if (_live.containsKey(r.id)) continue;
      applied++;
      _upload(r);
    }
  }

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
      scene.add(waterNode);
    }
    scene.add(node);
    final verts = r.mesh.positions.length ~/ 3;
    final tris = r.mesh.indices.length ~/ 3;
    stats.vertices += verts;
    stats.triangles += tris;
    final live = _Live(
      node,
      verts,
      tris,
      r.mesh.heightGrid,
      r.mesh.gridSize,
      waterNode,
      material,
    );
    // Imagery queued with the tile before a source swap is not drawn.
    final imagery = r.imagery?.generation == _generation ? r.imagery : null;
    if (imagery != null) {
      _setImagery(live, imagery);
    } else {
      _applyImageryMode(live);
    }
    _live[r.id] = live;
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
    _imageryRetryAt.remove(id);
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
    _imageryTextures.clear();
    _imageryRetryAt.clear();
  }
}

/// Whether a terrain can draw nothing and has nothing left to wait for:
/// nothing [drawn], and every root tile either holds no data or [failed] at
/// its last try (it is retried meanwhile). A root that is loaded, still
/// loading or not asked for yet keeps the terrain waiting.
bool terrainUnavailable({
  required Iterable<TileId> roots,
  required TileState Function(TileId id) stateOf,
  required bool Function(TileId id) failed,
  required bool drawn,
}) {
  if (drawn) return false;
  for (final root in roots) {
    if (stateOf(root) == TileState.empty) continue;
    // Loaded (drawn next frame), still loading, or not asked for yet.
    if (!failed(root)) return false;
  }
  return true;
}

/// The shader's `imagery_mode` for a surface mode (see `lake_terrain.fmat`):
/// 0 depth colours, 1 imagery everywhere, 2 imagery on the shore only.
double imageryModeOf(SeascapeSurfaceMode mode) => switch (mode) {
  SeascapeSurfaceMode.depth => 0,
  SeascapeSurfaceMode.imagery => 1,
  SeascapeSurfaceMode.blend => 2,
};

/// Decodes tile bytes with the platform codec (WebP in 4 to 10 ms on a
/// phone in the spike, far faster than pure Dart). Returns null for bytes
/// that are no image or not square.
Future<DecodedTile?> decodeWithPlatformCodec(Uint8List bytes) async {
  final ui.Codec codec;
  try {
    codec = await ui.instantiateImageCodec(bytes);
  } on Object {
    return null;
  }
  try {
    final frame = await codec.getNextFrame();
    final image = frame.image;
    try {
      if (image.width != image.height || image.width < 1) return null;
      final data = await image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      if (data == null) return null;
      return DecodedTile(data.buffer.asUint8List(), image.width);
    } finally {
      image.dispose();
    }
  } on Object {
    return null;
  } finally {
    codec.dispose();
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
