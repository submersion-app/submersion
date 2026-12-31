import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/theme/app_colors.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/insights/domain/map/site_map_options.dart';
import 'package:submersion/features/insights/domain/map/site_map_scales.dart';
import 'package:submersion/features/insights/presentation/formatters/site_map_labels.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));
  const metric = UnitFormatter(AppSettings());
  final imperial = UnitFormatter(
    const AppSettings().copyWith(
      depthUnit: DepthUnit.feet,
      temperatureUnit: TemperatureUnit.fahrenheit,
    ),
  );

  // Month names come from intl's locale data, which the app loads at start.
  setUpAll(() => initializeDateFormatting('en'));

  final now = DateTime.utc(2026, 12, 18, 12);
  SiteMapFormat fmt(UnitFormatter units, {String? currency}) =>
      SiteMapFormat(units: units, l10n: l10n, now: now, currency: currency);

  group('option labels', () {
    test('every size, measure and category has a label', () {
      for (final s in SiteMapSizeBy.values) {
        expect(siteMapSizeByLabel(s, l10n), isNotEmpty);
      }
      for (final m in SiteMapMeasure.values) {
        expect(siteMapMeasureLabel(m, l10n), isNotEmpty);
      }
      for (final c in SiteMapCategory.values) {
        expect(siteMapCategoryLabel(c, l10n), isNotEmpty);
      }
      expect(
        siteMapMeasureLabel(SiteMapMeasure.deepest, l10n),
        'Deepest depth',
      );
      expect(siteMapCategoryLabel(SiteMapCategory.circuit, l10n), 'Circuit');
    });
  });

  group('formatSiteMapMeasure', () {
    test('depth follows the diver\'s units', () {
      expect(
        formatSiteMapMeasure(SiteMapMeasure.deepest, 30, fmt(metric)),
        contains('30'),
      );
      expect(
        formatSiteMapMeasure(SiteMapMeasure.deepest, 30, fmt(imperial)),
        contains('98'),
      );
    });

    test('temperature follows the diver\'s units', () {
      expect(
        formatSiteMapMeasure(
          SiteMapMeasure.waterTemperature,
          25,
          fmt(imperial),
        ),
        contains('77'),
      );
    });

    test('a rating keeps one decimal', () {
      expect(
        formatSiteMapMeasure(SiteMapMeasure.rating, 4.25, fmt(metric)),
        '4.3',
      );
    });
  });

  group('formatSiteMapSize', () {
    test('dives read as a count, time in hours and minutes', () {
      expect(formatSiteMapSize(SiteMapSizeBy.dives, 9, fmt(metric)), '9 dives');
      expect(formatSiteMapSize(SiteMapSizeBy.dives, 1, fmt(metric)), '1 dive');
      expect(
        formatSiteMapSize(SiteMapSizeBy.time, 65 * 60, fmt(metric)),
        '1h 5m',
      );
      expect(
        formatSiteMapSize(SiteMapSizeBy.time, 40 * 60, fmt(metric)),
        '40 min',
      );
    });
  });

  group('siteMapKeyLabel', () {
    test('names known keys in each category', () {
      expect(
        siteMapKeyLabel(SiteMapCategory.gas, 'nitrox', l10n, metric),
        'Nitrox',
      );
      expect(
        siteMapKeyLabel(SiteMapCategory.circuit, 'ccr', l10n, metric),
        'Closed Circuit Rebreather',
      );
      expect(
        siteMapKeyLabel(SiteMapCategory.waterType, 'fresh', l10n, metric),
        isNot('fresh'),
      );
    });

    test('an unknown key shows as it is, and no value as No data', () {
      expect(
        siteMapKeyLabel(SiteMapCategory.circuit, 'apnea', l10n, metric),
        'apnea',
      );
      expect(
        siteMapKeyLabel(
          SiteMapCategory.diveType,
          'my-custom-type',
          l10n,
          metric,
        ),
        isNotEmpty,
      );
      // Step 1's categories; step 2's speak in their own words (below).
      for (final c in [
        SiteMapCategory.diveType,
        SiteMapCategory.gas,
        SiteMapCategory.circuit,
        SiteMapCategory.entry,
        SiteMapCategory.waterType,
        SiteMapCategory.visibility,
      ]) {
        expect(siteMapKeyLabel(c, kSiteMapNoValueKey, l10n, metric), 'No data');
      }
    });
  });

  group('siteMapKeyColor', () {
    test('gas keys take the app\'s gas colors', () {
      expect(
        siteMapKeyColor(SiteMapCategory.gas, 'air', const []),
        AppColors.air,
      );
      expect(
        siteMapKeyColor(SiteMapCategory.gas, 'nitrox', const []),
        AppColors.nitrox,
      );
      expect(
        siteMapKeyColor(SiteMapCategory.gas, 'trimix', const []),
        AppColors.trimix,
      );
    });

    test('visibility bands follow the ramp, poor to excellent', () {
      final colors = [
        for (final b in ['poor', 'moderate', 'good', 'excellent'])
          siteMapKeyColor(SiteMapCategory.visibility, b, const []),
      ];
      for (var i = 0; i < 4; i++) {
        expect(colors[i], MapDataColors.sequentialAt(i, 4));
      }
      expect(
        siteMapKeyColor(SiteMapCategory.visibility, 'legacy_good', const []),
        MapDataColors.other,
      );
    });

    test('other categories color by rank, the rest as Other', () {
      const ranked = ['shore', 'boat'];
      expect(
        siteMapKeyColor(SiteMapCategory.entry, 'shore', ranked),
        MapDataColors.categorical[0],
      );
      expect(
        siteMapKeyColor(SiteMapCategory.entry, 'boat', ranked),
        MapDataColors.categorical[1],
      );
      expect(
        siteMapKeyColor(SiteMapCategory.entry, 'liveaboard', ranked),
        MapDataColors.other,
      );
    });
  });

  group('step 2 labels and formats', () {
    test('the new choices have their own labels', () {
      expect(siteMapSizeByLabel(SiteMapSizeBy.species, l10n), 'Species seen');
      expect(siteMapSizeByLabel(SiteMapSizeBy.money, l10n), 'Money spent');
      expect(
        siteMapMeasureLabel(SiteMapMeasure.spentPerDive, l10n),
        'Spent per dive',
      );
      expect(
        siteMapMeasureLabel(SiteMapMeasure.yearChange, l10n),
        'Last 12 months vs the 12 before',
      );
      expect(siteMapMeasureLabel(SiteMapMeasure.gearShare, l10n), 'Gear used');
      expect(siteMapCategoryLabel(SiteMapCategory.tide, l10n), 'Tide');
      expect(
        siteMapCategoryLabel(SiteMapCategory.course, l10n),
        'Training course',
      );
    });

    test('each new measure formats its own way', () {
      final f = fmt(metric, currency: 'USD');
      expect(formatSiteMapMeasure(SiteMapMeasure.species, 12, f), '12 species');
      expect(
        formatSiteMapMeasure(SiteMapMeasure.spentPerDive, 85, f),
        contains('85'),
      );
      expect(
        formatSiteMapMeasure(
          SiteMapMeasure.firstVisit,
          DateTime.utc(2014, 3, 9).millisecondsSinceEpoch.toDouble(),
          f,
        ),
        'Mar 2014',
      );
      expect(
        formatSiteMapMeasure(
          SiteMapMeasure.lastVisit,
          DateTime.utc(2026, 9, 10).millisecondsSinceEpoch.toDouble(),
          f,
        ),
        '3 months ago',
      );
      expect(formatSiteMapMeasure(SiteMapMeasure.yearChange, 3, f), '+3');
      expect(formatSiteMapMeasure(SiteMapMeasure.yearChange, -2, f), '-2');
      expect(formatSiteMapMeasure(SiteMapMeasure.yearChange, 0, f), '0');
      expect(formatSiteMapMeasure(SiteMapMeasure.gearShare, 62.5, f), '63%');
    });

    test('ages read in months, then years, under a month at the start', () {
      double daysAgo(int days) =>
          now.subtract(Duration(days: days)).millisecondsSinceEpoch.toDouble();
      final f = fmt(metric);
      expect(
        formatSiteMapMeasure(SiteMapMeasure.lastVisit, daysAgo(5), f),
        'Within the last month',
      );
      expect(
        formatSiteMapMeasure(SiteMapMeasure.lastVisit, daysAgo(400), f),
        '13 months ago',
      );
      expect(
        formatSiteMapMeasure(SiteMapMeasure.lastVisit, daysAgo(1200), f),
        '3 years ago',
      );
    });

    test('legend ranges: years for first visits, ages for last visits', () {
      final f = fmt(metric);
      double ms(DateTime d) => d.millisecondsSinceEpoch.toDouble();
      expect(
        formatSiteMapRange(
          SiteMapMeasure.firstVisit,
          ms(DateTime.utc(2014, 3)),
          ms(DateTime.utc(2017, 8)),
          f,
        ),
        '2014\u20132017',
      );
      expect(
        formatSiteMapRange(
          SiteMapMeasure.firstVisit,
          ms(DateTime.utc(2025, 3)),
          ms(DateTime.utc(2025, 11)),
          f,
        ),
        'Mar 2025\u2013Nov 2025',
      );
      expect(
        formatSiteMapRange(
          SiteMapMeasure.lastVisit,
          ms(DateTime.utc(2021, 1, 1)),
          ms(DateTime.utc(2024, 6, 1)),
          f,
        ),
        '2\u20135 years',
      );
      expect(
        formatSiteMapRange(SiteMapMeasure.deepest, 10, 22, f),
        '10m\u201322m',
      );
    });

    test('a short last-visit span reads in months from 0', () {
      double ms(DateTime d) => d.millisecondsSinceEpoch.toDouble();
      expect(
        formatSiteMapRange(
          SiteMapMeasure.lastVisit,
          ms(DateTime.utc(2026, 6, 1)),
          ms(DateTime.utc(2026, 12, 10)),
          fmt(metric),
        ),
        '0\u20136 months',
      );
    });

    test('German reads the card in the dative and the legend in the '
        'nominative', () {
      final de = lookupAppLocalizations(const Locale('de'));
      final f = SiteMapFormat(units: metric, l10n: de, now: now);
      double daysAgo(int days) =>
          now.subtract(Duration(days: days)).millisecondsSinceEpoch.toDouble();
      expect(
        formatSiteMapMeasure(SiteMapMeasure.lastVisit, daysAgo(5), f),
        'Im letzten Monat',
      );
      expect(
        formatSiteMapMeasure(SiteMapMeasure.lastVisit, daysAgo(1200), f),
        'vor 3 Jahren',
      );
      expect(
        formatSiteMapRange(
          SiteMapMeasure.lastVisit,
          DateTime.utc(2021).millisecondsSinceEpoch.toDouble(),
          DateTime.utc(2024, 6).millisecondsSinceEpoch.toDouble(),
          f,
        ),
        '2\u20135 Jahre',
      );
    });

    test('first visit rows read in years whenever the whole range is two '
        'years or more', () {
      double ms(DateTime d) => d.millisecondsSinceEpoch.toDouble();
      expect(
        formatSiteMapRange(
          SiteMapMeasure.firstVisit,
          ms(DateTime.utc(2016, 3)),
          ms(DateTime.utc(2017, 8)),
          fmt(metric),
          rangeMin: ms(DateTime.utc(2010)),
          rangeMax: ms(DateTime.utc(2024)),
        ),
        '2016\u20132017',
      );
    });

    test('the empty key reads in the category\'s own words', () {
      expect(
        siteMapKeyLabel(SiteMapCategory.course, '', l10n, metric),
        'No course dives',
      );
      expect(siteMapKeyLabel(SiteMapCategory.tag, '', l10n, metric), 'No tags');
      expect(siteMapKeyLabel(SiteMapCategory.gas, '', l10n, metric), 'No data');
    });

    test('species and money sizes format as counts and money', () {
      final f = fmt(metric, currency: 'EUR');
      expect(formatSiteMapSize(SiteMapSizeBy.species, 1, f), '1 species');
      expect(
        formatSiteMapSize(SiteMapSizeBy.money, 1200, f),
        contains('1,200'),
      );
    });

    test("no-value labels speak in the choice's words", () {
      String label(SiteMapColorBy c) =>
          siteMapNoValueLabel(c, l10n, currency: 'USD');
      expect(
        label(const SiteMapColorMeasure(SiteMapMeasure.species)),
        'No species logged',
      );
      expect(
        label(const SiteMapColorMeasure(SiteMapMeasure.spentPerDive)),
        'No money in USD',
      );
      expect(
        label(const SiteMapColorMeasure(SiteMapMeasure.yearChange)),
        'No dives in either period',
      );
      expect(
        label(const SiteMapColorCategory(SiteMapCategory.tide)),
        'No tide recorded',
      );
      expect(label(const SiteMapColorCategory(SiteMapCategory.tag)), 'No tags');
      expect(
        label(const SiteMapColorCategory(SiteMapCategory.customField)),
        'Field not set',
      );
      expect(
        label(const SiteMapColorCategory(SiteMapCategory.course)),
        'No course dives',
      );
      expect(
        label(const SiteMapColorMeasure(SiteMapMeasure.deepest)),
        'No data',
      );
    });

    test('tide keeps a fixed order and the tide state names', () {
      expect(siteMapFixedKeyOrder(SiteMapCategory.tide), [
        'rising',
        'slackHigh',
        'falling',
        'slackLow',
      ]);
      expect(
        siteMapKeyLabel(SiteMapCategory.tide, 'rising', l10n, metric),
        isNot('rising'),
      );
      expect(
        siteMapKeyLabel(SiteMapCategory.tag, 'Night', l10n, metric),
        'Night',
      );
      expect(
        siteMapKeyColor(SiteMapCategory.tide, 'falling', const []),
        MapDataColors.categorical[2],
      );
      expect(
        siteMapKeyColor(SiteMapCategory.tide, 'surge', const []),
        MapDataColors.other,
      );
    });
  });
}
