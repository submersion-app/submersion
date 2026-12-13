import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/theme/app_colors.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/maps/presentation/widgets/locked_map_scroll_passthrough.dart';
import 'package:submersion/features/maps/presentation/widgets/map_attribution.dart';
import 'package:submersion/features/maps/presentation/widgets/map_interaction_options.dart';
import 'package:submersion/features/maps/presentation/widgets/submersion_map_layers.dart';

/// The fill a site row's text colours are chosen against over its map: the
/// darkening below makes it read as near black.
const Color kSiteMapBackgroundTextBase = AppColors.mapScrim;

/// A site row's content over a static map of the site, darkened towards the
/// bottom so the row's light text reads over any tiles.
///
/// A trackpad scroll over the map scrolls the list rather than zooming it
/// (#3156), so the map is locked and passes scrolls through.
class SiteMapBackground extends StatelessWidget {
  const SiteMapBackground({
    super.key,
    required this.location,
    required this.child,
  });

  final GeoPoint location;
  final Widget child;

  static const double _zoom = 13;
  static const List<double> _scrimAlphas = [0.4, 0.5, 0.7, 0.85];

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: LockedMapScrollPassthrough(
            child: LockedMapInteraction(
              builder: (locked) => FlutterMap(
                options: MapOptions(
                  initialCenter: LatLng(location.latitude, location.longitude),
                  initialZoom: _zoom,
                  interactionOptions: locked,
                ),
                children: const [
                  SubmersionMapLayers(overlays: MapOverlayScope.none),
                  MapAttribution(overlays: MapOverlayScope.none),
                ],
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0.0, 0.3, 0.7, 1.0],
                colors: [
                  for (final alpha in _scrimAlphas)
                    kSiteMapBackgroundTextBase.withValues(alpha: alpha),
                ],
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}
