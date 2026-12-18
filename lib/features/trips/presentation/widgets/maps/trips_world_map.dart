import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/maps/presentation/providers/map_tile_providers.dart';
import 'package:submersion/features/maps/presentation/widgets/locked_map_scroll_passthrough.dart';
import 'package:submersion/features/maps/presentation/widgets/map_attribution.dart';
import 'package:submersion/features/maps/presentation/widgets/map_corner_controls.dart';
import 'package:submersion/features/maps/presentation/widgets/map_interaction_options.dart';
import 'package:submersion/features/maps/presentation/widgets/submersion_map_layers.dart';
import 'package:submersion/features/maps/presentation/widgets/trackpad_zoom_map.dart';
import 'package:submersion/features/maps/presentation/widgets/world_camera_fit.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/entities/trip_map_point.dart';
import 'package:submersion/features/trips/domain/services/trip_map_geometry.dart';
import 'package:submersion/features/trips/presentation/widgets/maps/trip_map_pins.dart';
import 'package:submersion/features/trips/presentation/widgets/maps/trip_pin_group_sheet.dart';
import 'package:submersion/features/trips/presentation/widgets/story/day_map_pin_groups.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A trip with places, pinned at its anchor.
typedef _TripPin = ({Trip trip, LatLng anchor});

/// A world map of the trips (issue #5886): one pin per trip that has a place,
/// at the centre of its places. Pins that would overlap share one badge with
/// their count, which lists those trips to choose from.
///
/// In the Trips list it is locked: a drag over it scrolls the list and pins
/// stay tappable; [onExpand] adds the full screen button. [interactive] is
/// the full screen map, which pans, zooms and carries the layers control.
class TripsWorldMap extends ConsumerStatefulWidget {
  const TripsWorldMap({
    super.key,
    required this.trips,
    required this.points,
    required this.today,
    required this.onTripTap,
    this.selectedTripId,
    this.onExpand,
    this.interactive = false,
  });

  /// The trips the list shows, in its order.
  final List<Trip> trips;

  /// Every trip's places, keyed by trip id.
  final Map<String, List<TripMapPoint>> points;

  /// The day the list splits upcoming from past trips by.
  final DateTime today;
  final ValueChanged<Trip> onTripTap;
  final String? selectedTripId;
  final VoidCallback? onExpand;
  final bool interactive;

  /// A diver with one trip sees a region, not a street.
  static const double maxFitZoom = 6;

  /// Zoomed out further, the world shrinks to a strip: the full screen map
  /// stops here.
  static const double minZoom = 1;

  /// The width of the whole world at zoom 0, in pixels.
  static const double worldWidthAtZoomZero = 256;

  /// The furthest a map [width] across may zoom out: to one whole world
  /// across it, so a diver who has dived on every ocean sees every pin on a
  /// locked map without the world repeating in the frame.
  static double minZoomToFill(double width) => width <= worldWidthAtZoomZero
      ? 0
      : math.log(width / worldWidthAtZoomZero) / math.ln2;

  /// Pins nearer than this many pixels share a badge, as the day map's do: a
  /// dot inside a 48 pixel hit box, so nearer than this a tap aimed at one
  /// can land in its neighbour's box.
  static const double groupRadius = 32;

  @override
  ConsumerState<TripsWorldMap> createState() => _TripsWorldMapState();
}

class _TripsWorldMapState extends ConsumerState<TripsWorldMap> {
  final MapController _controller = MapController();

  List<_TripPin> _pins = const [];

  @override
  void initState() {
    super.initState();
    _pins = _pinsOf(widget);
  }

  @override
  void didUpdateWidget(TripsWorldMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    final pins = _pinsOf(widget);
    final moved = !const ListEquality<LatLng>().equals(
      [for (final p in _pins) p.anchor],
      [for (final p in pins) p.anchor],
    );
    _pins = pins;
    // A filter that changes which trips show frames the new set.
    if (moved && pins.isNotEmpty) {
      _controller.fitCamera(_fit(ref.read(mapTileMaxZoomProvider)));
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  static List<_TripPin> _pinsOf(TripsWorldMap widget) => [
    for (final trip in widget.trips)
      if (tripMapAnchor(widget.points[trip.id] ?? const []) case final anchor?)
        (trip: trip, anchor: anchor),
  ];

  bool _upcoming(Trip trip) => !trip.hasDates || !trip.endsBefore(widget.today);

  WorldCameraFit _fit(double maxZoom) => WorldCameraFit(
    points: [for (final p in _pins) p.anchor],
    padding: const EdgeInsets.all(Spacing.s32),
    maxZoom: maxZoom < TripsWorldMap.maxFitZoom
        ? maxZoom
        : TripsWorldMap.maxFitZoom,
    singlePointZoom: TripsWorldMap.maxFitZoom,
  );

  /// The pins at [camera]'s zoom: one per trip, or one badge for trips whose
  /// pins would overlap on screen.
  List<Marker> _markers(MapCamera camera) {
    final groups = groupNearbyPins(
      [for (final p in _pins) camera.projectAtZoom(p.anchor)],
      radius: TripsWorldMap.groupRadius,
      worldWidth: camera.getWorldWidthAtZoom(),
    );
    return [
      for (final group in groups)
        Marker(
          point: _pins[group.first].anchor,
          width: 48,
          height: 48,
          child: group.length == 1
              ? _TripPinButton(
                  trip: _pins[group.single].trip,
                  upcoming: _upcoming(_pins[group.single].trip),
                  selected:
                      _pins[group.single].trip.id == widget.selectedTripId,
                  onTap: () => widget.onTripTap(_pins[group.single].trip),
                )
              : _TripGroupButton(
                  trips: [for (final i in group) _pins[i].trip],
                  upcoming: group.any((i) => _upcoming(_pins[i].trip)),
                  selected: group.any(
                    (i) => _pins[i].trip.id == widget.selectedTripId,
                  ),
                  onChoose: widget.onTripTap,
                ),
        ),
    ];
  }

  /// The map's size, read as it lays out: its zoom floor.
  Size _size = const Size.square(TripsWorldMap.worldWidthAtZoomZero);

  double get _minZoom {
    final fill = TripsWorldMap.minZoomToFill(_size.width);
    return widget.interactive ? math.max(TripsWorldMap.minZoom, fill) : fill;
  }

  Widget _withTrackpad(double maxZoom, Widget map) => widget.interactive
      ? TrackpadZoomMap(
          controller: _controller,
          minZoom: TripsWorldMap.minZoom,
          maxZoom: maxZoom,
          child: map,
        )
      : LockedMapScrollPassthrough(child: map);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final maxZoom = ref.watch(mapTileMaxZoomProvider);
    final overlays = widget.interactive
        ? MapOverlayScope.all
        : MapOverlayScope.none;
    return Semantics(
      label: l10n.trips_worldMap_semantics,
      child: Stack(
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.hasBoundedWidth && constraints.hasBoundedHeight) {
                _size = constraints.biggest;
              }
              return _withTrackpad(
                maxZoom,
                LockedMapInteraction(
                  builder: (locked) => FlutterMap(
                    mapController: _controller,
                    options: MapOptions(
                      initialCameraFit: _pins.isEmpty ? null : _fit(maxZoom),
                      minZoom: _minZoom,
                      maxZoom: maxZoom,
                      // No stop at the poles, unlike the app's other world
                      // maps: a tall phone page zoomed out to show every trip
                      // is taller than the world, and a pole stop would then
                      // refuse the fit outright, leaving no trip on screen. A
                      // band of background above and below costs less.
                      cameraConstraint: const CameraConstraint.unconstrained(),
                      interactionOptions: widget.interactive
                          ? northUpMapInteraction()
                          : locked,
                    ),
                    children: [
                      SubmersionMapLayers(overlays: overlays),
                      // Its own builder, so a pan or zoom regroups the pins
                      // without rebuilding the tiles.
                      Builder(
                        builder: (context) => MarkerLayer(
                          markers: _markers(MapCamera.of(context)),
                        ),
                      ),
                      MapAttribution(overlays: overlays),
                    ],
                  ),
                ),
              );
            },
          ),
          if (widget.interactive || widget.onExpand != null)
            PositionedDirectional(
              top: Spacing.s4,
              end: Spacing.s4,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.interactive) const MapCornerControls(),
                  if (widget.onExpand != null)
                    Material(
                      color: colorScheme.surface.withValues(alpha: 0.85),
                      shape: const CircleBorder(),
                      child: IconButton(
                        key: const Key('trips-world-map-expand'),
                        tooltip: l10n.trips_story_dayMap_expand,
                        icon: const Icon(Icons.fullscreen),
                        onPressed: widget.onExpand,
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

IconData _glyphOf(Trip trip) =>
    trip.isLiveaboard ? Icons.sailing : Icons.flight_takeoff;

/// One trip's pin: a button of its own, named for the trip, so a screen
/// reader can find and press it among the others.
class _TripPinButton extends StatelessWidget {
  const _TripPinButton({
    required this.trip,
    required this.upcoming,
    required this.selected,
    required this.onTap,
  });

  final Trip trip;
  final bool upcoming;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    selected: selected,
    label: trip.name,
    onTap: onTap,
    excludeSemantics: true,
    child: GestureDetector(
      key: Key('trips-world-map-pin-${trip.id}'),
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Center(
        child: TripMapDot(
          upcoming: upcoming,
          glyph: _glyphOf(trip),
          emphasized: selected,
        ),
      ),
    ),
  );
}

/// Trips whose pins would overlap, as one badge: tapping it lists them.
class _TripGroupButton extends StatelessWidget {
  const _TripGroupButton({
    required this.trips,
    required this.upcoming,
    required this.selected,
    required this.onChoose,
  });

  final List<Trip> trips;
  final bool upcoming;
  final bool selected;
  final ValueChanged<Trip> onChoose;

  @override
  Widget build(BuildContext context) {
    void open() =>
        showTripPinGroupSheet(context, trips: trips, onChoose: onChoose);
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: context.l10n.trips_worldMap_tripGroup(trips.length),
      onTap: open,
      excludeSemantics: true,
      child: GestureDetector(
        key: Key('trips-world-map-group-${trips.first.id}'),
        onTap: open,
        behavior: HitTestBehavior.opaque,
        child: Center(
          child: TripMapCountBadge(
            count: trips.length,
            child: TripMapDot(upcoming: upcoming, emphasized: selected),
          ),
        ),
      ),
    );
  }
}
