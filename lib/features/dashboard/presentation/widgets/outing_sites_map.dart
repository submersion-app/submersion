import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/features/maps/presentation/widgets/submersion_map_layers.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dashboard/domain/home_outings.dart';
import 'package:submersion/features/maps/presentation/widgets/map_attribution.dart';

/// A still map of an outing's dive sites, a pin for each, for the cover of
/// an outing card with no photo. Built like the dive details header's map:
/// the app's tile layer, the diver pin, no interaction, a camera that never
/// moves after it is placed.
class OutingSitesMap extends ConsumerWidget {
  /// At least one site.
  final List<OutingSite> sites;

  const OutingSitesMap({required this.sites, super.key});

  /// The zoom for a single site, the dive details header's.
  static const double singleSiteZoom = 12;

  /// Room around the pins: the sides, the top, and the fade into the card's
  /// text strip at the bottom.
  static const EdgeInsets sitesPadding = EdgeInsets.fromLTRB(36, 30, 36, 52);

  /// The camera that shows every one of [points] (at least one) in a map
  /// of [size]: the single-site view for one site, or for a size with
  /// nothing to frame in, otherwise all of them framed with [sitesPadding],
  /// no closer than a single site shows.
  ///
  /// Worked out before the map is built, so the map starts on it and never
  /// moves. `MapOptions.initialCameraFit` would move the camera after the
  /// first frame instead, and this map shows its tiles at once: a tile that
  /// comes straight from the image cache (a postcard swiped away and back)
  /// makes flutter_map prune against the camera of the layer's last build,
  /// which discards the tiles of the framed view it just loaded. A map that
  /// never moves never asks for them again (issue #5442; the same race as
  /// the dive details header's map, issue #3285).
  @visibleForTesting
  static ({LatLng center, double zoom}) cameraFor(
    List<LatLng> points,
    Size size,
  ) {
    assert(points.isNotEmpty, 'An outing map shows at least one site');
    final single = (center: points.first, zoom: singleSiteZoom);
    if (points.length < 2 || size.isEmpty || !size.isFinite) return single;
    final start = MapCamera.initialCamera(
      MapOptions(initialCenter: points.first, initialZoom: singleSiteZoom),
    ).withNonRotatedSize(size);
    final fitted = CameraFit.bounds(
      bounds: LatLngBounds.fromPoints(points),
      padding: sitesPadding,
      maxZoom: singleSiteZoom,
    ).fit(start);
    return (center: fitted.center, zoom: fitted.zoom);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final points = [for (final s in sites) LatLng(s.latitude, s.longitude)];
    if (points.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        // No size yet: nothing to frame and nothing to show. The map is
        // built once there is one, already framed.
        if (size.isEmpty || !size.isFinite) return const SizedBox.shrink();
        final camera = cameraFor(points, size);
        return FlutterMap(
          options: MapOptions(
            initialCenter: camera.center,
            initialZoom: camera.zoom,
            backgroundColor: scheme.primaryContainer,
            interactionOptions: const InteractionOptions(
              flags: InteractiveFlag.none,
            ),
          ),
          children: [
            // The camera never moves (see [cameraFor]), so tiles may show
            // at once, and a postcard swiped back shows its map without
            // a blink.
            const SubmersionMapLayers(
              overlays: MapOverlayScope.none,
              tileDisplay: TileDisplay.instantaneous(),
            ),
            MarkerLayer(
              markers: [
                for (final p in points)
                  Marker(
                    point: p,
                    width: 22,
                    height: 22,
                    child: _SitePin(
                      color: scheme.primary,
                      ring: scheme.onPrimary,
                    ),
                  ),
              ],
            ),
            const MapAttribution(overlays: MapOverlayScope.none),
          ],
        );
      },
    );
  }
}

/// The diver pin the app's site maps use, a little smaller for a card.
class _SitePin extends StatelessWidget {
  final Color color;
  final Color ring;

  const _SitePin({required this.color, required this.ring});

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(color: ring, width: 2),
    ),
    child: Center(child: Icon(Icons.scuba_diving, size: 11, color: ring)),
  );
}
