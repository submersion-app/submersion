import 'dart:ui';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/theme/app_colors.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/presentation/formatters/dive_mode_label.dart';
import 'package:submersion/features/dive_log/presentation/formatters/visibility_display.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/insights/domain/map/site_map_options.dart';
import 'package:submersion/features/insights/domain/map/site_map_scales.dart';
import 'package:submersion/features/insights/presentation/formatters/distribution_labels.dart';
import 'package:submersion/features/insights/presentation/widgets/time_at_depth_format.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The visibility bands in the order they color, worst to best.
const List<String> _visibilityBandOrder = [
  'poor',
  'moderate',
  'good',
  'excellent',
];

String siteMapSizeByLabel(SiteMapSizeBy s, AppLocalizations l10n) =>
    switch (s) {
      SiteMapSizeBy.dives => l10n.insights_map_size_dives,
      SiteMapSizeBy.time => l10n.insights_map_size_time,
      SiteMapSizeBy.species || SiteMapSizeBy.money => s.name,
      SiteMapSizeBy.same => l10n.insights_map_size_same,
    };

String siteMapMeasureLabel(SiteMapMeasure m, AppLocalizations l10n) =>
    switch (m) {
      SiteMapMeasure.deepest => l10n.insights_map_measure_deepest,
      SiteMapMeasure.averageDepth => l10n.insights_focus_metric_avgDepth,
      SiteMapMeasure.waterTemperature => l10n.insights_focus_metric_waterTemp,
      SiteMapMeasure.rating => l10n.insights_map_measure_rating,
      SiteMapMeasure.species ||
      SiteMapMeasure.spentPerDive ||
      SiteMapMeasure.firstVisit ||
      SiteMapMeasure.lastVisit ||
      SiteMapMeasure.yearChange ||
      SiteMapMeasure.gearShare => m.name,
    };

String siteMapCategoryLabel(SiteMapCategory c, AppLocalizations l10n) =>
    switch (c) {
      SiteMapCategory.diveType => l10n.insights_focus_factor_diveType,
      SiteMapCategory.gas => l10n.insights_focus_factor_gas,
      SiteMapCategory.circuit => l10n.insights_map_category_circuit,
      SiteMapCategory.entry => l10n.insights_focus_factor_entryMethod,
      SiteMapCategory.waterType => l10n.insights_focus_factor_waterType,
      SiteMapCategory.visibility => l10n.insights_focus_factor_visibility,
      SiteMapCategory.tide ||
      SiteMapCategory.tag ||
      SiteMapCategory.customField ||
      SiteMapCategory.course => c.name,
    };

/// A measure's value in the diver's units: whole metres or feet, whole
/// degrees, a rating to one decimal.
String formatSiteMapMeasure(
  SiteMapMeasure m,
  double value,
  UnitFormatter units,
) => switch (m) {
  SiteMapMeasure.deepest ||
  SiteMapMeasure.averageDepth => units.formatDepth(value, decimals: 0),
  SiteMapMeasure.waterTemperature => units.formatTemperature(
    value,
    decimals: 0,
  ),
  SiteMapMeasure.rating => formatFixedForDisplay(value, 1),
  SiteMapMeasure.species ||
  SiteMapMeasure.spentPerDive ||
  SiteMapMeasure.firstVisit ||
  SiteMapMeasure.lastVisit ||
  SiteMapMeasure.yearChange ||
  SiteMapMeasure.gearShare => formatFixedForDisplay(value, 0),
};

/// A size value: a dive count, or time underwater in hours and minutes.
String formatSiteMapSize(
  SiteMapSizeBy s,
  double value,
  AppLocalizations l10n,
) => switch (s) {
  SiteMapSizeBy.dives ||
  SiteMapSizeBy.same => l10n.insights_map_card_dives(value.round()),
  SiteMapSizeBy.species ||
  SiteMapSizeBy.money => formatFixedForDisplay(value, 0),
  SiteMapSizeBy.time => formatTimeAtDepth(
    l10n,
    (value / Duration.secondsPerMinute).round(),
    hours: true,
  ),
};

/// The display name of [key] within [category]. The empty key reads "No
/// data"; a key this build does not know shows as it is.
String siteMapKeyLabel(
  SiteMapCategory category,
  String key,
  AppLocalizations l10n,
  UnitFormatter units, {
  Map<String, DiveTypeEntity>? typesById,
}) {
  if (key == kSiteMapNoValueKey) return l10n.insights_map_legend_noData;
  return switch (category) {
    SiteMapCategory.diveType => diveTypeDistributionLabel(
      key,
      l10n,
      typesById: typesById,
    ),
    SiteMapCategory.gas => switch (key) {
      'air' => l10n.insights_focus_gas_air,
      'nitrox' => l10n.insights_focus_gas_nitrox,
      'trimix' => l10n.insights_focus_gas_trimix,
      _ => key,
    },
    SiteMapCategory.circuit => switch (DiveMode.values
        .where((m) => m.name == key)
        .firstOrNull) {
      final mode? => diveModeLabel(l10n, mode),
      null => key,
    },
    SiteMapCategory.entry => entryMethodDistributionLabel(key, l10n),
    SiteMapCategory.waterType => waterTypeDistributionLabel(key, l10n),
    SiteMapCategory.visibility => visibilityDistributionLabel(key, l10n, units),
    SiteMapCategory.tide ||
    SiteMapCategory.tag ||
    SiteMapCategory.customField ||
    SiteMapCategory.course => key,
  };
}

/// The color of [key]: the app's gas colors for gas, the ramp in band order
/// for the four visibility bands, otherwise the categorical palette by rank
/// in [ranked], with every unranked key as Other.
Color siteMapKeyColor(
  SiteMapCategory category,
  String key,
  List<String> ranked,
) {
  switch (category) {
    case SiteMapCategory.gas:
      return switch (key) {
        'air' => AppColors.air,
        'nitrox' => AppColors.nitrox,
        'trimix' => AppColors.trimix,
        _ => MapDataColors.other,
      };
    case SiteMapCategory.visibility:
      final band = _visibilityBandOrder.indexOf(key);
      return band < 0
          ? MapDataColors.other
          : MapDataColors.sequentialAt(band, _visibilityBandOrder.length);
    case SiteMapCategory.diveType ||
        SiteMapCategory.circuit ||
        SiteMapCategory.entry ||
        SiteMapCategory.waterType ||
        SiteMapCategory.tide ||
        SiteMapCategory.tag ||
        SiteMapCategory.customField ||
        SiteMapCategory.course:
      final rank = ranked.indexOf(key);
      return rank < 0 || rank >= MapDataColors.categorical.length
          ? MapDataColors.other
          : MapDataColors.categorical[rank];
  }
}

/// The keys [category] colors in a fixed order rather than by rank, or null
/// when it colors by rank.
List<String>? siteMapFixedKeyOrder(SiteMapCategory category) =>
    switch (category) {
      SiteMapCategory.gas => const ['air', 'nitrox', 'trimix'],
      SiteMapCategory.visibility => _visibilityBandOrder,
      _ => null,
    };
