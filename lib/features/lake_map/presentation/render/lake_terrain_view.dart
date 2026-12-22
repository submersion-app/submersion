import 'dart:io' show ProcessInfo;
import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show
        GestureBinding,
        PointerDeviceKind,
        PointerSignalEvent,
        kMiddleMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_overlay.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/terrain/lake_terrain_look.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_lod_selector.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_budget.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_mesh_pool.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_camera_controller.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_path_layer.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_start_view.dart';
import 'package:submersion/features/lake_map/presentation/render/terrain_streamer.dart';
import 'package:submersion/features/lake_map/presentation/render/two_finger_turn.dart';

const _log = LoggerService('lakeMap');

/// What a [LakeMarker] stands for, so the builder can draw it.
enum LakeMarkerKind { site, feature, diver }

/// A marker the view places over the scene: a point on the water surface,
/// or [depthMeters] below it.
class LakeMarker {
  const LakeMarker({
    required this.id,
    required this.label,
    required this.longitude,
    required this.latitude,
    this.depthMeters = 0,
    this.kind = LakeMarkerKind.site,
    this.highlighted = false,
  });

  final String id;
  final String label;
  final double longitude;
  final double latitude;
  final double depthMeters;
  final LakeMarkerKind kind;

  /// The site the view is about, among the others.
  final bool highlighted;
}

/// Asks a [LakeTerrainView] to fly its camera to a point of the lake.
class LakeFlyRequests extends ChangeNotifier {
  LakeOverlayPoint? _target;

  /// The point of the last request.
  LakeOverlayPoint? get target => _target;

  void flyTo(LakeOverlayPoint point) {
    _target = point;
    notifyListeners();
  }
}

/// Where the view stands.
enum LakeViewStatus {
  /// Setting up, or waiting for the first terrain tile to be drawn.
  starting,

  /// Terrain is on screen.
  ready,

  /// The device cannot draw the view (no Flutter GPU).
  unsupported,

  /// No terrain could be loaded (the archive cannot be read, for one). The
  /// view keeps retrying and turns [ready] if a tile arrives; a host can
  /// offer to start it again.
  failed,
}

/// Free flight over one lake of the lake pack (issue #5327).
///
/// Streams the lake's terrain into a flutter_scene [Scene], drives the
/// camera from touch, mouse and keyboard, draws [paths] as lines in the
/// scene and [markers] as widgets over it, built by [markerBuilder] at their
/// screen position.
///
/// [exaggeration] is built into every tile mesh: a change needs a new view
/// (give it a key that includes the value). [look] (the surface mode too),
/// [imagery], [showWater],
/// [showPaths], [paths] and [markers] change in place.
class LakeTerrainView extends StatefulWidget {
  const LakeTerrainView({
    super.key,
    required this.water,
    required this.readTile,
    required this.pool,
    required this.controls,
    this.markers = const [],
    required this.markerBuilder,
    this.onStatus,
    this.tilesLoading,
    this.homeRequests,
    this.flyRequests,
    this.paths = const [],
    this.showPaths = true,
    this.showWater = true,
    this.look = const LakeTerrainLook(),
    this.exaggeration = 1.0,
    this.imagery,
    this.focus,
    this.insideScrollingPage = false,
  });

  /// The water as the archive [readTile] reads describes it (its box, zoom
  /// range and reference level): an older offline download, not the
  /// published entry, when the tiles come from one.
  final LakeWater water;
  final TileBytesReader readTile;

  /// Worker isolates for the mesh builds, shared by every lake view.
  final Future<TileMeshPool?> pool;
  final LakeMapControls controls;
  final List<LakeMarker> markers;
  final Widget Function(BuildContext context, LakeMarker marker) markerBuilder;
  final ValueChanged<LakeViewStatus>? onStatus;

  /// Set to whether tiles are on their way, every frame it changes; a host
  /// shows it with a LakeTileActivity.
  final ValueNotifier<bool>? tilesLoading;

  /// Each notification puts the camera back on its start pose.
  final Listenable? homeRequests;

  /// Each request flies the camera to look at its point.
  final LakeFlyRequests? flyRequests;

  final List<LakeOverlayPath> paths;
  final bool showPaths;
  final bool showWater;
  final LakeTerrainLook look;
  final double exaggeration;

  /// Map tiles the terrain drapes when [look] asks for imagery; null keeps
  /// depth colours. Changes in place: the terrain stays, the imagery is
  /// fetched again.
  final LakeImagerySource? imagery;

  /// Where the camera starts, looking at it from the south; null starts over
  /// the whole lake.
  final LakeOverlayPoint? focus;

  /// In a scrolling page the mouse wheel scrolls the page, and zooms the
  /// view only with Ctrl or Cmd held, as in the seascape.
  final bool insideScrollingPage;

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
  LakePathLayer? _paths;
  CameraComponent? _cameraComponent;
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
    _camera = _startCamera()..scrollZooms = !widget.insideScrollingPage;
    _applyControls();
    _placeMarkers();
    widget.homeRequests?.addListener(_goHome);
    widget.flyRequests?.addListener(_fly);
    // A new view starts over, whatever the page saw from an earlier one.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _status == LakeViewStatus.starting) {
        widget.onStatus?.call(LakeViewStatus.starting);
      }
    });
    _start();
  }

  /// South of the lake, high enough to see all of it, looking north, or
  /// south of [LakeTerrainView.focus] looking at it; the camera stays over
  /// the lake's extent plus a margin, so it cannot drift off into empty
  /// space.
  LakeCameraController _startCamera() {
    final b = widget.water.bbox;
    final (westX, southZ) = _frame.toLocal(b.west, b.south);
    final (eastX, northZ) = _frame.toLocal(b.east, b.north);
    final halfX = (eastX - westX).abs() / 2;
    final halfZ = (northZ - southZ).abs() / 2;
    final reach = math.max(halfX, halfZ);
    final focus = widget.focus;
    final vm.Vector3 start;
    final double pitch;
    if (focus == null) {
      final view = lakeStartView(halfX: halfX, halfZ: halfZ);
      start = view.position;
      pitch = view.pitch;
    } else {
      // Close enough to see the site's surroundings, far enough to see the
      // lake bed around it.
      final (x, z) = _frame.toLocal(focus.longitude, focus.latitude);
      start = vm.Vector3(x, _focusHeight, z - _focusDistance);
      pitch = -math.atan2(
        _focusHeight + focus.depthMeters * widget.exaggeration,
        _focusDistance,
      );
    }
    const margin = 1500.0;
    return LakeCameraController(
        position: start,
        yaw: math.pi, // north (+Z)
        pitch: pitch,
        speed: 400,
        boostMultiplier: 8,
        lookSensitivity: 0.004,
        movementSmoothing: 0.1,
      )
      ..home = start.clone()
      ..homeYaw = math.pi
      ..homePitch = pitch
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

  /// Camera height and distance south of a focus point, metres.
  static const double _focusHeight = 160;
  static const double _focusDistance = 320;

  void _placeMarkers() {
    _markerPoints = [
      for (final m in widget.markers)
        () {
          final (x, z) = _frame.toLocal(m.longitude, m.latitude);
          return vm.Vector3(x, -m.depthMeters * widget.exaggeration, z);
        }(),
    ];
  }

  void _goHome() => _camera.flyHome();

  void _fly() {
    final target = widget.flyRequests?.target;
    if (target == null) return;
    final (x, z) = _frame.toLocal(target.longitude, target.latitude);
    _camera.flyTo(
      vm.Vector3(x, -target.depthMeters * widget.exaggeration, z),
      height: _focusHeight,
      distance: _focusDistance,
    );
  }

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
    final cameraComponent = CameraComponent(
      projection: _projection,
      activateOnMount: true,
    );
    final node = Node(name: 'camera')
      ..addComponent(cameraComponent)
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
    // Awaited before the streamer takes the widget's look and imagery:
    // didUpdateWidget cannot hand a change to a streamer not built yet, so
    // values read before this wait would be stale.
    final pool = await widget.pool;
    if (!mounted) return;
    final terrain = TerrainStreamer(
      scene: scene,
      selector: selector,
      readTile: widget.readTile,
      waterLevel: water.waterLevelM,
      exaggeration: widget.exaggeration,
      look: widget.look,
      imagery: widget.imagery,
      pool: pool,
      maxDropped: HostPlatform.isMobile ? 60 : 120,
    );
    terrain.showWater = widget.showWater;
    final paths =
        LakePathLayer(
            scene: scene,
            frame: _frame,
            exaggeration: widget.exaggeration,
          )
          ..visible = widget.showPaths
          ..set(widget.paths);
    _camera.groundAt = terrain.groundAt;
    _budget.vsyncMs = TileBudget.periodFor(
      View.of(context).display.refreshRate,
    );
    // Still starting: the view is ready once terrain is on screen (see
    // _onTick), not when the scene is.
    setState(() {
      _scene = scene;
      _terrain = terrain;
      _paths = paths;
      _cameraComponent = cameraComponent;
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
    _terrain
      ?..look = widget.look
      ..showWater = widget.showWater
      ..imagery = widget.imagery;
    _paths
      ?..visible = widget.showPaths
      ..set(widget.paths);
    if (old.homeRequests != widget.homeRequests) {
      old.homeRequests?.removeListener(_goHome);
      widget.homeRequests?.addListener(_goHome);
    }
    if (old.flyRequests != widget.flyRequests) {
      old.flyRequests?.removeListener(_fly);
      widget.flyRequests?.addListener(_fly);
    }
  }

  @override
  void dispose() {
    widget.homeRequests?.removeListener(_goHome);
    widget.flyRequests?.removeListener(_fly);
    _paths?.dispose();
    _terrain?.dispose();
    _markerPositions.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed, double dt) {
    final t = _terrain;
    if (t == null) return;
    _camera.advanceFlight(dt);
    // Keep the camera over the lake and above the terrain.
    _camera.clampToBounds();
    final p = _camera.position;
    final ground = t.groundAt(p.x, p.z);
    if (ground != null && p.y < ground + 3) {
      _camera.position = vm.Vector3(p.x, ground + 3, p.z);
    }
    t.update(
      eye: _camera.position,
      viewportHeight: _viewport.height,
      fovY: _projection.fovRadiansY,
    );
    t.applyReady();
    // Ready once terrain is drawn, failed while none can be: an archive that
    // cannot be read must not leave a blank scene with live controls. Both
    // follow the streamer, so a retry that succeeds turns the view ready.
    final tilesLoading = widget.tilesLoading;
    if (tilesLoading != null && tilesLoading.value != t.busy) {
      tilesLoading.value = t.busy;
    }
    if (!t.loading) {
      _setStatus(LakeViewStatus.ready);
    } else if (t.unavailable) {
      _setStatus(LakeViewStatus.failed);
    }
    final cameraComponent = _cameraComponent;
    if (cameraComponent != null) {
      _paths?.update(cameraComponent.toCamera(), _viewport);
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

  /// Inside a scrolling page a wheel event with Ctrl or Cmd held zooms the
  /// view (the camera checks the keys) and must not scroll the page too.
  void _onPointerSignal(PointerSignalEvent e) {
    if (!widget.insideScrollingPage) return;
    if (LakeCameraController.zoomModifierHeld()) {
      // Claimed first (this view is deeper than the page's scrollable), so
      // the page stays where it is.
      GestureBinding.instance.pointerSignalResolver.register(e, (_) {});
    }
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
              onPointerSignal: _onPointerSignal,
              child: CameraControls(
                controller: _camera,
                // Not in a page's card: the keys belong to the page there.
                autofocus: !widget.insideScrollingPage,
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
