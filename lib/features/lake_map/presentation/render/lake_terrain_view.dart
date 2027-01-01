import 'dart:async';
import 'dart:io' show ProcessInfo;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/lake_map/data/available_memory.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_overlay.dart';
import 'package:submersion/features/lake_map/domain/terrain/first_view.dart';
import 'package:submersion/features/lake_map/domain/terrain/lake_terrain_look.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_lod_selector.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_tile_source.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_world.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_budget.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_mesh_pool.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/render/frame_demand.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_camera_controller.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_chart_camera.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_heading.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_marker_layer.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_measure_layer.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_measure_tracker.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_path_layer.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_pointer_input.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_scene_tools.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_spot_input.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_spot_layer.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_spot_tracker.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_start_camera.dart';
import 'package:submersion/features/lake_map/presentation/render/terrain_streamer.dart';

const _log = LoggerService('lakeMap');

/// Asks a [LakeTerrainView] to fly its camera back to its start pose.
class LakeHomeRequests extends ChangeNotifier {
  void goHome() => notifyListeners();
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

/// Where the view stands: still starting (until the first terrain shows),
/// drawing, without any terrain to draw where the camera looks, stuck because
/// its first tiles keep failing (the archive out of reach; the view keeps
/// retrying), or unable to draw at all. From [empty] and [failed] it moves on
/// to [ready] if terrain turns up.
enum LakeViewStatus { starting, ready, empty, failed, unsupported }

/// Free flight over one terrain: a lake of the lake pack (issue #5327), or
/// whatever else a [TerrainWorld] describes.
///
/// Streams the terrain into a flutter_scene [Scene], drives the camera from
/// touch, mouse and keyboard, draws [paths] as lines in the scene and
/// [markers] as widgets over it, built by [markerBuilder] at their screen
/// position.
///
/// [terrain] gives the box that places and bounds the camera, the zoom
/// range and the tiles the streamer reads, and the water surface. The view
/// does not compare one with the next, so a later one under the same key
/// must describe the same terrain: another terrain needs a new view (give
/// it a key that includes [TerrainWorld.revision]).
///
/// [exaggeration] is built into every tile mesh: a change needs a new view
/// (give it a key that includes the value). [look] (the surface mode too),
/// [imagery], [showWater], [showPaths], [paths] and [markers] change in
/// place.
class LakeTerrainView extends StatefulWidget {
  /// Prepares the renderer; throws where there is no Flutter GPU. Tests
  /// replace it, and put it back, rather than rely on the real failure:
  /// flutter_scene keeps that load in a static future, which a test that
  /// ended first can leave pending for every later test in the isolate.
  @visibleForTesting
  static Future<void> Function() initializeRenderer =
      Scene.initializeStaticResources;

  const LakeTerrainView({
    super.key,
    required this.terrain,
    required this.pool,
    required this.controls,
    this.markers = const [],
    required this.markerBuilder,
    this.onFeatureTap,
    this.onStatus,
    this.tilesLoading,
    this.homeRequests,
    this.flyRequests,
    this.tools,
    this.spotBuilder,
    this.paths = const [],
    this.showPaths = true,
    this.showWater = true,
    this.look = const LakeTerrainLook(),
    this.exaggeration = 1.0,
    this.imagery,
    this.focus,
    this.insideScrollingPage = false,
    this.chart = false,
    this.chartScale,
  });

  final TerrainWorld terrain;

  /// Worker isolates for the mesh builds, shared by every lake view.
  final Future<TileMeshPool?> pool;
  final LakeMapControls controls;
  final List<LakeMarker> markers;
  final LakeMarkerBuilder markerBuilder;

  /// See [LakeMarkerLayer.onFeatureTap].
  final ValueChanged<LakeMarker>? onFeatureTap;
  final ValueChanged<LakeViewStatus>? onStatus;

  /// Set to whether tiles are on their way, every frame it changes; a host
  /// shows it with a LakeTileActivity.
  final ValueNotifier<bool>? tilesLoading;

  /// Each notification puts the camera back on its start pose.
  final Listenable? homeRequests;

  /// Each request flies the camera to look at its point.
  final LakeFlyRequests? flyRequests;

  /// The compass, the depth read-out (issue #6220) and the measurement (issue
  /// #6221) of this view. The same for its whole life.
  final LakeSceneTools? tools;

  /// Draws what is known about the tapped spot of [tools], and about the one
  /// under the mouse pointer.
  final LakeSpotBuilder? spotBuilder;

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

  /// See [LakePointerInput.insideScrollingPage].
  final bool insideScrollingPage;

  /// Draws the lake as a chart: straight from above, north up, without
  /// perspective (issue #6205). Changes in place, on the loaded terrain and
  /// at the spot looked at.
  final bool chart;

  /// Set to the chart's metres per pixel, for a scale bar.
  final ValueNotifier<double?>? chartScale;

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

  /// The camera in use: the flying one, or the chart's. Set once the view
  /// has a size, which the start pose depends on.
  LakeCameraController? get _camera => widget.chart ? _chart : _flight;
  LakeCameraController? _flight;
  LakeChartCameraController? _chart;

  /// Where the chart was when it took over from the flying camera, whose
  /// pose is kept unless the chart was moved.
  vm.Vector3? _chartFrom;
  late final TileBudget _budget;

  /// Memory iOS still allows the app, for [_budget]; read only on iOS.
  final AvailableMemory _available = AvailableMemory();

  TerrainStreamer? _terrain;
  LakePathLayer? _paths;
  CameraComponent? _cameraComponent;
  LakeViewStatus _status = LakeViewStatus.starting;
  Size _viewport = Size.zero;

  /// Whether the scene is drawn on every display frame. Off while nothing
  /// in it changes (see [FrameDemand]); it then keeps its last picture, and
  /// [_wake] starts it again.
  bool _drawing = true;
  final FrameDemand _demand = FrameDemand();

  /// Where the camera stood in the last frame.
  (vm.Vector3, vm.Vector3)? _lastPose;

  /// The tiles a start has opened and not yet left to the streamer in
  /// [_terrain]: closed with the view if that start did not finish, or a
  /// terrain that loads on its own would go on doing so.
  TerrainTileSource? _openedTiles;

  /// Whether the diver has steered the camera yet. Before that it moves
  /// too (the start pose is fitted, terrain loading under it lifts it), and
  /// none of that is a reason for the terrain to load more.
  bool _steered = false;

  void _onInput() {
    _steered = true;
    _wake();
  }

  /// Wakes a resting view when tiles it could not fetch are due again.
  Timer? _retry;

  /// The shortest rest before such a retry. Out of reach, a view's many
  /// tiles come due one shortly after the other: woken for each, it would
  /// hardly rest at all.
  static const Duration _shortestRest = Duration(seconds: 8);

  /// Shape of the view the start pose was made for.
  double _startAspect = 1;

  /// Screen positions of the markers, refreshed every frame without a
  /// rebuild of the scene.
  final ValueNotifier<List<Offset?>> _markerPositions = ValueNotifier(const []);

  /// The tapped spot and the one under the mouse pointer; null without
  /// [LakeTerrainView.tools].
  LakeSpotTracker? _spots;
  LakeMeasureTracker? _measure;

  /// Where the markers are in the lake's local frame.
  late LakeMarkerPlacement _markerPlacement;

  @override
  void initState() {
    super.initState();
    final b = widget.terrain.bounds;
    _frame = LocalFrame((b.west + b.east) / 2, (b.south + b.north) / 2);
    _budget = HostPlatform.isMobile
        ? TileBudget(
            start: 500,
            min: 250,
            max: 2500,
            memoryCeilingBytes: TileBudget.deviceCeiling(),
          )
        : TileBudget(start: 1200, min: 600, max: 2500);
    // iOS gives no memory ceiling to read and keeps frames fast until it
    // ends the app: what it still allows is the budget's brake there.
    if (HostPlatform.isIOS) _available.start();
    _placeMarkers();
    widget.homeRequests?.addListener(_goHome);
    widget.flyRequests?.addListener(_fly);
    widget.tools?.north.addListener(_turnNorth);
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
    for (final camera in [_flight, _chart]) {
      camera
        ?..invertX = widget.controls.invertX
        ..invertY = widget.controls.invertY
        ..invertGrab = widget.controls.invertGrab;
    }
  }

  /// Hands the spot looked at from one camera to the other.
  void _switchCamera() {
    final flight = _flight, chart = _chart;
    if (flight == null || chart == null) return;
    chart.viewportSize = flight.viewportSize = _viewport;
    // A key held through the switch is released on the other camera.
    (widget.chart ? flight : chart).releaseInput();
    if (widget.chart) {
      flight.stopFlight();
      chart.takeOver(flight);
      _chartFrom = chart.position;
    } else if (chart.position != _chartFrom) {
      final at = chart.position;
      flight.lookAtFrom(
        vm.Vector3(at.x, flight.groundAt?.call(at.x, at.z) ?? 0, at.z),
        at.y,
      );
    }
    _applyView();
  }

  void _applyView() {
    _cameraComponent?.projection = widget.chart
        ? _chart!.projection
        : _projection;
    _paths?.lift = widget.chart ? LakeChartCameraController.pathLift : 0;
  }

  void _placeMarkers() {
    _markerPlacement = LakeMarkerPlacement(
      widget.markers,
      frame: _frame,
      exaggeration: widget.exaggeration,
    );
  }

  /// Draws every frame again, until nothing has changed for a while.
  void _wake() {
    _demand.wake();
    if (_drawing || !mounted) return;
    setState(_resume);
  }

  void _resume() {
    _retry?.cancel();
    _demand.wake();
    _drawing = true;
  }

  /// Stops drawing until something changes.
  void _rest(TerrainStreamer terrain) {
    setState(() => _drawing = false);
    final due = terrain.nextRetry;
    if (due == null) return;
    final wait = due.difference(DateTime.now());
    _retry = Timer(wait < _shortestRest ? _shortestRest : wait, _wake);
  }

  void _goHome() {
    _steered = true;
    _camera?.flyHome();
  }

  void _turnNorth() => _camera?.turnNorth();

  /// The marker the last press touched.
  LakeMarker? _pressedMarker;

  void _pressGround(LakeCameraController camera, Offset at) {
    _spots?.press(camera, at);
    _pressedMarker = LakeMarkerLayer.markerAt(
      at,
      widget.markers,
      _markerPositions.value,
    );
  }

  /// A tap on the terrain: the next point of a measurement, or the spot to
  /// show the depth of.
  void _tapGround() {
    final tools = widget.tools, spots = _spots;
    if (tools == null || spots == null) return;
    if (tools.measure.value == null) {
      spots.tap();
      return;
    }
    // Where the marker stands. The terrain seen behind its glyph is farther
    // away, by a lot for one on the water.
    final marker = _pressedMarker;
    final spot = marker == null
        ? spots.pressed
        : spots.spotOver(marker.longitude, marker.latitude);
    if (spot != null) tools.editMeasure((m) => m.add(spot));
  }

  void _moveMeasured(LakeCameraController camera, int index, Offset to) {
    if (_spots?.spotAt(camera, to) case final spot?) {
      widget.tools?.editMeasure((m) => m.move(index, spot));
    }
  }

  /// Moves the point below the handle on the level line, dragged to [to].
  void _moveLevel(LakeCameraController camera, int index, Offset to) {
    if (_measure?.placeOnLevel(camera, to) case (final lon, final lat)) {
      final spot = _spots?.spotOver(lon, lat);
      if (spot != null) widget.tools?.editMeasure((m) => m.move(index, spot));
    }
  }

  void _fly() {
    final target = widget.flyRequests?.target;
    if (target == null) return;
    _steered = true;
    final (x, z) = _frame.toLocal(target.longitude, target.latitude);
    _camera?.flyTo(vm.Vector3(x, -target.depthMeters * widget.exaggeration, z));
  }

  Future<void> _start() async {
    final Scene scene;
    try {
      await LakeTerrainView.initializeRenderer();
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
    // Awaited before the tiles' budget is read below, which a memory warning
    // may lower meanwhile, and before the streamer takes the widget's look
    // and imagery: didUpdateWidget cannot hand a change to a streamer not
    // built yet.
    final pool = await widget.pool;
    if (!mounted) {
      scene.dispose();
      return;
    }
    _startAspect = _aspect();
    final camera = lakeStartCamera(
      _frame,
      widget.terrain.bounds,
      aspect: _startAspect,
      focus: widget.focus,
      exaggeration: widget.exaggeration,
      ceiling: widget.terrain.ceilingM,
    );
    _flight = camera..onInput = _onInput;
    final chart = lakeChartCamera(
      _frame,
      widget.terrain.bounds,
      aspect: _startAspect,
      focus: widget.focus,
      ceiling: widget.terrain.ceilingM,
    );
    _chart = chart..onInput = _onInput;
    _chartFrom = null;
    _applyControls();
    // Driven by _onTick, not by the scene, which would move it only after
    // the tiles and the markers of the frame were placed.
    camera.enabled = false;
    chart.enabled = false;
    final cameraComponent = CameraComponent(
      projection: _projection,
      activateOnMount: true,
    );
    final node = Node(name: 'camera')
      ..addComponent(cameraComponent)
      ..addComponent(camera)
      ..addComponent(chart);
    scene.add(node);
    final world = widget.terrain;
    final tiles = _openedTiles = world.openTiles();
    final selector = TerrainLodSelector(
      frame: _frame,
      roots: tiles.roots,
      maxZoom: world.maxZoom,
      fineLevels: world.fineLevels,
      maxLive: _budget.value,
    );
    final terrain = TerrainStreamer(
      scene: scene,
      selector: selector,
      tiles: tiles,
      // Terrain that arrives while the view rests has it draw again.
      onChanged: _wake,
      waterLevel: world.waterLevelM,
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
    if (widget.tools case final tools?) {
      _spots = LakeSpotTracker(
        frame: _frame,
        exaggeration: widget.exaggeration,
        groundOf: terrain.drawnGroundOf,
        spot: tools.spot,
        reading: tools.spotReading,
      );
      _measure = LakeMeasureTracker(
        frame: _frame,
        exaggeration: widget.exaggeration,
        groundOf: terrain.drawnGroundOf,
        tools: tools,
      );
      for (final changed in [tools.spot, tools.measure, tools.cursor]) {
        changed.addListener(_wake);
      }
    }
    camera.groundAt = terrain.groundAt;
    chart.groundAt = terrain.groundAt;
    _budget.vsyncMs = TileBudget.periodFor(
      View.of(context).display.refreshRate,
    );
    // Ready only once terrain shows (see _onTick): before that the page
    // keeps its spinner, and tiles that keep failing are reported.
    setState(() {
      _scene = scene;
      _terrain = terrain;
      _paths = paths;
      _cameraComponent = cameraComponent;
    });
    _openedTiles = null;
    _applyView();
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
    // The measurement below takes some of the height: no reason to jump.
    if (widget.tools?.measure.value != null) return;
    _startAspect = _viewport.aspectRatio;
    refitLakeStart(
      camera,
      _frame,
      widget.terrain.bounds,
      aspect: _startAspect,
      atFocus: widget.focus != null,
      ceiling: widget.terrain.ceilingM,
    );
  }

  @override
  void didHaveMemoryPressure() {
    _budget.memoryWarning();
    _terrain
      ?..selector.maxLive = _budget.value
      ..releaseKept();
    _wake();
  }

  void _setStatus(LakeViewStatus status) {
    if (!mounted || _status == status) return;
    setState(() => _status = status);
    widget.onStatus?.call(status);
  }

  @override
  void didUpdateWidget(LakeTerrainView old) {
    super.didUpdateWidget(old);
    // Whatever changed (a playback's position, the look, the paths) shows
    // only once a frame applied it. The build that follows starts drawing.
    _resume();
    _applyControls();
    if (old.chart != widget.chart) _switchCamera();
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
    WidgetsBinding.instance.removeObserver(this);
    _retry?.cancel();
    _flight?.onInput = null;
    _chart?.onInput = null;
    _available.stop();
    widget.homeRequests?.removeListener(_goHome);
    widget.flyRequests?.removeListener(_fly);
    widget.tools?.north.removeListener(_turnNorth);
    if (widget.tools case final tools?) {
      for (final changed in [tools.spot, tools.measure, tools.cursor]) {
        changed.removeListener(_wake);
      }
    }
    _spots?.dispose();
    _measure?.dispose();
    _paths?.dispose();
    _openedTiles?.close();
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
    if (!widget.chart) _refitStart(camera);
    // The camera first, so the tiles, the markers and the drawn frame all
    // use the same pose.
    camera
      ..advanceFlight(dt)
      ..update(dt);
    t.update(
      eye: camera.detailEye,
      viewportHeight: _viewport.height,
      fovY: _projection.fovRadiansY,
    );
    t.applyReady();
    // The update may have changed which tiles are drawn.
    camera.constrain();
    final tilesLoading = widget.tilesLoading,
        loading = t.busy || t.sourceLoading;
    if (tilesLoading != null && tilesLoading.value != loading) {
      tilesLoading.value = loading;
    }
    final cameraComponent = _cameraComponent;
    if (cameraComponent != null) {
      _paths?.update(cameraComponent.toCamera(), _viewport);
    }
    if (_status != LakeViewStatus.ready) {
      switch (t.firstView) {
        case FirstViewState.drawn:
          _setStatus(LakeViewStatus.ready);
        case FirstViewState.empty:
          _setStatus(LakeViewStatus.empty);
        case FirstViewState.stalled:
          _setStatus(LakeViewStatus.failed);
        case FirstViewState.loading:
          break;
      }
    }
    widget.tools?.heading.value = LakeHeading.of(camera.forward);
    _spots?.update(camera);
    _measure?.update(camera);
    widget.chartScale?.value = camera is LakeChartCameraController
        ? camera.metersPerPixel
        : null;
    final pose = (camera.position, camera.forward);
    final moved = pose != _lastPose || camera.flying;
    _lastPose = pose;
    if (moved && _steered) t.cameraAt(camera.position, camera.forward);
    final budgetChanged = _budget.frame(
      dt * 1000,
      rssBytes: ProcessInfo.currentRss,
      limiting: t.limiting,
      moved: moved,
      availableBytes: _available.bytes,
    );
    if (budgetChanged) t.selector.maxLive = _budget.value;
    if (!_markerPlacement.isEmpty) {
      final positions = LakeMarkerLayer.onScreen(
        _markerPlacement.project(camera.project, groundAt: t.groundAt),
        _viewport,
      );
      // A new list alone would rebuild every marker while nothing moves.
      if (!listEquals(positions, _markerPositions.value)) {
        _markerPositions.value = positions;
      }
    }
    if (!_demand.frame(
      dt,
      changed: moved || t.busy || budgetChanged || !_budget.judged,
    )) {
      _rest(t);
    }
  }

  /// While measuring, a tap on a marker of [layer] measures to it instead of
  /// opening it: a wreck is often where the line should end.
  Widget _whileNotMeasuring(Widget layer) {
    final tools = widget.tools;
    return tools == null
        ? layer
        : ValueListenableBuilder(
            valueListenable: tools.measure,
            builder: (context, measure, child) =>
                IgnorePointer(ignoring: measure != null, child: child),
            child: layer,
          );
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
        if (constraints.biggest != _viewport) {
          _viewport = constraints.biggest;
          _resume(); // a turned or resized view fits its start pose anew
        }
        // The markers inside the input: the wheel, a drag or a pinch that
        // starts on one still moves the camera, and a tap opens the site.
        return LakePointerInput(
          camera: camera,
          insideScrollingPage: widget.insideScrollingPage,
          child: Stack(
            fit: StackFit.expand,
            children: [
              LakeSpotInput(
                onPress: (at) => _pressGround(camera, at),
                onTap: _tapGround,
                onHover: (at) => _spots?.hover(camera, at),
                child: SceneView(scene, autoTick: _drawing, onTick: _onTick),
              ),
              if (widget.markers.isNotEmpty)
                _whileNotMeasuring(
                  LakeMarkerLayer(
                    markers: widget.markers,
                    positions: _markerPositions,
                    builder: widget.markerBuilder,
                    onFeatureTap: widget.onFeatureTap,
                  ),
                ),
              if (_measure case final measure?)
                LakeMeasureLayer(
                  onScreen: measure.onScreen,
                  onMove: (index, to) => _moveMeasured(camera, index, to),
                  onMoveLevel: (index, to) => _moveLevel(camera, index, to),
                  onTakeLevel: measure.holdLevel,
                ),
              if ((_spots, widget.spotBuilder) case (
                final spots?,
                final builder?,
              ))
                LakeSpotLayer(spots: spots, builder: builder),
            ],
          ),
        );
      },
    );
  }
}
