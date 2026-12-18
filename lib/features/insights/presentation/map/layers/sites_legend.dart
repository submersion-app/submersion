import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/presentation/formatters/dive_type_label_resolver.dart';
import 'package:submersion/features/insights/domain/map/site_map_options.dart';
import 'package:submersion/features/insights/domain/map/site_map_scales.dart';
import 'package:submersion/features/insights/presentation/formatters/site_map_labels.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_map_paint.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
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
      case SiteMapColorMeasure(:final measure):
        colorRows.add(
          Text(
            siteMapMeasureLabel(measure, l10n),
            style: textTheme.labelMedium,
          ),
        );
        final lo = paint.measureMin;
        final hi = paint.measureMax;
        if (lo != null && hi != null) {
          for (var i = 0; i < paint.classCount; i++) {
            final from = i == 0 ? lo : paint.breaks[i - 1];
            final to = i == paint.classCount - 1 ? hi : paint.breaks[i];
            colorRows.add(
              swatchRow(
                MapDataColors.sequentialAt(i, paint.classCount),
                _range(measure, from, to, units),
              ),
            );
          }
        }
        if (paint.hasNoData) {
          colorRows.add(
            swatchRow(MapDataColors.noData, l10n.insights_map_legend_noData),
          );
        }
      case SiteMapColorCategory(:final category):
        colorRows.add(
          Text(
            siteMapCategoryLabel(category, l10n),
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
            swatchRow(MapDataColors.noData, l10n.insights_map_legend_noData),
          );
        }
    }

    final sizeRows = <Widget>[];
    if (paint.sizeBy != SiteMapSizeBy.same && paint.maxSize > 0) {
      sizeRows.add(
        Text(
          l10n.insights_map_legend_size(siteMapSizeByLabel(paint.sizeBy, l10n)),
          style: textTheme.labelMedium,
        ),
      );
      final references = <double>{
        paint.maxSize,
        ((paint.maxSize + paint.minSize) / 2).roundToDouble(),
        paint.minSize,
      }.where((v) => v > 0).toList()..sort((a, b) => b.compareTo(a));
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
                Text(
                  formatSiteMapSize(paint.sizeBy, value, l10n),
                  style: textTheme.bodySmall,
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
      ],
    );
  }

  static Widget _dot(Color color) => Container(
    width: _swatch,
    height: _swatch,
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(color: MapDataColors.outline),
    ),
  );

  /// One class's span, "12m" or "12m–40m".
  static String _range(
    SiteMapMeasure measure,
    double from,
    double to,
    UnitFormatter units,
  ) {
    final a = formatSiteMapMeasure(measure, from, units);
    final b = formatSiteMapMeasure(measure, to, units);
    return a == b ? a : '$a–$b';
  }
}
