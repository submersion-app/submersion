import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/maps/domain/map_overlay_scope.dart';
import 'package:submersion/features/maps/presentation/providers/map_tile_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The credits' width wherever the screen has room for it, as wide as the
/// layers menu that opens from the button above.
const double _creditsWidth = 320;

/// The credits of the map's tile sources behind a button of the page's own,
/// for a map whose corners the page covers with controls or whose touches it
/// takes: the location picker and the offline region picker. Every other map
/// shows them with `MapAttribution`, inside the map.
///
/// Goes in `MapCornerControls.moreButton`. The credits open over the page, so
/// no control hides a line of them.
class MapCreditsButton extends ConsumerWidget {
  const MapCreditsButton({super.key, this.overlays = MapOverlayScope.all});

  /// The overlays the map's `SubmersionMapLayers` draws, so that the credits
  /// name only what is on the map.
  final MapOverlayScope overlays;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final credits = ref.watch(mapAttributionsProvider(overlays));
    final maxWidth = math.min(
      _creditsWidth,
      MediaQuery.sizeOf(context).width - Spacing.s32,
    );
    return MenuAnchor(
      // The tap that closes the credits is not one on the map: on the
      // location picker it would pick a place.
      consumeOutsideTap: true,
      menuChildren: [
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Spacing.s16,
              vertical: Spacing.s8,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: Spacing.s8,
              children: [
                for (final credit in credits)
                  Text(credit, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ),
      ],
      builder: (context, controller, _) => IconButton(
        iconSize: 22,
        tooltip: context.l10n.maps_credits_tooltip,
        icon: const Icon(Icons.info_outlined),
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }
}
