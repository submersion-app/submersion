import 'dart:io' show ProcessInfo;
import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kMiddleMouseButton;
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
import 'package:submersion/features/lake_map/presentation/render/terrain_streamer.dart';
import 'package:submersion/features/lake_map/presentation/render/two_finger_turn.dart';

const _log = LoggerService('lakeMap');

/// A marker the view places over the scene: a point on the water surface.
class LakeMarker {
  const LakeMarker({
    required this.id,
    required this.label,
    required this.longitude,
    required this.latitude,
  });

  final String id;
  final String label;
  final double longitude;
  final double latitude;
}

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

class _LakeTerrainViewState extends State<LakeTerrainView> {
  /// Created only once Flutter GPU is known to work: on a device without it
  /// the constructor already throws.
  Scene? _scene;
  final PerspectiveProjection _projection = PerspectiveProjection(
    fovRadiansY: 60 * vm.degrees2Radians,
    near: 0.5,
    far: 80000,
  );
  late final LocalFrame _frame;
  late final LakeCameraController _camera;
  late final TileBudget _budget;
  TerrainStreamer? _terrain;
  LakeViewStatus _status = LakeViewStatus.starting;
  Size _viewport = const Size(1, 1);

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
    _camera = _startCamera();
    _applyControls();
    _placeMarkers();
    widget.homeRequests?.addListener(_goHome);
    // A new view starts over, whatever the page saw from an earlier one.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _status == LakeViewStatus.starting) {
        widget.onStatus?.call(LakeViewStatus.starting);
      }
    });
    _start();
  }

  /// South of the lake, high enough to see all of it, looking north; the
  /// camera stays over the lake's extent plus a margin, so it cannot drift
  /// off into empty space.
  LakeCameraController _startCamera() {
    final b = widget.water.bbox;
    final (westX, southZ) = _frame.toLocal(b.west, b.south);
    final (eastX, northZ) = _frame.toLocal(b.east, b.north);
    final halfX = (eastX - westX).abs() / 2;
    final halfZ = (northZ - southZ).abs() / 2;
    final reach = math.max(halfX, halfZ);
    const startYaw = math.pi; // north (+Z)
    const startPitch = -0.45;
    final start = vm.Vector3(
      0,
      math.max(2000.0, reach * 0.6),
      -(halfZ + reach * 0.6),
    );
    const margin = 1500.0;
    return LakeCameraController(
        position: start,
        yaw: startYaw,
        pitch: startPitch,
        speed: 400,
        boostMultiplier: 8,
        lookSensitivity: 0.004,
        movementSmoothing: 0.1,
      )
      ..home = start.clone()
      ..homeYaw = startYaw
      ..homePitch = startPitch
      ..bounds = (
        minX: -halfX - margin,
        maxX: halfX + margin,
        minZ: -halfZ - margin - reach * 0.6,
        maxZ: halfZ + margin,
        maxY: math.max(15000.0, start.y * 1.5),
      );
  }

  void _applyControls() {
    _camera
      ..invertX = widget.controls.invertX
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

  void _goHome() => _camera.goHome();

  Future<void> _start() async {
    final Scene scene;
    try {
      await Scene.initializeStaticResources();
      scene = Scene();
    } on Object catch (e) {
      // No Flutter GPU here (an older device that falls back to another
      // renderer): say so instead of a blank screen.
      _log.warning('Lake map renderer unavailable', error: e);
      _setStatus(LakeViewStatus.unsupported);
      return;
    }
    if (!mounted) return;
    scene.fog.enabled = false; // only tinted the distance in the spike
    final node = Node(name: 'camera')
      ..addComponent(
        CameraComponent(projection: _projection, activateOnMount: true),
      )
      ..addComponent(_camera);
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
      pool: await widget.pool,
      maxDropped: HostPlatform.isMobile ? 60 : 120,
    );
    if (!mounted) {
      terrain.dispose();
      return;
    }
    _camera.groundAt = terrain.groundAt;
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
    widget.homeRequests?.removeListener(_goHome);
    _terrain?.dispose();
    _markerPositions.dispose();
    super.dispose();
  }

  void _keepAboveGround(TerrainStreamer terrain) {
    final p = _camera.position;
    final ground = terrain.groundAt(p.x, p.z);
    if (ground != null && p.y < ground + 3) {
      _camera.position = vm.Vector3(p.x, ground + 3, p.z);
    }
  }

  void _onTick(Duration elapsed, double dt) {
    final t = _terrain;
    if (t == null) return;
    // Keep the camera over the lake and above the terrain.
    _camera.clampToBounds();
    _keepAboveGround(t);
    t.update(
      eye: _camera.position,
      viewportHeight: _viewport.height,
      fovY: _projection.fovRadiansY,
    );
    t.applyReady();
    // The update may have changed which tiles are drawn.
    _keepAboveGround(t);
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
      _markerPositions.value = [
        for (final point in _markerPoints) _camera.project(point),
      ];
    }
  }

  // Touch points on screen, for the pinch focus and the rotation.
  final Map<int, Offset> _touches = {};
  final TwoFingerTurn _turn = TwoFingerTurn();

  void _trackPointer(PointerEvent e) {
    _camera.grabPan = (e.buttons & kMiddleMouseButton) != 0;
    if (e.kind == PointerDeviceKind.mouse) {
      // The middle-button grab holds the spot under the pointer.
      _camera.zoomFocus = e.localPosition;
      return;
    }
    if (e.kind != PointerDeviceKind.touch) return;
    final isNew = !_touches.containsKey(e.pointer);
    _touches[e.pointer] = e.localPosition;
    _updateZoomFocus();
    _updateRotation(restart: isNew);
  }

  void _releasePointer(PointerEvent e) {
    _camera.grabPan = false;
    if (_touches.remove(e.pointer) != null) {
      _updateZoomFocus();
      _updateRotation(restart: true);
    }
  }

  /// Turning two fingers around each other turns the map once past the snap
  /// threshold; zoom and grab pause while it turns.
  void _updateRotation({required bool restart}) {
    if (_touches.length != 2 || restart) {
      _turn.reset();
      _camera
        ..rotating = false
        ..endRotation();
      if (_touches.length != 2) return;
    }
    final pts = _touches.values.toList();
    final v = pts[1] - pts[0];
    final delta = _turn.update(math.atan2(v.dy, v.dx));
    _camera.rotating = _turn.snapped;
    if (delta != 0) _camera.rotateMap(delta);
  }

  /// A pinch zooms towards the middle of the fingers.
  void _updateZoomFocus() {
    if (_touches.length < 2) return; // keep the last focus for the fade-out
    var sum = Offset.zero;
    for (final p in _touches.values) {
      sum += p;
    }
    _camera.zoomFocus = sum / _touches.length.toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final scene = _scene;
    if (_status == LakeViewStatus.unsupported ||
        _terrain == null ||
        scene == null) {
      return const SizedBox.expand();
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        _viewport = constraints.biggest;
        return Stack(
          fit: StackFit.expand,
          children: [
            Listener(
              // The buttons are read on every event, so pressing the left
              // button and releasing the middle one mid-drag switches back
              // to looking, and a lost button-up cannot leave the grab on.
              onPointerDown: _trackPointer,
              onPointerMove: _trackPointer,
              onPointerHover: (e) {
                _camera
                  ..grabPan = false
                  // The wheel zooms towards the mouse pointer.
                  ..zoomFocus = e.localPosition;
              },
              onPointerUp: _releasePointer,
              onPointerCancel: _releasePointer,
              child: CameraControls(
                controller: _camera,
                autofocus: true,
                child: SceneView(scene, onTick: _onTick),
              ),
            ),
            if (widget.markers.isNotEmpty)
              ValueListenableBuilder<List<Offset?>>(
                valueListenable: _markerPositions,
                builder: (context, positions, _) => Stack(
                  children: [
                    for (var i = 0; i < positions.length; i++)
                      if (i < widget.markers.length && positions[i] != null)
                        Positioned(
                          left: positions[i]!.dx,
                          top: positions[i]!.dy,
                          child: FractionalTranslation(
                            // The marker's bottom centre sits on the spot.
                            translation: const Offset(-0.5, -1),
                            child: widget.markerBuilder(
                              context,
                              widget.markers[i],
                            ),
                          ),
                        ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}
