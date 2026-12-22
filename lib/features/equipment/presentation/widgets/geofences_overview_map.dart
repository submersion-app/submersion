import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_set_geofence.dart';
import 'package:submersion/features/equipment/presentation/widgets/geofence_map_layers.dart';
import 'package:submersion/features/maps/presentation/widgets/locked_map_scroll_passthrough.dart';
import 'package:submersion/features/maps/presentation/widgets/map_attribution.dart';
import 'package:submersion/features/maps/presentation/widgets/map_interaction_options.dart';

/// Every one of a set's [fences] drawn to scale on one map, on the set's
/// detail page (issue #5380). The camera frames all the circles once; the
/// map does not pan or zoom, as it sits in a scrolling page and the fences
/// are changed in the editor.
class GeofencesOverviewMap extends StatelessWidget {
  final List<EquipmentSetGeofence> fences;

  const GeofencesOverviewMap({super.key, required this.fences});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final circles = [
      for (final f in fences) (LatLng(f.latitude, f.longitude), f.radiusMeters),
    ];
    return ClipRRect(
      borderRadius: BorderRadius.circular(Radii.r12),
      // A trackpad scroll over the locked map still scrolls the page.
      child: LockedMapScrollPassthrough(
        child: LockedMapInteraction(
          builder: (locked) => FlutterMap(
            // A changed fence is a new map, framed afresh.
            key: geofencesKey(circles),
            options: MapOptions(
              initialCameraFit: geofencesCameraFit(circles),
              interactionOptions: locked,
            ),
            children: [
              const GeofenceTileLayer(),
              CircleLayer(
                circles: [
                  for (final (center, radius) in circles)
                    geofenceCircle(scheme, center, radius),
                ],
              ),
              MarkerLayer(
                markers: [
                  for (final (center, _) in circles)
                    geofenceCenterMarker(scheme, center),
                ],
              ),
              const MapAttribution(),
            ],
          ),
        ),
      ),
    );
  }
}
