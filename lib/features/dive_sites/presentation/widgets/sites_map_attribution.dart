import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_outline_layer.dart';
import 'package:submersion/features/maps/presentation/widgets/map_attribution.dart';

/// The credits of a Sites map: its tiles and overlays, and the surveys of the
/// lakes [LakeOutlineLayer] marks in view (issue #6183).
///
/// Clear of the page's floating button, which covers the corner the credits
/// otherwise sit in: they open from the other corner then, high enough that
/// the button hides no line of a popup as wide as a phone.
class SitesMapAttribution extends ConsumerWidget {
  const SitesMapAttribution({super.key});

  /// Lifts the last line of the popup over the floating button's top, and
  /// leaves the credits button under the card of a selected site.
  static const double _lift = Spacing.s24 + Spacing.s4;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locator = ref.watch(lakeMapUsableProvider)
        ? ref.watch(lakeLocatorProvider).value
        : null;
    final credits = locator == null
        ? const <String>[]
        : LakeOutlineLayer.creditsIn(locator, MapCamera.of(context));
    if (!(Scaffold.maybeOf(context)?.hasFloatingActionButton ?? false)) {
      return MapAttribution(credits: credits);
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: _lift),
      child: MapAttribution(
        credits: credits,
        // The floating button sits at the end of the line.
        alignment: Directionality.of(context) == TextDirection.rtl
            ? AttributionAlignment.bottomRight
            : AttributionAlignment.bottomLeft,
      ),
    );
  }
}
