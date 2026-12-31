import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/maps/presentation/widgets/map_compass_button.dart';
import 'package:submersion/features/maps/presentation/widgets/map_layers_button.dart';
import 'package:submersion/features/maps/presentation/widgets/my_location_button.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The icon every map's fit-all button shows: a focus frame, "fit these into
/// view". Four outward arrows read as full screen, which fit-all is not.
const IconData kFitAllIcon = Icons.center_focus_weak;

/// Map height under which a page that also keeps controls along the bottom
/// lays its [MapCornerControls] out in a row: a phone on its side, or half a
/// split screen, once the app bar and the bottom bar have taken their share.
/// A column of two, a stack of two and the action buttons need this much.
const double kLowMapHeight = 320;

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
    this.direction = Axis.vertical,
  });

  /// How far [buttons] of them reach along [direction], for a page that keeps
  /// its own controls clear of them.
  static double extent(int buttons) =>
      buttons * MapRoundControl.side + (buttons - 1) * Spacing.s8;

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

  /// [Axis.horizontal] lays the buttons out in a row, for a map too low for a
  /// column (see [kLowMapHeight]). The layers button keeps its place at the
  /// right-hand end and the others follow to its left, in every language,
  /// since maps keep these controls in the top right corner.
  final Axis direction;

  @override
  Widget build(BuildContext context) {
    final controller = this.controller;
    final onLocated = this.onLocated;
    final onFitAll = this.onFitAll;
    final moreButton = this.moreButton;
    return Flex(
      direction: direction,
      textDirection: TextDirection.rtl,
      mainAxisSize: MainAxisSize.min,
      spacing: Spacing.s8,
      children: [
        layersButton ?? const MapLayersButton(),
        if (onFitAll != null)
          MapRoundControl(
            child: IconButton(
              iconSize: 22,
              tooltip: context.l10n.diveLog_map_tooltip_fitAllSites,
              icon: const Icon(kFitAllIcon),
              onPressed: onFitAll,
            ),
          ),
        if (onLocated != null)
          MapRoundControl(
            child: MyLocationButton(onLocated: onLocated, iconSize: 22),
          ),
        if (moreButton != null) MapRoundControl(child: moreButton),
        if (controller != null) MapCompassButton(controller: controller),
      ],
    );
  }
}

/// The round, raised face [MapLayersButton] and [MapCompassButton] wear, so a
/// button set among them reads as part of the same column. Public so a map
/// can build its own layers button in the same face.
class MapRoundControl extends StatelessWidget {
  const MapRoundControl({super.key, required this.child});

  /// The width and height of every round map button.
  static const double side = 44;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surface,
      elevation: 2,
      shape: CircleBorder(side: BorderSide(color: colorScheme.outlineVariant)),
      clipBehavior: Clip.antiAlias,
      child: SizedBox.square(dimension: side, child: child),
    );
  }
}
