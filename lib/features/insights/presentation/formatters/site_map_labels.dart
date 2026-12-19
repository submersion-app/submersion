import 'dart:ui';

import 'package:intl/intl.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/theme/app_colors.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/core/tide/entities/tide_extremes.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/presentation/formatters/dive_mode_label.dart';
import 'package:submersion/features/dive_log/presentation/formatters/visibility_display.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/insights/domain/map/site_map_options.dart';
import 'package:submersion/features/insights/domain/map/site_map_scales.dart';
import 'package:submersion/features/insights/presentation/formatters/distribution_labels.dart';
import 'package:submersion/features/insights/presentation/widgets/time_at_depth_format.dart';
import 'package:submersion/features/tides/presentation/tide_state_display.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The visibility bands in the order they color, worst to best.
const List<String> _visibilityBandOrder = [
  'poor',
  'moderate',
  'good',
  'excellent',
];

/// The tide states in the order they color: the flood, its slack, the ebb,
/// its slack.
const List<String> _tideOrder = ['rising', 'slackHigh', 'falling', 'slackLow'];

/// Days in an average month and year, for ages.
const double _daysPerMonth = 30.4375;
const double _daysPerYear = 365.25;

/// What the map's values are formatted against: the diver's units and
/// language, the time ages are counted to, and the currency money is in.
class SiteMapFormat {
  const SiteMapFormat({
    required this.units,
    required this.l10n,
    required this.now,
    this.currency,
  });

  final UnitFormatter units;
  final AppLocalizations l10n;

  /// In the dives' own convention: the wall clock written as UTC.
  final DateTime now;
  final String? currency;
}

String siteMapSizeByLabel(SiteMapSizeBy s, AppLocalizations l10n) =>
    switch (s) {
      SiteMapSizeBy.dives => l10n.insights_map_size_dives,
      SiteMapSizeBy.time => l10n.insights_map_size_time,
      SiteMapSizeBy.species => l10n.insights_map_size_species,
      SiteMapSizeBy.money => l10n.insights_map_size_money,
      SiteMapSizeBy.same => l10n.insights_map_size_same,
    };

String siteMapMeasureLabel(SiteMapMeasure m, AppLocalizations l10n) =>
    switch (m) {
      SiteMapMeasure.deepest => l10n.insights_map_measure_deepest,
      SiteMapMeasure.averageDepth => l10n.insights_focus_metric_avgDepth,
      SiteMapMeasure.waterTemperature => l10n.insights_focus_metric_waterTemp,
      SiteMapMeasure.rating => l10n.insights_map_measure_rating,
      SiteMapMeasure.species => l10n.insights_map_measure_species,
      SiteMapMeasure.spentPerDive => l10n.insights_map_measure_spentPerDive,
      SiteMapMeasure.firstVisit => l10n.insights_map_measure_firstVisit,
      SiteMapMeasure.lastVisit => l10n.insights_map_measure_lastVisit,
      SiteMapMeasure.yearChange => l10n.insights_map_measure_yearChange,
      SiteMapMeasure.gearShare => l10n.insights_map_measure_gearShare,
    };

String siteMapCategoryLabel(SiteMapCategory c, AppLocalizations l10n) =>
    switch (c) {
      SiteMapCategory.diveType => l10n.insights_focus_factor_diveType,
      SiteMapCategory.gas => l10n.insights_focus_factor_gas,
      SiteMapCategory.circuit => l10n.insights_map_category_circuit,
      SiteMapCategory.entry => l10n.insights_focus_factor_entryMethod,
      SiteMapCategory.waterType => l10n.insights_focus_factor_waterType,
      SiteMapCategory.visibility => l10n.insights_focus_factor_visibility,
      SiteMapCategory.tide => l10n.insights_map_category_tide,
      SiteMapCategory.tag => l10n.insights_map_category_tag,
      SiteMapCategory.customField => l10n.insights_map_category_customField,
      SiteMapCategory.course => l10n.insights_map_category_course,
    };

/// A measure's value as the legend and the card show it: depth and
/// temperature in the diver's units, a rating to one decimal, species as a
/// count, money in [SiteMapFormat.currency], a first visit as its month, a
/// last visit as its age, the 12-month change signed, gear as a percentage.
String formatSiteMapMeasure(SiteMapMeasure m, double value, SiteMapFormat f) =>
    switch (m) {
      SiteMapMeasure.deepest ||
      SiteMapMeasure.averageDepth => f.units.formatDepth(value, decimals: 0),
      SiteMapMeasure.waterTemperature => f.units.formatTemperature(
        value,
        decimals: 0,
      ),
      SiteMapMeasure.rating => formatFixedForDisplay(value, 1),
      SiteMapMeasure.species => f.l10n.insights_map_species_count(
        value.round(),
      ),
      SiteMapMeasure.spentPerDive => _money(value, f),
      SiteMapMeasure.firstVisit => DateFormat.yMMM(
        f.l10n.localeName,
      ).format(_date(value)),
      SiteMapMeasure.lastVisit => _ago(_age(_date(value), f), f),
      SiteMapMeasure.yearChange => _signed(value),
      SiteMapMeasure.gearShare => NumberFormat.percentPattern(
        f.l10n.localeName,
      ).format(value / 100),
    };

/// One legend row's span of [m], from [from] to [to]: first visits as years,
/// or as months when the whole range ([rangeMin] to [rangeMax], the row's
/// own span when not given) is under two years; last visits as ages; the
/// rest as two formatted values. One value when both ends read the same.
String formatSiteMapRange(
  SiteMapMeasure m,
  double from,
  double to,
  SiteMapFormat f, {
  double? rangeMin,
  double? rangeMax,
}) {
  switch (m) {
    case SiteMapMeasure.firstVisit:
      final inMonths =
          _date(rangeMax ?? to).difference(_date(rangeMin ?? from)).inDays <
          2 * _daysPerYear;
      final format = inMonths
          ? DateFormat.yMMM(f.l10n.localeName).format
          : (DateTime d) => '${d.year}';
      return _span(format(_date(from)), format(_date(to)));
    case SiteMapMeasure.lastVisit:
      // The later visit is the smaller age, so it names the start.
      return _ageSpan(_age(_date(to), f), _age(_date(from), f), f);
    default:
      return _span(
        formatSiteMapMeasure(m, from, f),
        formatSiteMapMeasure(m, to, f),
      );
  }
}

String _span(String a, String b) => a == b ? a : '$a\u2013$b';

DateTime _date(double ms) =>
    DateTime.fromMillisecondsSinceEpoch(ms.round(), isUtc: true);

/// How long ago something was, in the unit it reads best in.
enum _AgeUnit { underMonth, months, years }

typedef _Age = ({_AgeUnit unit, int count});

/// How long before [SiteMapFormat.now] [when] was: under a month, months up
/// to two years, then years.
_Age _age(DateTime when, SiteMapFormat f) {
  final days = f.now.difference(when).inDays;
  final months = (days / _daysPerMonth).floor();
  if (months < 1) return (unit: _AgeUnit.underMonth, count: 0);
  if (months < 24) return (unit: _AgeUnit.months, count: months);
  return (unit: _AgeUnit.years, count: (days / _daysPerYear).floor());
}

/// An age as the card says it: "Within the last month", "3 months ago".
String _ago(_Age age, SiteMapFormat f) => switch (age.unit) {
  _AgeUnit.underMonth => f.l10n.insights_map_lastVisit_withinMonth,
  _AgeUnit.months => f.l10n.insights_map_lastVisit_monthsAgo(age.count),
  _AgeUnit.years => f.l10n.insights_map_lastVisit_yearsAgo(age.count),
};

/// An age on its own, as a legend row names it.
String _ageAlone(_Age age, SiteMapFormat f) => switch (age.unit) {
  _AgeUnit.underMonth => f.l10n.insights_map_age_underMonth,
  _AgeUnit.months => f.l10n.insights_map_age_months(age.count),
  _AgeUnit.years => f.l10n.insights_map_age_years(age.count),
};

/// A legend row's span of ages, "2\u20135 years" when both ends share a unit
/// (an age under a month counts as 0 months), else the two ages joined.
String _ageSpan(_Age a, _Age b, SiteMapFormat f) {
  if (a == b) return _ageAlone(a, f);
  final aMonths = a.unit == _AgeUnit.underMonth ? 0 : a.count;
  if (b.unit == _AgeUnit.months &&
      (a.unit == _AgeUnit.months || a.unit == _AgeUnit.underMonth)) {
    return f.l10n.insights_map_age_monthsRange(b.count, aMonths);
  }
  if (a.unit == _AgeUnit.years && b.unit == _AgeUnit.years) {
    return f.l10n.insights_map_age_yearsRange(b.count, a.count);
  }
  return _span(_ageAlone(a, f), _ageAlone(b, f));
}

String _signed(double value) {
  final n = value.round();
  return n > 0 ? '+$n' : '$n';
}

String _money(double value, SiteMapFormat f) {
  final currency = f.currency;
  return currency == null
      ? formatFixedForDisplay(value, 0)
      : formatMoney(value, currency);
}

/// A size value: a dive count, time underwater in hours and minutes, a
/// species count or money.
String formatSiteMapSize(SiteMapSizeBy s, double value, SiteMapFormat f) =>
    switch (s) {
      SiteMapSizeBy.dives ||
      SiteMapSizeBy.same => f.l10n.insights_map_card_dives(value.round()),
      SiteMapSizeBy.time => formatTimeAtDepth(
        f.l10n,
        (value / Duration.secondsPerMinute).round(),
        hours: true,
      ),
      SiteMapSizeBy.species => f.l10n.insights_map_species_count(value.round()),
      SiteMapSizeBy.money => _money(value, f),
    };

/// What a bubble with no value under [colorBy] is called in the legend and
/// the card, in the choice's own words where it has them.
String siteMapNoValueLabel(
  SiteMapColorBy colorBy,
  AppLocalizations l10n, {
  String? currency,
}) => switch (colorBy) {
  SiteMapColorMeasure(measure: SiteMapMeasure.species) =>
    l10n.insights_map_noValue_species,
  SiteMapColorMeasure(measure: SiteMapMeasure.spentPerDive) =>
    currency == null
        ? l10n.insights_map_legend_noData
        : l10n.insights_map_noValue_money(currency),
  SiteMapColorMeasure(measure: SiteMapMeasure.yearChange) =>
    l10n.insights_map_noValue_yearChange,
  SiteMapColorCategory(category: SiteMapCategory.tide) =>
    l10n.insights_map_noValue_tide,
  SiteMapColorCategory(category: SiteMapCategory.tag) =>
    l10n.insights_map_noValue_tag,
  SiteMapColorCategory(category: SiteMapCategory.customField) =>
    l10n.insights_map_noValue_customField,
  SiteMapColorCategory(category: SiteMapCategory.course) =>
    l10n.insights_map_noValue_course,
  _ => l10n.insights_map_legend_noData,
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
  if (key == kSiteMapNoValueKey) {
    return siteMapNoValueLabel(SiteMapColorCategory(category), l10n);
  }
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
    SiteMapCategory.tide => switch (TideState.values
        .where((t) => t.name == key)
        .firstOrNull) {
      final state? => state.localizedName(l10n),
      null => key,
    },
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
    case SiteMapCategory.tide:
      final state = _tideOrder.indexOf(key);
      return state < 0 ? MapDataColors.other : MapDataColors.categorical[state];
    case SiteMapCategory.visibility:
      final band = _visibilityBandOrder.indexOf(key);
      return band < 0
          ? MapDataColors.other
          : MapDataColors.sequentialAt(band, _visibilityBandOrder.length);
    case SiteMapCategory.diveType ||
        SiteMapCategory.circuit ||
        SiteMapCategory.entry ||
        SiteMapCategory.waterType ||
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
      SiteMapCategory.tide => _tideOrder,
      _ => null,
    };
