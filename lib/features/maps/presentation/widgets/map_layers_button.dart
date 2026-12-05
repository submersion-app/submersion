import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/maps/presentation/widgets/chart_overlay_switches.dart';
import 'package:submersion/features/maps/presentation/widgets/map_style_labels.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The layers control every pannable map carries: one basemap from a radio
/// list, then the chart overlay switches (issue #5356).
///
/// Every choice is a synced per-diver setting shared with Settings >
/// Appearance, so the two can never disagree (issue #3386). The menu stays
/// open on each choice, so a diver can pick a basemap and several overlays
/// in one visit and watch the map change behind it.
class MapLayersButton extends ConsumerWidget {
  const MapLayersButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final current = ref.watch(settingsProvider.select((s) => s.mapStyle));
    final screen = MediaQuery.sizeOf(context);
    // 320 wide, less on a phone too narrow to hold it beside the menu's own
    // screen margin; never taller than the screen, so a landscape phone
    // scrolls it instead of cutting the overlays off.
    final menuWidth = math.min(320.0, screen.width - 32);
    final menuMaxHeight = math.max(160.0, screen.height - 96);

    Widget basemapTile(MapStyle style) {
      final selected = style == current;
      return ListTile(
        key: ValueKey('map_layers_basemap_${style.name}'),
        dense: true,
        selected: selected,
        leading: Icon(
          selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
        ),
        title: Text(style.label(l10n)),
        trailing: Icon(style.icon, size: 20),
        onTap: () => ref.read(settingsProvider.notifier).setMapStyle(style),
      );
    }

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s16,
        Spacing.s12,
        Spacing.s16,
        Spacing.s4,
      ),
      child: Text(text, style: Theme.of(context).textTheme.labelLarge),
    );

    return MenuAnchor(
      menuChildren: [
        ConstrainedBox(
          key: const ValueKey('map_layers_menu'),
          constraints: BoxConstraints.tightFor(
            width: menuWidth,
          ).copyWith(maxHeight: menuMaxHeight),
          // Not primary: the menu's own scroll view already holds the
          // primary controller.
          child: SingleChildScrollView(
            primary: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                heading(l10n.maps_layers_basemap),
                for (final style in MapStyle.values) basemapTile(style),
                const Divider(height: 1),
                heading(l10n.maps_layers_chartOverlays),
                const ChartOverlaySwitches(dense: true),
              ],
            ),
          ),
        ),
      ],
      builder: (context, controller, _) => Material(
        color: scheme.surface,
        elevation: 2,
        shape: CircleBorder(side: BorderSide(color: scheme.outlineVariant)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () =>
              controller.isOpen ? controller.close() : controller.open(),
          child: Tooltip(
            message: l10n.maps_layers_tooltip,
            child: SizedBox(
              width: 44,
              height: 44,
              child: Icon(
                Icons.layers_outlined,
                size: 22,
                color: scheme.onSurface,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
