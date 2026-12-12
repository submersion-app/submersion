import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/domain/services/geofence_radius_scale.dart';
import 'package:submersion/features/equipment/presentation/widgets/geofence_map_layers.dart';
import 'package:submersion/features/maps/presentation/providers/map_tile_providers.dart';
import 'package:submersion/features/maps/presentation/widgets/map_attribution.dart';
import 'package:submersion/features/maps/presentation/widgets/map_corner_controls.dart';
import 'package:submersion/features/maps/presentation/widgets/trackpad_zoom_map.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/maps/presentation/widgets/map_interaction_options.dart';

/// The geofence editor's map (issue #5380): the fence's centre and its
/// circle, drawn to scale. Tapping the map moves the centre and dragging the
/// handle on the circle's eastern edge resizes it; both are reported through
/// [onCenterChanged] and [onRadiusChanged], and the parent passes the new
/// values back in.
///
/// The camera frames the circle when the map opens and again each time
/// [fitGeneration] changes, which the editor bumps when the centre jumps
/// somewhere new (a site, a dropped pin) or the slider is let go. A tap or a
/// handle drag leaves the camera alone, since the diver is looking at it.
class GeofenceEditMap extends ConsumerStatefulWidget {
  final LatLng? center;
  final double radiusMeters;
  final int fitGeneration;
  final ValueChanged<LatLng> onCenterChanged;
  final ValueChanged<double> onRadiusChanged;

  const GeofenceEditMap({
    super.key,
    required this.center,
    required this.radiusMeters,
    required this.fitGeneration,
    required this.onCenterChanged,
    required this.onRadiusChanged,
  });

  @override
  ConsumerState<GeofenceEditMap> createState() => _GeofenceEditMapState();
}

class _GeofenceEditMapState extends ConsumerState<GeofenceEditMap> {
  /// The world, for a fence with no centre yet.
  static const _worldCenter = LatLng(20, 0);
  static const _worldZoom = 2.0;

  /// The handle's hit box; the visible dot inside it is smaller.
  static const double _handleHitSize = 44;
  static const double _handleDotSize = 24;
  static const double _handleIconSize = 16;

  final _controller = MapController();

  /// Where the finger is during a handle drag, in map-local pixels. Tracked
  /// apart from the handle, which snaps to round radii, so the drag does not
  /// drift from the finger.
  Offset? _dragOffset;

  CameraFit? get _fit {
    final center = widget.center;
    return center == null
        ? null
        : geofencesCameraFit([(center, widget.radiusMeters)]);
  }

  @override
  void didUpdateWidget(GeofenceEditMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.fitGeneration != oldWidget.fitGeneration) {
      // After the frame: the map takes the new layers first, and moving
      // its camera from inside a build would rebuild it mid-build.
      _fitAfterFrame();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _dragTo(MapCamera camera, LatLng center, Offset offset) {
    _dragOffset = offset;
    final point = camera.screenOffsetToLatLng(offset);
    final meters = const Distance().as(LengthUnit.Meter, center, point);
    widget.onRadiusChanged(GeofenceRadiusScale.snap(meters));
  }

  bool get _canGrow => widget.radiusMeters < GeofenceRadiusScale.maxMeters;
  bool get _canShrink => widget.radiusMeters > GeofenceRadiusScale.minMeters;

  /// Ends a handle drag, rebuilt so the handle steps aside again if the
  /// circle is now too small on screen to leave room for it.
  void _endDrag() {
    if (mounted) setState(() => _dragOffset = null);
  }

  /// One screen-reader step of the radius, framed afterwards so the circle
  /// and the handle stay in view.
  void _nudge({required bool up}) {
    widget.onRadiusChanged(
      GeofenceRadiusScale.nudge(widget.radiusMeters, up: up),
    );
    _fitAfterFrame();
  }

  Marker _handle(
    ColorScheme scheme,
    UnitFormatter formatter,
    LatLng center,
  ) => Marker(
    key: const ValueKey('geofence-radius-handle'),
    point: geofenceEdgePoint(center, widget.radiusMeters),
    width: _handleHitSize,
    height: _handleHitSize,
    child: Builder(
      // Kept while a drag is under way: unmounted, it would drop the drag
      // partway through shrinking the circle.
      builder: (context) =>
          _dragOffset != null || _handleFits(MapCamera.of(context), center)
          ? Semantics(
              // Its own node, not merged into the map's.
              container: true,
              label: context.l10n.equipment_geofenceEditor_radiusHandle,
              // A screen reader cannot drag, so it steps the radius like the
              // slider does, and hears the radius as the value.
              // Each action is offered only where it changes the radius.
              value: formatter.formatGeoDistance(widget.radiusMeters),
              increasedValue: _canGrow
                  ? formatter.formatGeoDistance(
                      GeofenceRadiusScale.nudge(widget.radiusMeters, up: true),
                    )
                  : null,
              decreasedValue: _canShrink
                  ? formatter.formatGeoDistance(
                      GeofenceRadiusScale.nudge(widget.radiusMeters, up: false),
                    )
                  : null,
              onIncrease: _canGrow ? () => _nudge(up: true) : null,
              onDecrease: _canShrink ? () => _nudge(up: false) : null,
              child: MouseRegion(
                cursor: SystemMouseCursors.resizeLeftRight,
                // Claims the pointer on touch-down: the map's own drag
                // recognizers accept at a smaller slop than a pan and would
                // otherwise move the map instead of the handle.
                child: RawGestureDetector(
                  behavior: HitTestBehavior.opaque,
                  gestures: {
                    _HandleDragRecognizer:
                        GestureRecognizerFactoryWithHandlers<
                          _HandleDragRecognizer
                        >(
                          () => _HandleDragRecognizer(debugOwner: this),
                          (recognizer) => recognizer
                            ..onStart = (_) {
                              final camera = MapCamera.of(context);
                              _dragOffset = camera.latLngToScreenOffset(
                                geofenceEdgePoint(center, widget.radiusMeters),
                              );
                            }
                            ..onUpdate = (details) {
                              final start = _dragOffset;
                              if (start == null) return;
                              _dragTo(
                                MapCamera.of(context),
                                center,
                                start + details.delta,
                              );
                            }
                            ..onEnd = ((_) => _endDrag())
                            ..onCancel = _endDrag,
                        ),
                  },
                  child: Center(
                    child: Container(
                      width: _handleDotSize,
                      height: _handleDotSize,
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        shape: BoxShape.circle,
                        border: Border.all(color: scheme.surface, width: 2),
                      ),
                      child: Icon(
                        Icons.swap_horiz,
                        size: _handleIconSize,
                        color: scheme.onPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            )
          // Zoomed out until the circle is smaller than the handle, the
          // handle would cover the centre and catch taps meant for the map.
          : const SizedBox.shrink(),
    ),
  );

  /// Whether the circle's radius on screen leaves room for the handle.
  bool _handleFits(MapCamera camera, LatLng center) {
    final edge = geofenceEdgePoint(center, widget.radiusMeters);
    final onScreen =
        camera.latLngToScreenOffset(edge) - camera.latLngToScreenOffset(center);
    return onScreen.distance >= _handleHitSize;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final center = widget.center;
    final fit = _fit;
    return ClipRRect(
      borderRadius: BorderRadius.circular(Radii.r12),
      child: Stack(
        children: [
          Positioned.fill(child: _map(scheme, center, fit)),
          // Map style switcher and Show my location, which centres the fence
          // on the diver. No compass: this map does not rotate.
          Positioned(
            top: Spacing.s8,
            right: Spacing.s8,
            child: MapCornerControls(onLocated: _centerOnDiver),
          ),
        ],
      ),
    );
  }

  /// The fence's centre moved to the device's fix, framed like a site pick.
  void _centerOnDiver(LatLng point) {
    widget.onCenterChanged(point);
    _fitAfterFrame();
  }

  /// Frames the fence once the parent has passed its new values in.
  void _fitAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final fit = _fit;
      if (mounted && fit != null) _controller.fitCamera(fit);
    });
  }

  Widget _map(ColorScheme scheme, LatLng? center, CameraFit? fit) {
    return TrackpadZoomMap(
      controller: _controller,
      child: FlutterMap(
        mapController: _controller,
        options: MapOptions(
          initialCameraFit: fit,
          initialCenter: _worldCenter,
          initialZoom: _worldZoom,
          minZoom: _worldZoom,
          maxZoom: ref.watch(mapTileMaxZoomProvider),
          onTap: (_, point) => widget.onCenterChanged(point),
          interactionOptions: northUpMapInteraction(),
        ),
        children: [
          const GeofenceTileLayer(),
          if (center != null) ...[
            CircleLayer(
              circles: [geofenceCircle(scheme, center, widget.radiusMeters)],
            ),
            MarkerLayer(
              markers: [
                geofenceCenterMarker(scheme, center),
                _handle(scheme, ref.watch(unitFormatterProvider), center),
              ],
            ),
          ],
          const MapAttribution(),
        ],
      ),
    );
  }
}

/// A pan that wins the gesture arena as soon as the pointer lands on the
/// handle, ahead of the map's drag recognizers around it.
class _HandleDragRecognizer extends PanGestureRecognizer {
  _HandleDragRecognizer({super.debugOwner});

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}
