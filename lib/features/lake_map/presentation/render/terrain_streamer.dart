import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_scene/gpu.dart' as gpu;
import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/lake_map/domain/terrain/first_view.dart';
import 'package:submersion/features/lake_map/domain/terrain/ground_height.dart';
import 'package:submersion/features/lake_map/domain/terrain/imagery_patience.dart';
import 'package:submersion/features/lake_map/domain/terrain/imagery_tile.dart';
import 'package:submersion/features/lake_map/domain/terrain/lake_terrain_look.dart';
import 'package:submersion/features/lake_map/domain/terrain/look_point.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_lod_selector.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_tile_source.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_cut.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_mesh.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_mesh_pool.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_rebuilds.dart';
import 'package:submersion/features/lake_map/presentation/render/archive_tile_decoder.dart';
import 'package:submersion/features/lake_map/presentation/render/frame_demand.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_terrain_material.dart';

part 'terrain_streamer_tiles.dart';

const _log = LoggerService('lakeTerrain');

/// The map imagery the terrain can drape: a reader for map tile bytes (null
/// where there is none to have) and the finest zoom it serves.
typedef LakeImagerySource = ({TileBytesReader read, int maxZoom});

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

/// Whether a view still waits for something it will show: [terrain] on its
/// way, or [imagery] while the surface drapes it. A map tile still being
/// fetched after a switch to depth colours changes nothing on screen.
bool streamerBusy({
  required bool terrain,
  required bool imagery,
  required bool wantsImagery,
}) => terrain || (imagery && wantsImagery);

/// Streams the level-of-detail cut of one terrain's tiles into a [Scene].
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
    required TerrainTileSource tiles,
    required this.waterLevel,
    this.exaggeration = 1.0,
    LakeTerrainLook look = const LakeTerrainLook(),
    LakeImagerySource? imagery,
    this.pool,
    this.maxInFlight = 6,
    this.applyBudget = 4,
    int maxDropped = 120,
    void Function()? onChanged,
  }) : _look = look,
       _imagery = imagery,
       _maxDropped = maxDropped,
       _tiles = tiles {
    // Taken up at once, not with the next frame: a tile cut after the
    // change would otherwise still be marked as older than it.
    _tiles.onChanged = () {
      if (_disposed) return;
      _takeChanges();
      onChanged?.call();
    };
  }

  /// Terrain height range of a tile with a mesh, for the selector's
  /// distance. Without it the selector would measure down to the water, and
  /// the shore high above it would stay coarse under a camera close to it.
  TileHeights? _heightsOf(TileId id) {
    final live = _live[id];
    if (live == null || live.node == null) return null;
    return (min: live.minY, max: live.maxY);
  }

  final Scene scene;
  final TerrainLodSelector selector;
  final TerrainTileSource _tiles;

  /// The tiles built from data the source has changed since.
  final TileRebuilds _rebuilds = TileRebuilds();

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
    _patience.reset();
    for (final live in [..._live.values, ..._dropped.values]) {
      live
        ..hasImagery = false
        ..imagery = null;
      _applyImageryMode(live);
    }
  }

  final TileMeshPool? pool;
  final int maxInFlight;
  final int applyBudget;

  /// How many dropped tiles are kept for re-use; see [releaseKept].
  int _maxDropped;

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

  /// Every tile the camera wants, drawn or not (see [update]).
  Set<TileId> _wanted = const {};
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

  /// Whether the map is sharper on the children of tile [id]: a terrain
  /// with nothing finer to show there (a sea site on coarse depth data) is
  /// then split for the picture alone. Costs map tiles, never terrain data.
  bool _drapesFiner(TileId id) {
    final source = imagery;
    return source != null && imageryFinerThan(id, maxZoom: source.maxZoom);
  }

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
  bool get busy => streamerBusy(
    terrain: _inFlight.isNotEmpty || _waiting.isNotEmpty || _ready.isNotEmpty,
    imagery: _imageryInFlight.isNotEmpty,
    wantsImagery: _wantsImagery,
  );

  /// The terrain itself still waits for data that will change tiles. No
  /// reason to draw: what arrives wakes the view (see [onChanged]).
  bool get sourceLoading => _tiles.loading;

  /// When a tile of the view, or its imagery, that could not be fetched is
  /// to be asked for again; null when none waits. A view that stopped
  /// drawing has to go on then, since [update] is what asks.
  DateTime? get nextRetry => firstAfter(_updatedAt, [
    for (final id in _wanted) _failed[id]?.retryAt,
    if (_wantsImagery)
      for (final id in _render) _imageryRetryAt[id],
  ]);

  /// The time of the last [update], which asked for what was due by then.
  DateTime _updatedAt = DateTime.now();

  /// The budget made the detail coarser than asked for.
  bool get limiting => _limiting;

  /// True until the first tile has been drawn.
  bool get loading => _render.isEmpty;

  /// Whether the first view is still loading, on screen, without any data
  /// to draw, or stuck because its tiles keep failing (the archive out of reach).
  FirstViewState get firstView => firstViewState(
    anyDrawn: _render.isNotEmpty,
    roots: selector.roots,
    wanted: _wanted,
    answered: _live.containsKey,
    isBlank: (id) => _stateOf(id) == TileState.empty,
    failures: (id) => _failed[id]?.failures ?? 0,
  );

  /// Updates the wanted tile set for the camera at [eye] and starts the
  /// fetches it needs. Call once per frame, before [applyReady].
  void update({
    required vm.Vector3 eye,
    required double viewportHeight,
    required double fovY,
  }) {
    if (_disposed) return;
    _takeChanges();
    final now = _updatedAt = DateTime.now();
    final at = Vec3(eye.x, eye.y, eye.z);
    final selection = selector.select(
      eye: at,
      viewportHeight: viewportHeight,
      fovY: fovY,
      stateOf: _stateOf,
      heightsOf: _heightsOf,
      refines: _tiles.finerThan,
      drapes: _wantsImagery ? _drapesFiner : null,
    );
    _limiting = selection.limiting;
    _wanted = selection.load;
    _render = selection.render.toSet();

    for (final id in _live.keys.toList()) {
      if (!selection.load.contains(id)) _remove(id);
    }
    for (final entry in _live.entries) {
      final shown = _render.contains(entry.key);
      entry.value.node?.visible = shown;
      entry.value.water?.visible = _waterVisible(entry.key);
    }
    if (_wantsImagery) _requestImagery(now);

    // At the budget nothing is added; a rebuild replaces a tile, so it
    // still goes on.
    final full = _live.length >= selector.maxLive;
    if (full && !_rebuilds.any) return;
    for (final id in selector.missing(
      selection,
      at,
      _fetchState,
      heightsOf: _heightsOf,
    )) {
      if (_inFlight.contains(id) || _waiting.contains(id)) continue;
      if (full && !_live.containsKey(id)) continue;
      final failed = _failed[id];
      if (failed != null && now.isBefore(failed.retryAt)) continue;
      final cached = _dropped.remove(id);
      if (cached != null) {
        _attach(id, cached);
        continue;
      }
      // Only the fetch waits: a kept tile further on needs none.
      if (_inFlight.length >= maxInFlight) continue;
      unawaited(_fetch(id));
    }
  }

  /// Takes up what the tile source changed since the last frame: its
  /// roots, and the tiles whose data is out of date. Those are fetched
  /// again like missing ones, while what they show stays on screen.
  void _takeChanges() {
    selector.roots = _tiles.roots;
    final boxes = _tiles.takeChanged();
    if (boxes.isEmpty) return;
    bool changed(TileId id) => boxes.any((box) => tileMeets(id, box));
    _rebuilds.mark([..._live.keys, ..._inFlight, ..._waiting].where(changed));
    _dropped.removeWhere((id, _) => changed(id));
    _failed.removeWhere((id, _) => changed(id));
  }

  /// Tells the tile source where the camera looks on the water, and from
  /// how far. Call in every frame the camera moved, once the diver has
  /// steered it (see [TerrainTileSource.lookAt]).
  void cameraAt(vm.Vector3 position, vm.Vector3 forward) {
    if (_disposed) return;
    final at = waterLookPoint(
      Vec3(position.x, position.y, position.z),
      Vec3(forward.x, forward.y, forward.z),
    );
    final (longitude, latitude) = frame.toGeo(at.x, at.z);
    _tiles.lookAt(
      latitude: latitude,
      longitude: longitude,
      rangeMeters: at.range,
    );
  }

  /// [_stateOf] for the fetch order: an out of date tile counts as absent.
  TileState _fetchState(TileId id) =>
      _rebuilds.isStale(id) ? TileState.absent : _stateOf(id);

  TileState _stateOf(TileId id) {
    final live = _live[id];
    if (live == null) return TileState.absent;
    if (live.node != null) return TileState.loaded;
    return live.terminal ? TileState.empty : TileState.thin;
  }

  /// A live tile at the water zoom carries the surface unless a coarser
  /// stand-in above it already does; coarser tiles only when drawn.
  bool _waterVisible(TileId id) =>
      _showWater &&
      (id.z == selector.waterZoom
          ? !selector.ancestorShown(id, _render)
          : _render.contains(id));

  /// Drawn tiles still without their imagery (the surface mode changed, or
  /// the map tile failed earlier) ask for it, a few at a time.
  void _requestImagery(DateTime now) {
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

  /// Ends that wait for all tiles while map tiles keep missing it.
  final ImageryPatience _patience = ImageryPatience(_imageryWait);

  /// The imagery for a new terrain tile if it arrives within
  /// [_imageryWait]. One still on its way is picked up by [_requestImagery]
  /// once the tile is drawn, as is one not waited for (see [_patience]);
  /// one that failed waits for the retry.
  Future<_Imagery?> _imageryAtOnce(TileId id) async {
    if (!_patience.waits) return null;
    final generation = _generation;
    final result = Completer<_Imagery?>();
    final timer = Timer(_imageryWait, () {
      if (result.isCompleted) return;
      if (generation == _generation) _patience.missed();
      result.complete(null);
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
    final watch = Stopwatch()..start();
    try {
      final bytes = await source.read(tile.z, tile.x, tile.y);
      if (bytes == null || _disposed) return null;
      final decoded = await decodeWithPlatformCodec(bytes);
      if (decoded == null || _disposed) return null;
      if (source == _imagery) _patience.loaded(watch.elapsed);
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

  /// The imagery tile [id] shows now, if it is of the current source.
  _Imagery? _shownImagery(TileId id) {
    final shown = _live[id]?.imagery;
    return shown?.generation == _generation ? shown : null;
  }

  void _setImagery(_Live live, _Imagery imagery) {
    final material = live.material;
    if (material == null) return;
    live.imagery = imagery;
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
      final decoded = await _tiles.decode(source.archiveTile);
      if (_disposed) return;
      // Read once the data is in hand: a change the source made while the
      // tile waited for it is part of that data.
      final asked = _rebuilds.asked;
      if (decoded == null) {
        _setBlank(id, asked, terminal: true);
        return;
      }
      var rgba = decoded.rgba;
      var size = decoded.size;
      var pad = decoded.pad;
      if (source.dz > 0) {
        (rgba, size) = cutTile(
          rgba,
          size,
          source.dz,
          source.fx,
          source.fy,
          pad: pad,
        );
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
        _setBlank(id, asked, terminal: !mesh.hasData);
        return;
      }
      final material = await loadFmatMaterial(lakeTerrainMaterialPath);
      // A rebuild keeps the imagery its tile already shows.
      final imagery = !_wantsImagery
          ? null
          : _shownImagery(id) ?? await _imageryAtOnce(id);
      if (_disposed) return;
      _waiting.add(id);
      _ready.add(_Ready(id, mesh, material, imagery, asked));
    } on Object catch (e) {
      // A view that went meanwhile closed its tiles: no failure of theirs.
      if (_disposed) return;
      // A tile that fails stays absent and is asked for again later; the
      // coarser stand-in keeps the view covered meanwhile.
      _noteFailure(id, e);
    } finally {
      _inFlight.remove(id);
    }
  }

  /// A tile without a mesh takes the place of whatever [id] showed.
  void _setBlank(TileId id, int asked, {required bool terminal}) {
    _detach(id);
    _failed.remove(id);
    _live[id] = _Live.blank(terminal: terminal);
    _rebuilds.landed(id, asked);
  }

  /// Puts tile [id] off until its next try, later after every failure.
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
    // Nothing landed: a tile not on screen is simply absent again.
    if (!_live.containsKey(id)) _rebuilds.forget(id);
  }

  /// Uploads up to [applyBudget] meshes to the GPU. Call once per frame.
  ///
  /// An upload that fails (no graphics memory left) counts as a failed tile.
  /// Thrown on, it would leave the scene view's ticker, which then never
  /// ticks again: the map stood still for good.
  void applyReady() {
    var applied = 0;
    while (!_disposed && _ready.isNotEmpty && applied < applyBudget) {
      final r = _ready.removeAt(0);
      _waiting.remove(r.id);
      // Already live: only the rebuild of an out of date tile replaces it.
      if (_live.containsKey(r.id) && !_rebuilds.isStale(r.id)) continue;
      applied++;
      try {
        _upload(r);
        _failed.remove(r.id);
      } on Object catch (e) {
        _noteFailure(r.id, e);
      }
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
      r.mesh.minY,
      r.mesh.maxY,
    );
    // Imagery queued with the tile before a source swap is not drawn.
    final imagery = r.imagery?.generation == _generation ? r.imagery : null;
    if (imagery != null) {
      _setImagery(live, imagery);
    } else {
      _applyImageryMode(live);
    }
    // The tile it replaces goes only now, with the new one in the scene:
    // an upload that failed above has left the old one standing.
    _detach(r.id);
    _live[r.id] = live;
    _rebuilds.landed(r.id, r.asked);
  }

  /// Terrain height (local y) under local point (x, z) on the terrain drawn
  /// there, or null when none is.
  double? groundAt(double x, double z) => drawnGroundOf(x, z)?.height;

  /// [groundAt] with the zoom the terrain is drawn at there.
  DrawnGround? drawnGroundOf(double x, double z) => drawnGround(
    frame: frame,
    x: x,
    z: z,
    minZoom: selector.roots.first.z,
    maxZoom: selector.detailZoom,
    drawnGrid: (id) {
      if (!_render.contains(id)) return null;
      final live = _live[id];
      final heights = live?.heights;
      return heights == null ? null : (heights: heights, size: live!.size);
    },
  );

  void _remove(TileId id) {
    _imageryRetryAt.remove(id);
    final live = _detach(id);
    if (live == null) return;
    if (_rebuilds.isStale(id)) {
      // Out of date, so not worth keeping. A rebuild still on its way
      // keeps the mark: what it lands with may be out of date as well.
      if (!_inFlight.contains(id) && !_waiting.contains(id)) {
        _rebuilds.forget(id);
      }
      return;
    }
    _dropped[id] = live;
    while (_dropped.length > _maxDropped) {
      _dropped.remove(_dropped.keys.first);
    }
  }

  /// Takes [id] out of the live set and the scene, and returns it.
  _Live? _detach(TileId id) {
    final live = _live.remove(id);
    if (live == null) return null;
    if (live.water != null) scene.remove(live.water!);
    if (live.node != null) {
      scene.remove(live.node!);
      stats.vertices -= live.vertices;
      stats.triangles -= live.triangles;
    }
    return live;
  }

  /// Lets go of every tile kept for re-use and keeps none from now on: the
  /// system is short of memory.
  void releaseKept() {
    _maxDropped = 0;
    _dropped.clear();
    _tiles.clear();
    _imageryTextures.clear();
  }

  void _attach(TileId id, _Live live) {
    _live[id] = live;
    if (live.water != null) {
      // The stand-in that hid it may be gone (PR review).
      live.water!.visible = _waterVisible(id);
      scene.add(live.water!);
    }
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
    _tiles
      ..onChanged = null
      ..close();
    _imageryTextures.clear();
    _imageryRetryAt.clear();
  }
}
