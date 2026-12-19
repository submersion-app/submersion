import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/maps/presentation/providers/map_tile_providers.dart';
import 'package:submersion/features/maps/presentation/widgets/locked_map_scroll_passthrough.dart';
import 'package:submersion/features/maps/presentation/widgets/map_attribution.dart';
import 'package:submersion/features/maps/presentation/widgets/map_corner_controls.dart';
import 'package:submersion/features/maps/presentation/widgets/map_interaction_options.dart';
import 'package:submersion/features/maps/presentation/widgets/map_track_style.dart';
import 'package:submersion/features/maps/presentation/widgets/submersion_map_layers.dart';
import 'package:submersion/features/maps/presentation/widgets/trackpad_zoom_map.dart';
import 'package:submersion/features/maps/presentation/widgets/world_camera_fit.dart';
import 'package:submersion/features/trips/domain/entities/trip_map_point.dart';
import 'package:submersion/features/trips/domain/services/trip_map_geometry.dart';
import 'package:submersion/features/trips/presentation/widgets/maps/trip_map_pins.dart';
import 'package:submersion/features/trips/presentation/widgets/story/day_map_pin_groups.dart';

/// A planned trip's places on a map (issue #5886): its wished and planned
/// dive sites as dots, its itinerary stops as flags joined by a dashed line
/// in the order the trip reaches them. Pins that would overlap share one
/// badge with their count.
///
/// Locked in the banner, where the banner itself is the button; on the full
/// screen page it pans and zooms, and its pins answer taps.
class TripPlanMap extends ConsumerStatefulWidget {
  const TripPlanMap({
    super.key,
    required this.points,
    this.interactive = false,
    this.selectedIndex,
    this.onPinTap,
    this.onGroupTap,
    this.selectedLabel,
  });

  final List<TripMapPoint> points;
  final bool interactive;

  /// The pin, by its index in [tripMapPinPoints], whose name shows.
  final int? selectedIndex;

  /// Called with a pin's index.
  final ValueChanged<int>? onPinTap;

  /// Called with the indexes of the pins a badge stands for.
  final ValueChanged<List<int>>? onGroupTap;

  /// Shows the selected pin's name above it.
  final Widget Function(TripMapPoint pin)? selectedLabel;

  static const double minZoom = 2;

  /// A lone site gets a close view rather than a dot in an ocean.
  static const double singlePointZoom = 11;

  /// Pins nearer than this many pixels share a badge.
  static const double groupRadius = 28;

  /// A site's dot: small, so a liveaboard's thirty sites stay apart.
  static const double siteDotSize = 16;

  /// The route's width, under its dark edge.
  static const double routeWidth = 2;

  @override
  ConsumerState<TripPlanMap> createState() => _TripPlanMapState();
}

/// The route's dashes: a planned route, not a track the boat recorded.
final StrokePattern _routePattern = StrokePattern.dashed(
  segments: const [8, 6],
);

class _TripPlanMapState extends ConsumerState<TripPlanMap> {
  final MapController _controller = MapController();

  @override
  void didUpdateWidget(TripPlanMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The initial fit runs once; a site wished for or a stop added while the
    // map is on screen brings places that must be framed again.
    if (!const ListEquality<TripMapPoint>().equals(
      oldWidget.points,
      widget.points,
    )) {
      _controller.fitCamera(_fit(ref.read(mapTileMaxZoomProvider)));
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  List<TripMapPoint> get _pins => tripMapPinPoints(widget.points);

  static LatLng _latLng(TripMapPoint p) => LatLng(p.latitude, p.longitude);

  WorldCameraFit _fit(double maxZoom) => WorldCameraFit(
    points: [for (final p in _pins) _latLng(p)],
    padding: const EdgeInsets.all(Spacing.s32),
    maxZoom: maxZoom,
    singlePointZoom: TripPlanMap.singlePointZoom,
  );

  Widget _pinVisual(BuildContext context, TripMapPoint pin) => pin.isStop
      ? Icon(
          Icons.flag,
          size: 24,
          color: Theme.of(context).colorScheme.secondary,
          shadows: const [Shadow(blurRadius: 4)],
        )
      : const TripMapDot(upcoming: true, size: TripPlanMap.siteDotSize);

  List<Marker> _markers(BuildContext context, MapCamera camera) {
    final pins = _pins;
    final groups = groupNearbyPins(
      [for (final p in pins) camera.projectAtZoom(_latLng(p))],
      radius: TripPlanMap.groupRadius,
      worldWidth: camera.getWorldWidthAtZoom(),
    );
    final interactive = widget.interactive;
    return [
      for (final group in groups)
        Marker(
          point: _latLng(pins[group.first]),
          width: 48,
          height: 48,
          child: group.length == 1
              ? _PinTarget(
                  key: interactive
                      ? Key('trip-plan-map-pin-${group.single}')
                      : null,
                  label: pins[group.single].label,
                  onTap: interactive
                      ? () => widget.onPinTap?.call(group.single)
                      : null,
                  child: _pinVisual(context, pins[group.single]),
                )
              : _PinTarget(
                  key: interactive
                      ? Key('trip-plan-map-group-${group.first}')
                      : null,
                  label: context.l10n.trips_planMap_placeGroup(group.length),
                  onTap: interactive
                      ? () => widget.onGroupTap?.call(group)
                      : null,
                  child: TripMapCountBadge(
                    count: group.length,
                    child: _pinVisual(context, pins[group.first]),
                  ),
                ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final maxZoom = ref.watch(mapTileMaxZoomProvider);
    final route = [for (final s in tripRouteStops(widget.points)) _latLng(s)];
    final overlays = widget.interactive
        ? MapOverlayScope.all
        : MapOverlayScope.none;
    final selected = widget.selectedIndex;
    final pins = _pins;
    final label = widget.selectedLabel;
    final map = LockedMapInteraction(
      builder: (locked) => FlutterMap(
        mapController: _controller,
        options: MapOptions(
          initialCameraFit: _fit(maxZoom),
          minZoom: TripPlanMap.minZoom,
          maxZoom: maxZoom,
          // No stop at the poles, as on the trips world map: on a page taller
          // than the world at the zoom that frames places continents apart,
          // a pole stop refuses the fit and leaves the map on its default
          // view.
          cameraConstraint: const CameraConstraint.unconstrained(),
          interactionOptions: widget.interactive
              ? northUpMapInteraction()
              : locked,
        ),
        children: [
          SubmersionMapLayers(overlays: overlays),
          if (route.length >= 2)
            PolylineLayer(
              polylines: [
                MapTrackStyle.line(
                  points: route,
                  strokeWidth: TripPlanMap.routeWidth,
                  edge: MapTrackEdge.dark,
                  pattern: _routePattern,
                ),
              ],
            ),
          Builder(
            builder: (context) =>
                MarkerLayer(markers: _markers(context, MapCamera.of(context))),
          ),
          if (label != null && selected != null && selected < pins.length)
            MarkerLayer(
              markers: [
                Marker(
                  point: _latLng(pins[selected]),
                  width: 200,
                  height: 72,
                  alignment: Alignment.topCenter,
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: label(pins[selected]),
                  ),
                ),
              ],
            ),
          MapAttribution(overlays: overlays),
        ],
      ),
    );
    if (!widget.interactive) return LockedMapScrollPassthrough(child: map);
    return Stack(
      children: [
        TrackpadZoomMap(
          controller: _controller,
          minZoom: TripPlanMap.minZoom,
          maxZoom: maxZoom,
          child: map,
        ),
        const PositionedDirectional(
          top: Spacing.s4,
          end: Spacing.s4,
          child: MapCornerControls(),
        ),
      ],
    );
  }
}

/// A pin, or a badge of pins: a button on the full screen map, plain
/// decoration in the banner (which is a button as a whole).
class _PinTarget extends StatelessWidget {
  const _PinTarget({
    super.key,
    required this.label,
    required this.onTap,
    required this.child,
  });

  final String label;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final onTap = this.onTap;
    if (onTap == null) return Center(child: child);
    return Semantics(
      container: true,
      button: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Center(child: child),
      ),
    );
  }
}
