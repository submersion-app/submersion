import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/presentation/formatters/dive_type_label_resolver.dart';
import 'package:submersion/features/insights/domain/map/site_map_options.dart';
import 'package:submersion/features/insights/domain/map/site_map_scales.dart';
import 'package:submersion/features/insights/presentation/formatters/site_map_labels.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_map_format_of.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_map_paint.dart';
import 'package:submersion/features/insights/presentation/map/layers/sites_compare_parts.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';
import 'package:submersion/features/insights/presentation/providers/site_map_measure_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A color swatch's diameter in the legend.
const double _swatch = 12;

/// The Sites layer's block in the map legend: what the colors and the sizes
/// stand for, in the diver's units.
class SitesLegend extends ConsumerWidget {
  const SitesLegend({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final paintAsync = ref.watch(siteMapPaintProvider);
    // A category's counts that failed to load leave the layer with nothing
    // to draw; say so here rather than leave the map blank. A failed sites
    // read is the page's to report, over the whole map.
    final sitesFailed = ref.watch(
      siteMapAggregatesProvider.select((s) => s.hasError),
    );
    if (paintAsync case AsyncError(
      :final error,
    ) when !paintAsync.hasValue && !sitesFailed) {
      return Text(
        l10n.diveLog_map_errorLoading(error),
        style: textTheme.bodySmall?.copyWith(
          color: Theme.of(context).colorScheme.error,
        ),
      );
    }
    final paint = paintAsync.value;
    if (paint == null) return const SizedBox.shrink();
    final units = ref.watch(unitFormatterProvider);
    final format = watchSiteMapFormat(ref, context);
    final colorBy = paint.colorBy;
    final typesById =
        colorBy is SiteMapColorCategory &&
            colorBy.category == SiteMapCategory.diveType
        ? watchDiveTypesById(ref)
        : null;

    Widget row(Widget mark, String label) => Padding(
      padding: const EdgeInsets.symmetric(vertical: Spacing.s2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(
            dimension: _swatch,
            child: Center(child: mark),
          ),
          const SizedBox(width: Spacing.s8),
          Flexible(
            child: Text(
              label,
              style: textTheme.bodySmall,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );

    Widget swatchRow(Color color, String label) => row(_dot(color), label);

    final colorRows = <Widget>[];
    switch (colorBy) {
      case SiteMapColorNone():
        // One swatch naming the bubbles, so the block is never empty: with
        // every bubble the same size too, the legend would be a blank card.
        colorRows.add(
          swatchRow(MapDataColors.single, l10n.insights_map_layer_sites),
        );
      case SiteMapColorCompare():
        colorRows.addAll([
          for (final (color, label) in siteCompareRows(ref, l10n))
            swatchRow(color, label),
        ]);
      case SiteMapColorMeasure(:final measure):
        final currency = format.currency;
        final title = siteMapMeasureLabel(measure, l10n);
        final gearName = measure == SiteMapMeasure.gearShare
            ? _gearName(ref)
            : null;
        colorRows.add(
          Text(
            measure == SiteMapMeasure.spentPerDive && currency != null
                ? l10n.insights_map_legend_money(title, currency)
                : gearName != null
                ? l10n.insights_map_legend_named(title, gearName)
                : title,
            style: textTheme.labelMedium,
          ),
        );
        final lo = paint.measureMin;
        final hi = paint.measureMax;
        final split = paint.split;
        if (split != null) {
          colorRows.addAll([
            for (final (i, label) in _changeLabels(split, l10n).indexed)
              swatchRow(MapDataColors.diverging[i], label),
          ]);
          final filter = ref.watch(insightsMapFilterProvider);
          if (filter.startDate != null || filter.endDate != null) {
            colorRows.add(
              Text(
                l10n.insights_map_legend_ignoresDates,
                style: textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            );
          }
        } else if (lo != null && hi != null) {
          for (var i = 0; i < paint.classCount; i++) {
            final from = i == 0 ? lo : paint.breaks[i - 1];
            final to = i == paint.classCount - 1 ? hi : paint.breaks[i];
            colorRows.add(
              swatchRow(
                MapDataColors.sequentialAt(i, paint.classCount),
                formatSiteMapRange(
                  measure,
                  from,
                  to,
                  format,
                  rangeMin: lo,
                  rangeMax: hi,
                ),
              ),
            );
          }
        }
        if (paint.hasNoData) {
          colorRows.add(
            swatchRow(
              MapDataColors.noData,
              siteMapNoValueLabel(colorBy, l10n, currency: format.currency),
            ),
          );
        }
      case SiteMapColorCategory(:final category):
        final fieldKey = category == SiteMapCategory.customField
            ? ref.watch(siteMapCustomFieldKeyProvider).value
            : null;
        colorRows.add(
          Text(
            fieldKey == null
                ? siteMapCategoryLabel(category, l10n)
                : l10n.insights_map_legend_named(
                    siteMapCategoryLabel(category, l10n),
                    fieldKey,
                  ),
            style: textTheme.labelMedium,
          ),
        );
        for (final key in paint.legendKeys) {
          colorRows.add(
            swatchRow(
              siteMapKeyColor(category, key, paint.ranked),
              siteMapKeyLabel(category, key, l10n, units, typesById: typesById),
            ),
          );
        }
        if (paint.hasOther) {
          colorRows.add(
            swatchRow(MapDataColors.other, l10n.insights_map_legend_other),
          );
        }
        if (paint.hasNoData) {
          colorRows.add(
            swatchRow(
              MapDataColors.noData,
              siteMapNoValueLabel(colorBy, l10n, currency: format.currency),
            ),
          );
        }
    }

    final sizeRows = <Widget>[];
    // Two groups compared are sized by the dives of either, whatever Size
    // by says.
    final sizeBy = paint.comparing ? SiteMapSizeBy.dives : paint.sizeBy;
    if (sizeBy != SiteMapSizeBy.same && paint.maxSize > 0) {
      sizeRows.add(
        Text(
          l10n.insights_map_legend_size(
            paint.comparing
                ? l10n.insights_map_size_eitherGroup
                : sizeBy == SiteMapSizeBy.money && format.currency != null
                ? l10n.insights_map_legend_money(
                    siteMapSizeByLabel(sizeBy, l10n),
                    format.currency!,
                  )
                : siteMapSizeByLabel(sizeBy, l10n),
          ),
          style: textTheme.labelMedium,
        ),
      );
      // Largest, middle and smallest, at their true values (rounding a
      // money midpoint drew a bubble for an amount no site has); a row
      // whose label repeats the one before is left out.
      final seen = <String>{};
      final references = [
        for (final v in {
          paint.maxSize,
          (paint.maxSize + paint.minSize) / 2,
          paint.minSize,
        })
          if (v > 0 && seen.add(formatSiteMapSize(sizeBy, v, format))) v,
      ]..sort((a, b) => b.compareTo(a));
      for (final value in references) {
        final r = bubbleRadius(value, paint.maxSize);
        sizeRows.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Spacing.s2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.square(
                  dimension: 2 * kSiteBubbleMaxRadius,
                  child: Center(
                    child: Container(
                      width: 2 * r,
                      height: 2 * r,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: Spacing.s8),
                // Wraps: at a large text size the value is wider than the
                // legend has left beside the bubble.
                Flexible(
                  child: Text(
                    formatSiteMapSize(sizeBy, value, format),
                    style: textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
        );
      }
    }

    if (colorRows.isEmpty && sizeRows.isEmpty) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ...colorRows,
        if (colorRows.isNotEmpty && sizeRows.isNotEmpty)
          const SizedBox(height: Spacing.s8),
        ...sizeRows,
        if (paint.comparing) const SiteCompareNotes(),
      ],
    );
  }

  /// The picked gear item's name, once the items have loaded.
  static String? _gearName(WidgetRef ref) {
    final id = ref.watch(siteMapGearItemProvider).value;
    final items = ref.watch(siteMapGearItemsProvider).value ?? const [];
    return items.where((i) => i.id == id).firstOrNull?.name;
  }

  /// The two-sided legend's five rows, many fewer to many more.
  static List<String> _changeLabels(int split, AppLocalizations l10n) => [
    l10n.insights_map_change_manyFewer(split),
    l10n.insights_map_change_fewer,
    l10n.insights_map_change_same,
    l10n.insights_map_change_more,
    l10n.insights_map_change_manyMore(split),
  ];

  static Widget _dot(Color color) => Container(
    width: _swatch,
    height: _swatch,
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(color: MapDataColors.outline),
    ),
  );
}
