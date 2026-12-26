import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/features/maps/presentation/widgets/map_compass_button.dart';
import 'package:submersion/features/maps/presentation/widgets/map_layers_button.dart';
import 'package:submersion/features/maps/presentation/widgets/my_location_button.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The icon every map's fit-all button shows: a focus frame, "fit these into
/// view". Four outward arrows read as full screen, which fit-all is not.
const IconData kFitAllIcon = Icons.center_focus_weak;

/// The standard column of on-map buttons: the map style switcher, then Show
/// my location when the map asks for it, with the reset-to-north compass
/// below them when the map can rotate.
///
/// The always-visible buttons take the top slots; the compass is invisible
/// while the map is north-up, so placing it above them would leave an empty
/// gap. Wrap it in a [Positioned] in the [Stack] that hosts the map.
class MapCornerControls extends StatelessWidget {
  const MapCornerControls({
    super.key,
    this.controller,
    this.onLocated,
    this.layersButton,
    this.onFitAll,
    this.moreButton,
  });

  /// The map's controller, which the compass steers. Null for a map that has
  /// no compass.
  final MapController? controller;

  /// Adds a Show my location button that hands the device's fix here, for a
  /// map whose app bar has no room for one (#4808). Null leaves it out.
  final ValueChanged<LatLng>? onLocated;

  /// Replaces the standard layers menu button, for a map that shows the
  /// basemap and chart overlay controls somewhere else. The architecture
  /// guard still counts this column as the map's style switcher.
  final Widget? layersButton;

  /// Adds a fit-all button under the layers button.
  final VoidCallback? onFitAll;

  /// A button of the map's own, below Show my location, for a map whose app
  /// bar has no room for it. Null leaves it out.
  final Widget? moreButton;

  @override
  Widget build(BuildContext context) {
    final controller = this.controller;
    final onLocated = this.onLocated;
    final onFitAll = this.onFitAll;
    final moreButton = this.moreButton;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        layersButton ?? const MapLayersButton(),
        if (onFitAll != null) ...[
          const SizedBox(height: 8),
          MapRoundControl(
            child: IconButton(
              iconSize: 22,
              tooltip: context.l10n.diveLog_map_tooltip_fitAllSites,
              icon: const Icon(kFitAllIcon),
              onPressed: onFitAll,
            ),
          ),
        ],
        if (onLocated != null) ...[
          const SizedBox(height: 8),
          MapRoundControl(
            child: MyLocationButton(onLocated: onLocated, iconSize: 22),
          ),
        ],
        if (moreButton != null) ...[
          const SizedBox(height: 8),
          MapRoundControl(child: moreButton),
        ],
        if (controller != null) ...[
          const SizedBox(height: 8),
          MapCompassButton(controller: controller),
        ],
      ],
    );
  }
}

/// The round, raised face [MapLayersButton] and [MapCompassButton] wear, so a
/// button set among them reads as part of the same column. Public so a map
/// can build its own layers button in the same face.
class MapRoundControl extends StatelessWidget {
  const MapRoundControl({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surface,
      elevation: 2,
      shape: CircleBorder(side: BorderSide(color: colorScheme.outlineVariant)),
      clipBehavior: Clip.antiAlias,
      child: SizedBox.square(dimension: 44, child: child),
    );
  }
}
