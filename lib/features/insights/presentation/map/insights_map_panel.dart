import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/insights/domain/map/map_view.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_catalogue.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/map/views/map_view_menu.dart';
import 'package:submersion/features/maps/presentation/widgets/basemap_radio_list.dart';
import 'package:submersion/features/maps/presentation/widgets/chart_overlay_switches.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Insights map's layers panel: a switch per data layer with its options
/// under it, then the basemap and chart overlays, so this map has one place
/// for everything drawn on it.
class InsightsMapPanel extends ConsumerWidget {
  const InsightsMapPanel({
    super.key,
    required this.onClose,
    required this.readCamera,
    required this.moveCamera,
  });

  final VoidCallback onClose;

  /// Where the map looks, and a way to take it somewhere, for saved views:
  /// the page owns the camera.
  final MapViewCamera Function() readCamera;
  final void Function(MapViewCamera camera) moveCamera;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;
    final enabled = ref.watch(enabledInsightsMapLayersProvider);

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s16,
        Spacing.s12,
        Spacing.s16,
        Spacing.s4,
      ),
      child: Text(
        text,
        style: textTheme.titleSmall?.copyWith(color: colorScheme.primary),
      ),
    );

    void toggle(String id, bool on) {
      final notifier = ref.read(enabledInsightsMapLayersProvider.notifier);
      notifier.state = on
          ? {...notifier.state, id}
          : ({...notifier.state}..remove(id));
    }

    final layerRows = <Widget>[];
    for (final group in InsightsMapLayerGroup.values) {
      final layers = kInsightsMapLayers.where((l) => l.group == group);
      // A section with no layer has no heading.
      if (layers.isEmpty) continue;
      layerRows.add(
        heading(switch (group) {
          InsightsMapLayerGroup.yourDives => l10n.insights_map_group_yourDives,
          InsightsMapLayerGroup.routesAndTrips =>
            l10n.insights_map_group_routesAndTrips,
          InsightsMapLayerGroup.lifeAndPhotos =>
            l10n.insights_map_group_lifeAndPhotos,
          InsightsMapLayerGroup.places => l10n.insights_map_group_places,
        }),
      );
      for (final layer in layers) {
        final on = enabled.contains(layer.id);
        layerRows.add(
          SwitchListTile(
            key: ValueKey('insights_map_layer_${layer.id}'),
            title: Text(layer.title(l10n)),
            value: on,
            onChanged: (v) => toggle(layer.id, v),
          ),
        );
        if (on) {
          final options = layer.buildOptions(context);
          if (options != null) layerRows.add(options);
        }
      }
    }

    // One type scale for every row, the shared basemap and overlay lists
    // included: rows in body text, so the section headings (titleSmall,
    // in the primary color) are never smaller than what they head. Rows are
    // compact by density, not `dense`, which would shrink their text.
    return ListTileTheme.merge(
      visualDensity: VisualDensity.compact,
      titleTextStyle: textTheme.bodyMedium,
      subtitleTextStyle: textTheme.bodySmall?.copyWith(
        color: colorScheme.onSurfaceVariant,
      ),
      child: ListView(
        padding: const EdgeInsets.only(bottom: Spacing.s16),
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              Spacing.s16,
              Spacing.s8,
              Spacing.s4,
              0,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.insights_map_layers_title,
                    style: textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: l10n.insights_map_layers_hide,
                  icon: const Icon(Icons.close),
                  onPressed: onClose,
                ),
              ],
            ),
          ),
          MapViewMenu(readCamera: readCamera, moveCamera: moveCamera),
          ...layerRows,
          const Divider(height: 1),
          heading(l10n.maps_layers_basemap),
          const BasemapRadioList(dense: false),
          const Divider(height: 1),
          heading(l10n.maps_layers_chartOverlays),
          const ChartOverlaySwitches(),
        ],
      ),
    );
  }
}
