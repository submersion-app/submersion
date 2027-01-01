import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/maps/domain/map_overlay_scope.dart';
import 'package:submersion/features/maps/presentation/providers/map_tile_providers.dart';

/// Visible attribution for the map's tile sources.
///
/// Rendered as a child of [FlutterMap] so that OpenStreetMap, OpenTopoMap,
/// Esri, OpenSeaMap and NOAA usage terms are met (each requires visible
/// attribution). Reacts to [mapAttributionsProvider] so the credits follow
/// the map style and the chart overlay switches. Pass the same [overlays]
/// the map's `SubmersionMapLayers` uses, so a thumbnail never credits a layer
/// it does not draw.
///
/// [credits] are those of data the map draws beyond its tiles, shown as their
/// sources word them.
///
/// Set [clearOfFab] on a map that fills its page or pane. The floating button
/// covers the corner the credits otherwise sit in, so they open from the other
/// corner when there is one, high enough that it hides no line of a popup as
/// wide as a phone. A map inside a scrolling page or a list leaves it off: the
/// button floats over the page there, not over the map's corner.
class MapAttribution extends ConsumerWidget {
  const MapAttribution({
    super.key,
    this.overlays = MapOverlayScope.all,
    this.credits = const [],
    this.clearOfFab = false,
  });

  final MapOverlayScope overlays;
  final List<String> credits;
  final bool clearOfFab;

  /// Lifts the last line of the popup over the floating button's top, and
  /// leaves the credits button under the card a map page raises over it.
  static const double _fabLift = Spacing.s24 + Spacing.s4;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final attributions = ref.watch(mapAttributionsProvider(overlays));
    final besideFab =
        clearOfFab &&
        (Scaffold.maybeOf(context)?.hasFloatingActionButton ?? false);
    // The floating button sits at the end of the line.
    final atLeft = besideFab && Directionality.of(context) == TextDirection.ltr;
    return Padding(
      padding: EdgeInsets.only(bottom: besideFab ? _fabLift : 0),
      child: RichAttributionWidget(
        alignment: atLeft
            ? AttributionAlignment.bottomLeft
            : AttributionAlignment.bottomRight,
        attributions: [
          for (final a in attributions) TextSourceAttribution(a),
          for (final c in credits)
            TextSourceAttribution(c, prependCopyright: false),
        ],
        showFlutterMapAttribution: false,
      ),
    );
  }
}
