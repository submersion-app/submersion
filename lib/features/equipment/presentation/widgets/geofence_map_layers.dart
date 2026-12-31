import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/geo_math.dart';
import 'package:submersion/features/maps/data/services/tile_cache_service.dart';
import 'package:submersion/features/maps/presentation/providers/map_tile_providers.dart';
import 'package:submersion/features/maps/presentation/widgets/map_camera_animator.dart';

/// Metres in one degree of latitude.
const double _metersPerDegree = 111320;

/// The northern, eastern, southern and western edges of a circle of
/// [radiusMeters] around [center], for framing the camera on it. Latitudes
/// stop short of the poles, where Web Mercator ends.
List<LatLng> geofenceExtentPoints(LatLng center, double radiusMeters) {
  final dLat = radiusMeters / _metersPerDegree;
  final dLon = _halfWidthDegrees(center, radiusMeters);
  return [
    LatLng(math.min(85.0, center.latitude + dLat), center.longitude),
    LatLng(center.latitude, normalizeLongitude(center.longitude + dLon)),
    LatLng(math.max(-85.0, center.latitude - dLat), center.longitude),
    LatLng(center.latitude, normalizeLongitude(center.longitude - dLon)),
  ];
}

/// Degrees of longitude from the centre of a circle of [radiusMeters] to its
/// eastern (or western) edge, at most half the globe.
double _halfWidthDegrees(LatLng center, double radiusMeters) {
  final cosLat = math.cos(center.latitude * math.pi / 180).abs();
  return cosLat < 1e-6
      ? 180.0
      : math.min(180.0, radiusMeters / (_metersPerDegree * cosLat));
}

/// The point on the circle of [radiusMeters] around [center] due east of it,
/// where the editor's resize handle sits. Its longitude is left past 180
/// rather than wrapped, so near the date line the handle stays in the same
/// world copy as the centre: wrapped, it would project a whole world away
/// from the circle it resizes.
LatLng geofenceEdgePoint(LatLng center, double radiusMeters) => LatLng(
  center.latitude,
  center.longitude + _halfWidthDegrees(center, radiusMeters),
);

/// The camera that frames every circle in [fences], each a centre and a
/// radius in metres. Null when there are none.
CameraFit? geofencesCameraFit(Iterable<(LatLng, double)> fences) =>
    MapCameraAnimator.fitAllCameraFit([
      for (final (center, radius) in fences)
        ...geofenceExtentPoints(center, radius),
    ], padding: const EdgeInsets.all(Spacing.s24));

/// A key that changes whenever any of [fences] (each a centre and a radius
/// in metres) does, for a map that frames them once. Built from the values
/// themselves: LatLng's hash adds latitude and longitude, so a centre at
/// (a, b) and one at (b, a) would share a hash.
Key geofencesKey(Iterable<(LatLng, double)> fences) => ValueKey(
  [
    for (final (center, radius) in fences)
      '${center.latitude},${center.longitude},$radius',
  ].join(';'),
);

/// A geofence's circle, drawn to scale in metres.
CircleMarker geofenceCircle(
  ColorScheme scheme,
  LatLng center,
  double radiusMeters,
) => CircleMarker(
  point: center,
  radius: radiusMeters,
  useRadiusInMeter: true,
  color: scheme.primary.withValues(alpha: 0.15),
  borderColor: scheme.primary,
  borderStrokeWidth: 2,
);

/// A geofence's centre: a small dot ringed in the surface colour so it shows
/// on any tile style.
Marker geofenceCenterMarker(ColorScheme scheme, LatLng center) => Marker(
  point: center,
  width: 14,
  height: 14,
  child: DecoratedBox(
    decoration: BoxDecoration(
      color: scheme.primary,
      shape: BoxShape.circle,
      border: Border.all(color: scheme.surface, width: 2),
    ),
  ),
);

/// The map tiles in the diver's chosen style, cached like every other map.
class GeofenceTileLayer extends ConsumerWidget {
  const GeofenceTileLayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final urlTemplate = ref.watch(mapTileUrlProvider);
    return TileLayer(
      urlTemplate: urlTemplate,
      userAgentPackageName: 'app.submersion',
      maxZoom: ref.watch(mapTileMaxZoomProvider),
      tileProvider: TileCacheService.instance.tileProviderFor(
        urlTemplate: urlTemplate,
      ),
    );
  }
}
