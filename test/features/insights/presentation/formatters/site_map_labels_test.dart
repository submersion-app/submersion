import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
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
        formatSiteMapMeasure(SiteMapMeasure.deepest, 30, metric),
        contains('30'),
      );
      expect(
        formatSiteMapMeasure(SiteMapMeasure.deepest, 30, imperial),
        contains('98'),
      );
    });

    test('temperature follows the diver\'s units', () {
      expect(
        formatSiteMapMeasure(SiteMapMeasure.waterTemperature, 25, imperial),
        contains('77'),
      );
    });

    test('a rating keeps one decimal', () {
      expect(formatSiteMapMeasure(SiteMapMeasure.rating, 4.25, metric), '4.3');
    });
  });

  group('formatSiteMapSize', () {
    test('dives read as a count, time in hours and minutes', () {
      expect(formatSiteMapSize(SiteMapSizeBy.dives, 9, l10n), '9 dives');
      expect(formatSiteMapSize(SiteMapSizeBy.dives, 1, l10n), '1 dive');
      expect(formatSiteMapSize(SiteMapSizeBy.time, 65 * 60, l10n), '1h 5m');
      expect(formatSiteMapSize(SiteMapSizeBy.time, 40 * 60, l10n), '40 min');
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
      for (final c in SiteMapCategory.values) {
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
}
