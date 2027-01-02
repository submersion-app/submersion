import 'dart:math' as math;
import 'dart:ui';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/features/insights/domain/map/map_compare.dart';
import 'package:submersion/features/insights/domain/map/site_map_options.dart';
import 'package:submersion/features/insights/domain/map/site_map_scales.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/formatters/site_map_labels.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';
import 'package:submersion/features/insights/presentation/providers/site_map_measure_providers.dart';

/// The radius every bubble takes under "Same size": the middle of the
/// single-site range, so the bubbles neither crowd nor vanish.
const double kSiteBubbleSameRadius = 10;

/// How the Sites layer sizes and colors its bubbles for the data in scope,
/// worked out once and shared by the layer, its legend and the site card.
class SiteMapPaint {
  SiteMapPaint._({
    required this.sizeBy,
    required this.colorBy,
    required this.maxSize,
    required this.minSize,
    required this.breaks,
    required this.measureMin,
    required this.measureMax,
    required this.legendKeys,
    required this.ranked,
    required this.counts,
    required this.hasOther,
    required this.hasNoData,
    this.split,
  });

  /// Paint for [sites] under the two choices. [counts] is the category's
  /// siteId to key to dives, and is only read when [colorBy] is a category.
  ///
  /// [rulerSites] and [rulerCounts] are what sizes, classes and ranks are
  /// measured against when that is not the sites drawn (issue #6431): the
  /// whole time track, while the map shows part of it. The legend is the
  /// ruler's, so it does not change while time moves, but for the No data
  /// row: a site drawn without a value is always explained.
  factory SiteMapPaint.of(
    List<SiteMapAggregate> sites,
    SiteMapSizeBy sizeBy,
    SiteMapColorBy colorBy,
    Map<String, Map<String, int>> counts, {
    List<SiteMapAggregate>? rulerSites,
    Map<String, Map<String, int>>? rulerCounts,
  }) {
    final ruler = rulerSites ?? sites;
    final rulerKeys = rulerCounts ?? counts;
    final sizes = [for (final s in ruler) _sizeOf(s.values, sizeBy, colorBy)];
    var breaks = const <double>[];
    double? lo;
    double? hi;
    var legendKeys = const <String>[];
    var ranked = const <String>[];
    var hasOther = false;
    var hasNoData = false;
    int? split;

    switch (colorBy) {
      case SiteMapColorNone():
        break;
      case SiteMapColorCompare():
        hasNoData = sites.any((s) => s.values.compare?.balance == null);
      case SiteMapColorMeasure(:final measure):
        final values = <double>[];
        for (final s in ruler) {
          final v = s.values.measure(measure);
          if (v == null) {
            hasNoData = true;
          } else {
            values.add(v);
          }
        }
        hasNoData =
            hasNoData || sites.any((s) => s.values.measure(measure) == null);
        if (measure == SiteMapMeasure.yearChange) {
          split = divergingSplit(values);
        } else {
          breaks = quantileBreaks(values);
        }
        if (values.isNotEmpty) {
          lo = values.reduce((a, b) => a < b ? a : b);
          hi = values.reduce((a, b) => a > b ? a : b);
        }
      case SiteMapColorCategory(:final category):
        final perSite = [
          for (final s in ruler) rulerKeys[s.siteId] ?? const <String, int>{},
        ];
        hasNoData = sites.any(
          (s) => dominantKey(counts[s.siteId] ?? const {}) == null,
        );
        // Every value recorded anywhere, not only each site's most common:
        // sites merged into one bubble take the most common of their
        // combined counts, which can be a value no single site leads with.
        final shown = <String>{};
        for (final c in perSite) {
          if (dominantKey(c) == null) hasNoData = true;
          for (final MapEntry(:key, :value) in c.entries) {
            if (key != kSiteMapNoValueKey && value > 0) shown.add(key);
          }
        }
        final fixed = siteMapFixedKeyOrder(category);
        if (fixed != null) {
          legendKeys = [
            for (final k in fixed)
              if (shown.contains(k)) k,
          ];
          hasOther = shown.any((k) => !fixed.contains(k));
        } else {
          ranked = rankedKeys(perSite, limit: MapDataColors.categorical.length);
          legendKeys = [
            for (final k in ranked)
              if (shown.contains(k)) k,
          ];
          hasOther = shown.any((k) => !ranked.contains(k));
        }
    }

    return SiteMapPaint._(
      sizeBy: sizeBy,
      colorBy: colorBy,
      maxSize: sizes.isEmpty ? 0 : sizes.reduce((a, b) => a > b ? a : b),
      minSize: sizes.isEmpty ? 0 : sizes.reduce((a, b) => a < b ? a : b),
      breaks: breaks,
      measureMin: lo,
      measureMax: hi,
      legendKeys: legendKeys,
      ranked: ranked,
      counts: counts,
      hasOther: hasOther,
      hasNoData: hasNoData,
      split: split,
    );
  }

  final SiteMapSizeBy sizeBy;
  final SiteMapColorBy colorBy;

  /// The largest and smallest single site's size value.
  final double maxSize;
  final double minSize;

  /// Class boundaries for a measure; empty otherwise.
  final List<double> breaks;

  /// The smallest and largest value of the measure among the sites.
  final double? measureMin;
  final double? measureMax;

  /// The category keys the legend lists, in color order.
  final List<String> legendKeys;

  /// The keys that get a categorical color of their own, by rank.
  final List<String> ranked;

  final Map<String, Map<String, int>> counts;

  /// Whether some site is colored as Other, or as No data.
  final bool hasOther;
  final bool hasNoData;

  /// For the two-sided 12-month change: the size at which a site takes the
  /// strongest class either side. Null for every other choice.
  final int? split;

  int get classCount => breaks.length + 1;

  /// Whether the bubbles are two groups against each other.
  bool get comparing => colorBy is SiteMapColorCompare;

  /// What a bubble's area stands for. Two groups compared are always sized
  /// by the dives of either: a site only the second has dived has no time,
  /// species or money of the first to be sized by.
  static double _sizeOf(
    SiteMapValues values,
    SiteMapSizeBy sizeBy,
    SiteMapColorBy colorBy,
  ) => colorBy is SiteMapColorCompare
      ? (values.compare?.either ?? values.diveCount).toDouble()
      : values.size(sizeBy);

  double radiusOf(SiteMapValues values) =>
      sizeBy == SiteMapSizeBy.same && !comparing
      ? kSiteBubbleSameRadius
      : bubbleRadius(_sizeOf(values, sizeBy, colorBy), maxSize);

  /// The radius of the largest single bubble.
  double get largestRadius => sizeBy == SiteMapSizeBy.same && !comparing
      ? kSiteBubbleSameRadius
      : bubbleRadius(maxSize, maxSize);

  /// A merged bubble's radius: as [radiusOf], but never so small that its
  /// count badge hides it.
  double radiusOfMerged(SiteMapValues values) =>
      math.max(radiusOf(values), kMergedBubbleMinRadius);

  /// The fill for [values]; [keyCounts] are the category counts behind them
  /// (one site's, or several sites' added together).
  Color colorOf(SiteMapValues values, Map<String, int>? keyCounts) {
    switch (colorBy) {
      case SiteMapColorNone():
        return MapDataColors.single;
      case SiteMapColorCompare():
        final balance = values.compare?.balance;
        return balance == null
            ? MapDataColors.noData
            : MapDataColors.diverging[compareClass(balance)];
      case SiteMapColorMeasure(:final measure):
        final v = values.measure(measure);
        if (v == null) return MapDataColors.noData;
        final split = this.split;
        if (split != null) {
          return MapDataColors.diverging[divergingClass(v, split)];
        }
        return MapDataColors.sequentialAt(quantileClass(v, breaks), classCount);
      case SiteMapColorCategory(:final category):
        final key = dominantKey(keyCounts ?? const {});
        if (key == null) return MapDataColors.noData;
        return siteMapKeyColor(category, key, ranked);
    }
  }
}

/// The Sites layer's paint for the data in scope, measured against the
/// whole time track while the map shows part of it. Keeps the last paint
/// while a filter change reloads, so the map does not blank; until the
/// track's own read lands, the sites drawn are their own ruler.
final siteMapPaintProvider = Provider<AsyncValue<SiteMapPaint>>((ref) {
  final sites = ref.watch(siteMapSitesProvider);
  final sizeBy = ref.watch(siteMapSizeByProvider);
  final colorBy = ref.watch(siteMapColorByProvider);
  final narrowed = ref.watch(mapRulerScopeProvider) == MapReadScope.ruler;
  const none = AsyncData(<String, Map<String, int>>{});
  final counts = switch (colorBy) {
    SiteMapColorCategory(:final category) => ref.watch(
      siteMapCategoryCountsProvider(category),
    ),
    _ => none,
  };
  final s = sites.value;
  final c = counts.value;
  if (s != null && c != null) {
    final rulerSites = narrowed
        ? ref.watch(siteMapTrackSitesProvider).value
        : null;
    final rulerCounts = !narrowed
        ? null
        : switch (colorBy) {
            SiteMapColorCategory(:final category) =>
              ref.watch(siteMapTrackCategoryCountsProvider(category)).value,
            _ => none.value,
          };
    final ready = rulerSites != null && rulerCounts != null;
    return AsyncData(
      SiteMapPaint.of(
        s,
        sizeBy,
        colorBy,
        c,
        rulerSites: ready ? rulerSites : null,
        rulerCounts: ready ? rulerCounts : null,
      ),
    );
  }
  if (sites case AsyncError(:final error, :final stackTrace)) {
    return AsyncError(error, stackTrace);
  }
  if (counts case AsyncError(:final error, :final stackTrace)) {
    return AsyncError(error, stackTrace);
  }
  return const AsyncLoading();
});
