import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/maps/presentation/widgets/map_interaction_options.dart';
import 'package:submersion/features/maps/presentation/widgets/submersion_map_layers.dart';
import 'package:submersion/features/maps/presentation/widgets/world_camera_fit.dart';
import 'package:submersion/features/trips/domain/entities/trip_map_point.dart';
import 'package:submersion/features/trips/domain/services/trip_map_geometry.dart';
import 'package:submersion/features/trips/presentation/widgets/maps/trip_map_pins.dart';

/// A trip card's small map (issue #5886): the trip's places on the basemap
/// in the card's leading slot. Decoration only: the card's own label already
/// names the trip, and a tap on it is the card's.
///
/// Tiles load as the card scrolls into view. Without them (offline, a region
/// never seen) it shows the map's background with its dots, never a spinner.
class TripCardMap extends StatelessWidget {
  const TripCardMap({super.key, required this.points, required this.upcoming});

  final List<TripMapPoint> points;

  /// Dots in the colour of a trip still to come.
  final bool upcoming;

  /// The leading slot's width on a detailed trip card.
  static const double size = 48;

  /// Low, so trips to one region share basemap tiles and a single site still
  /// shows its coastline rather than a patch of sea; the reasoning the GPS
  /// track thumbnails give for theirs.
  static const double maxZoom = 10;

  /// The dot of one place: small enough that a liveaboard's thirty sites
  /// still read as separate places.
  static const double _dotSize = 8;

  @override
  Widget build(BuildContext context) {
    final pins = tripMapPinPoints(points);
    final latLngs = [for (final p in pins) LatLng(p.latitude, p.longitude)];
    return RepaintBoundary(
      child: SizedBox.square(
        dimension: size,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(Radii.r8),
          child: IgnorePointer(
            child: ExcludeSemantics(
              // The app's locked options: no gestures, and no keyboard focus,
              // so a list of cards is not a Tab stop per map.
              child: LockedMapInteraction(
                builder: (locked) => FlutterMap(
                  // flutter_map applies its initial fit once: new places make
                  // a new map, framed on them.
                  key: ValueKey(Object.hashAll(latLngs)),
                  options: MapOptions(
                    initialCameraFit: WorldCameraFit(
                      points: latLngs,
                      padding: const EdgeInsets.all(Spacing.s6),
                      maxZoom: maxZoom,
                      singlePointZoom: maxZoom,
                    ),
                    maxZoom: maxZoom,
                    interactionOptions: locked,
                  ),
                  children: [
                    const SubmersionMapLayers(
                      overlays: MapOverlayScope.none,
                      maxZoomOverride: maxZoom,
                    ),
                    MarkerLayer(
                      markers: [
                        for (final point in latLngs)
                          Marker(
                            point: point,
                            width: _dotSize,
                            height: _dotSize,
                            child: TripMapDot(
                              upcoming: upcoming,
                              size: _dotSize,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
