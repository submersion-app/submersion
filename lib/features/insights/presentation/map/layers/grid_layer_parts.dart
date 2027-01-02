import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/map_grid.dart';
import 'package:submersion/features/insights/presentation/formatters/map_record_labels.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_legend_block.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_option_switch.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_mark_card.dart';
import 'package:submersion/features/insights/presentation/map/layers/sites_option_rows.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/map/open_map_dives.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_grid_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/widgets/time_at_depth_format.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// What the Grid layer says in words: its figures, legend, option and card.

/// How strongly a cell covers the basemap: enough for its shade to be told
/// from its neighbour's, with the coast still showing through.
const double kMapGridFillOpacity = 0.72;

/// What [show] is called, as the Sites layer calls the same thing.
String gridShowLabel(AppLocalizations l10n, MapGridShow show) => switch (show) {
  MapGridShow.dives => l10n.insights_map_size_dives,
  MapGridShow.time => l10n.insights_map_size_time,
  MapGridShow.sites => l10n.insights_map_layer_sites,
};

/// A [value] of [show] in full.
String gridValueLabel(AppLocalizations l10n, double value, MapGridShow show) =>
    switch (show) {
      MapGridShow.dives => l10n.insights_map_card_dives(value.round()),
      MapGridShow.time => _time(l10n, value),
      MapGridShow.sites => l10n.insights_map_cluster_sites(value.round()),
    };

String _time(AppLocalizations l10n, double seconds) => formatTimeAtDepth(
  l10n,
  (seconds / Duration.secondsPerMinute).round(),
  hours: true,
);

/// The figure written on [cell]: a count in the map's short form, and time
/// in whole hours once there is one.
String gridFigure(AppLocalizations l10n, GridCell cell, MapGridShow show) {
  final value = gridValue(cell, show);
  if (show != MapGridShow.time) return mapMarkCount(l10n, value.round());
  final hours = value / Duration.secondsPerHour;
  return hours < 1
      ? _time(l10n, value)
      : l10n.insights_profile_timeAtDepth_hoursFormat(hours.round());
}

/// The layer's one option: what the figures are.
class GridOptions extends ConsumerWidget {
  const GridOptions({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    // What the legend says while the layer draws nothing, which a phone
    // starts with closed.
    final notes = siteMarkNotes(
      l10n,
      ref.watch(siteMapAggregatesProvider),
      whyEmpty: (sites) => [if (sites.isEmpty) l10n.insights_map_legend_none],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
          child: sitesOptionField(
            context,
            l10n.insights_map_grid_show,
            DropdownButton<MapGridShow>(
              key: const ValueKey('insights_map_grid_show'),
              isExpanded: true,
              isDense: true,
              style: Theme.of(context).textTheme.bodyMedium,
              value: ref.watch(mapGridShowProvider),
              items: [
                for (final show in MapGridShow.values)
                  DropdownMenuItem(
                    value: show,
                    child: Text(
                      gridShowLabel(l10n, show),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (show) {
                if (show == null) return;
                ref.read(mapGridShowProvider.notifier).state = show;
              },
            ),
          ),
        ),
        if (notes.isNotEmpty)
          mapOptionNotes(
            context,
            key: const ValueKey('insights_map_gridNotes'),
            notes: notes,
          ),
      ],
    );
  }
}

class GridLegend extends ConsumerWidget {
  const GridLegend({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final show = ref.watch(mapGridShowProvider);
    final level = ref.watch(mapGridLevelProvider);
    final title = l10n.insights_map_card_labelValue(
      l10n.insights_map_layer_grid,
      gridShowLabel(l10n, show),
    );
    final scale = level == null ? null : ref.watch(mapGridScaleProvider(level));
    return MapLegendBlock.async(
      title: title,
      value: ref.watch(siteMapAggregatesProvider),
      // With the time range narrowed to a stretch without dives the scale is
      // still there, and stays.
      isEmpty: (sites) => sites.isEmpty && scale == null,
      onRetry: () => ref.invalidate(siteMapAggregatesReadProvider),
      data: (_) => MapLegendBlock(
        title: title,
        rows: [
          if (scale != null)
            for (final (i, text) in _classes(l10n, scale, show).indexed)
              (_swatch(i, scale.breaks.length + 1), text),
        ],
        notes: [l10n.insights_map_grid_followsZoom],
      ),
    );
  }

  static Widget _swatch(int index, int classes) => Container(
    width: 14,
    height: 14,
    decoration: BoxDecoration(
      // As it looks over a light basemap, which shows through a cell.
      color: Color.alphaBlend(
        MapDataColors.sequentialAt(
          index,
          classes,
        ).withValues(alpha: kMapGridFillOpacity),
        MapDataColors.outline,
      ),
      border: Border.all(color: MapDataColors.outline),
    ),
  );

  /// Each class as what it holds. Counts are whole, so a class ends one
  /// below where the next begins; time runs up to it.
  static List<String> _classes(
    AppLocalizations l10n,
    MapGridScale scale,
    MapGridShow show,
  ) {
    final breaks = scale.breaks;
    String bare(double value) =>
        show == MapGridShow.time ? _time(l10n, value) : '${value.round()}';
    return [
      for (var i = 0; i <= breaks.length; i++)
        () {
          final from = i == 0 ? scale.low : breaks[i - 1];
          final to = i == breaks.length
              ? scale.high
              : show == MapGridShow.time
              ? breaks[i]
              : breaks[i] - 1;
          final (a, b) = (bare(from), bare(to));
          return a == b ? a : '$a\u2013$b';
        }(),
    ];
  }
}

/// A tapped cell: what it holds, and a way to its dives.
class GridCard extends ConsumerWidget {
  const GridCard({super.key, required this.cellId});

  final String cellId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final key = parseGridCellId(cellId);
    if (key == null) return const ClearMapSelection();
    final cell = ref.watch(mapGridCellsProvider(key.z)).value?[key];
    final sites = ref.watch(siteMapAggregatesProvider);
    if (cell == null) {
      // Gone from loaded data: close. While it loads, wait.
      return sites.hasValue && !sites.isLoading
          ? const ClearMapSelection()
          : const SizedBox.shrink();
    }
    final single = cell.siteIds.length == 1;
    final title = single
        ? sites.value!.firstWhere((s) => s.siteId == cell.siteIds.single).name
        : l10n.insights_map_cluster_sites(cell.siteIds.length);
    return MapRecordCard(
      title: title,
      facts: [
        l10n.insights_map_card_dives(cell.values.diveCount),
        if (cell.values.runtimeSeconds > 0)
          _time(l10n, cell.values.runtimeSeconds.toDouble()),
      ],
      actions: [
        if (single)
          TextButton(
            onPressed: () => context.push('/sites/${cell.siteIds.single}'),
            child: Text(l10n.speciesMap_card_openSite),
          ),
        TextButton(
          onPressed: () => openMapDives(
            context,
            ref,
            chart: l10n.insights_map_layer_grid,
            row: title,
            load: (repository, diverId, scope) => repository.getMapSitesDiveIds(
              siteIds: cell.siteIds,
              diverId: diverId,
              filter: scope,
            ),
          ),
          child: Text(l10n.insights_chart_viewDives),
        ),
      ],
    );
  }
}
