import 'dart:io' show ProcessInfo;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/terrain/first_view.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_lod_selector.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_budget.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_mesh_pool.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/render/archive_tile_decoder.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_camera_controller.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_marker_layer.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_pointer_input.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_start_camera.dart';
import 'package:submersion/features/lake_map/presentation/render/terrain_streamer.dart';

const _log = LoggerService('lakeMap');

/// Where the view stands: still starting (until the first terrain shows),
/// drawing, stuck because its first tiles keep failing (the archive out of
/// reach; the view keeps retrying and moves on to [ready] if they arrive),
/// or unable to draw at all.
enum LakeViewStatus { starting, ready, failed, unsupported }

/// Free flight over one lake of the lake pack (issue #5327).
///
/// Streams the lake's terrain into a flutter_scene [Scene], drives the
/// camera from touch, mouse and keyboard, and draws [markers] as widgets
/// over the scene, built by [markerBuilder] at their screen position.
class LakeTerrainView extends StatefulWidget {
  const LakeTerrainView({
    super.key,
    required this.water,
    required this.readTile,
    required this.rejectTile,
    required this.pool,
    required this.controls,
    this.markers = const [],
    required this.markerBuilder,
    this.onStatus,
    this.homeRequests,
  });

  final LakeWater water;
  final TileBytesReader readTile;

  /// Drops a tile's cached bytes that did not decode, so a retry fetches
  /// them again.
  final TileBytesRejected rejectTile;

  /// Worker isolates for the mesh builds, shared by every lake view.
  final Future<TileMeshPool?> pool;
  final LakeMapControls controls;
  final List<LakeMarker> markers;
  final Widget Function(BuildContext context, LakeMarker marker) markerBuilder;
  final ValueChanged<LakeViewStatus>? onStatus;

  /// Each notification puts the camera back on its start pose.
  final Listenable? homeRequests;

  @override
  State<LakeTerrainView> createState() => _LakeTerrainViewState();
}

class _LakeTerrainViewState extends State<LakeTerrainView>
    with WidgetsBindingObserver {
  /// Created only once Flutter GPU is known to work: on a device without it
  /// the constructor already throws.
  Scene? _scene;
  final PerspectiveProjection _projection = PerspectiveProjection(
    fovRadiansY: LakeCameraController.lakeFovY,
    near: 0.5,
    far: LakeCameraController.viewDistance,
  );
  late final LocalFrame _frame;

  /// Set once the view has a size, which the start pose depends on.
  LakeCameraController? _camera;
  late final TileBudget _budget;
  TerrainStreamer? _terrain;
  LakeViewStatus _status = LakeViewStatus.starting;
  Size _viewport = Size.zero;

  /// Shape of the view the start pose was made for.
  double _startAspect = 1;

  /// Screen positions of the markers, refreshed every frame without a
  /// rebuild of the scene.
  final ValueNotifier<List<Offset?>> _markerPositions = ValueNotifier(const []);

  /// Local positions of the markers on the water surface.
  List<vm.Vector3> _markerPoints = const [];

  @override
  void initState() {
    super.initState();
    final b = widget.water.bbox;
    _frame = LocalFrame((b.west + b.east) / 2, (b.south + b.north) / 2);
    _budget = HostPlatform.isMobile
        ? TileBudget(
            start: 500,
            min: 250,
            max: 2500,
            memoryCeilingBytes: TileBudget.deviceCeiling(),
          )
        : TileBudget(start: 1200, min: 600, max: 2500);
    _placeMarkers();
    widget.homeRequests?.addListener(_goHome);
    WidgetsBinding.instance.addObserver(this);
    // A new view starts over, whatever the page saw from an earlier one.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _status == LakeViewStatus.starting) {
        widget.onStatus?.call(LakeViewStatus.starting);
      }
    });
    _start();
  }

  void _applyControls() {
    _camera
      ?..invertX = widget.controls.invertX
      ..invertY = widget.controls.invertY
      ..invertGrab = widget.controls.invertGrab;
  }

  void _placeMarkers() {
    _markerPoints = [
      for (final m in widget.markers)
        () {
          final (x, z) = _frame.toLocal(m.longitude, m.latitude);
          return vm.Vector3(x, 0, z);
        }(),
    ];
  }

  void _goHome() => _camera?.goHome();

  Future<void> _start() async {
    final Scene scene;
    try {
      await Scene.initializeStaticResources();
      if (!mounted) return;
      scene = Scene();
    } on Object catch (e) {
      // No Flutter GPU here (an older device that falls back to another
      // renderer): say so instead of a blank screen.
      _log.warning('Lake map renderer unavailable', error: e);
      _setStatus(LakeViewStatus.unsupported);
      return;
    }
    scene.fog.enabled = false; // only tinted the distance in the spike
    // Asked for before the tiles' budget is read below, which a memory
    // warning may lower meanwhile.
    final pool = await widget.pool;
    if (!mounted) {
      scene.dispose();
      return;
    }
    _startAspect = _aspect();
    final camera = lakeStartCamera(
      _frame,
      widget.water.bbox,
      aspect: _startAspect,
    );
    _camera = camera;
    _applyControls();
    // Driven by _onTick, not by the scene, which would move it only after
    // the tiles and the markers of the frame were placed.
    camera.enabled = false;
    final node = Node(name: 'camera')
      ..addComponent(
        CameraComponent(projection: _projection, activateOnMount: true),
      )
      ..addComponent(camera);
    scene.add(node);
    final water = widget.water;
    final b = water.bbox;
    final selector = TerrainLodSelector(
      frame: _frame,
      roots: tilesCovering(b.west, b.south, b.east, b.north, water.minZoom),
      maxZoom: water.maxZoom,
      maxLive: _budget.value,
    );
    final terrain = TerrainStreamer(
      scene: scene,
      selector: selector,
      readTile: widget.readTile,
      rejectTile: widget.rejectTile,
      waterLevel: water.waterLevelM,
      pool: pool,
      maxDropped: HostPlatform.isMobile ? 60 : 120,
    );
    camera.groundAt = terrain.groundAt;
    _budget.vsyncMs = TileBudget.periodFor(
      View.of(context).display.refreshRate,
    );
    // Ready only once terrain shows (see _onTick): before that the page
    // keeps its spinner, and tiles that keep failing are reported.
    setState(() {
      _scene = scene;
      _terrain = terrain;
    });
  }

  /// Width over height of the view. It fills its place in the page from the
  /// first frame on; before that the window stands in.
  double _aspect() {
    final box = context.findRenderObject();
    final size = box is RenderBox && box.hasSize
        ? box.size
        : MediaQuery.sizeOf(context);
    return size.isEmpty ? 1 : size.aspectRatio;
  }

  /// Fits the start pose to a view that was turned or resized since.
  void _refitStart(LakeCameraController camera) {
    if (_viewport.isEmpty || _viewport.aspectRatio == _startAspect) return;
    _startAspect = _viewport.aspectRatio;
    refitLakeStart(camera, _frame, widget.water.bbox, aspect: _startAspect);
  }

  @override
  void didHaveMemoryPressure() {
    _budget.memoryWarning();
    _terrain
      ?..selector.maxLive = _budget.value
      ..releaseKept();
  }

  void _setStatus(LakeViewStatus status) {
    if (!mounted || _status == status) return;
    setState(() => _status = status);
    widget.onStatus?.call(status);
  }

  @override
  void didUpdateWidget(LakeTerrainView old) {
    super.didUpdateWidget(old);
    _applyControls();
    if (!identical(old.markers, widget.markers)) _placeMarkers();
    if (old.homeRequests != widget.homeRequests) {
      old.homeRequests?.removeListener(_goHome);
      widget.homeRequests?.addListener(_goHome);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.homeRequests?.removeListener(_goHome);
    _terrain?.dispose();
    // The scene view below is gone by now, so nothing renders it any more.
    _scene?.dispose();
    _markerPositions.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed, double dt) {
    final t = _terrain;
    final camera = _camera;
    if (t == null || camera == null) return;
    _refitStart(camera);
    // The camera first, so the tiles, the markers and the drawn frame all
    // use the same pose.
    camera.update(dt);
    t.update(
      eye: camera.position,
      viewportHeight: _viewport.height,
      fovY: _projection.fovRadiansY,
    );
    t.applyReady();
    // The update may have changed which tiles are drawn.
    camera.constrain();
    if (_status != LakeViewStatus.ready) {
      switch (t.firstView) {
        case FirstViewState.drawn:
          _setStatus(LakeViewStatus.ready);
        case FirstViewState.stalled:
          _setStatus(LakeViewStatus.failed);
        case FirstViewState.loading:
          break;
      }
    }
    if (_budget.frame(
      dt * 1000,
      rssBytes: ProcessInfo.currentRss,
      limiting: t.limiting,
    )) {
      t.selector.maxLive = _budget.value;
    }
    if (_markerPoints.isNotEmpty) {
      final positions = LakeMarkerLayer.onScreen(
        _markerPoints.map(camera.project),
        _viewport,
      );
      // A new list alone would rebuild every marker while nothing moves.
      if (!listEquals(positions, _markerPositions.value)) {
        _markerPositions.value = positions;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scene = _scene;
    final camera = _camera;
    if (_status == LakeViewStatus.unsupported ||
        _terrain == null ||
        scene == null ||
        camera == null) {
      return const SizedBox.expand();
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        _viewport = constraints.biggest;
        // The markers inside the input: the wheel, a drag or a pinch that
        // starts on one still moves the camera, and a tap opens the site.
        return LakePointerInput(
          camera: camera,
          child: Stack(
            fit: StackFit.expand,
            children: [
              SceneView(scene, onTick: _onTick),
              if (widget.markers.isNotEmpty)
                LakeMarkerLayer(
                  markers: widget.markers,
                  positions: _markerPositions,
                  builder: widget.markerBuilder,
                ),
            ],
          ),
        );
      },
    );
  }
}
