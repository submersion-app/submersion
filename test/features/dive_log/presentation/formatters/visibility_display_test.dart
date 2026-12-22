// `show Locale` on purpose: flutter/widgets.dart exports a Visibility widget
// that collides with the app's Visibility enum.
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/domain/visibility/visibility_range.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/presentation/formatters/visibility_display.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

void main() {
  const metric = UnitFormatter(AppSettings(depthUnit: DepthUnit.meters));
  const imperial = UnitFormatter(AppSettings(depthUnit: DepthUnit.feet));

  late AppLocalizations en;

  setUpAll(() async {
    en = await AppLocalizations.delegate.load(const Locale('en'));
  });

  group('parseVisibilityInput', () {
    test('parses a plain metric entry', () {
      expect(parseVisibilityInput('6', metric), 6.0);
      expect(parseVisibilityInput('6.4', metric), closeTo(6.4, 0.0001));
    });

    test('converts an imperial entry to meters for storage', () {
      expect(parseVisibilityInput('20', imperial), closeTo(6.096, 0.001));
    });

    test('tolerates surrounding whitespace', () {
      expect(parseVisibilityInput('  6  ', metric), 6.0);
    });

    test('returns null for an empty field', () {
      expect(parseVisibilityInput('', metric), isNull);
      expect(parseVisibilityInput('   ', metric), isNull);
    });

    test('returns null rather than zero for unparseable text', () {
      // The regression this guards: `double.tryParse(..) ?? 0` persisted a
      // measured zero for junk input, which then binned the dive as the worst
      // band. Unknown visibility must stay unknown.
      expect(parseVisibilityInput('abc', metric), isNull);
      expect(parseVisibilityInput('--', metric), isNull);
    });

    test('reads a lone wrong decimal separator as the diver meant it', () {
      // Under #1091 "6,4" on an English device was rejected rather than
      // misread as 64. Smart parsing (#1876, #1900) reads the single comma
      // with a non-three-digit tail as the decimal separator: 6.4, not 64.
      expect(parseVisibilityInput('6,4', metric), closeTo(6.4, 0.0001));
    });

    test('returns null for a negative entry', () {
      expect(parseVisibilityInput('-5', metric), isNull);
    });

    test('accepts an explicit zero, which is a real measurement', () {
      // Zero visibility is a genuine silt-out reading; only *unparseable*
      // input is unknown.
      expect(parseVisibilityInput('0', metric), 0.0);
    });
  });

  group('visibilityBandName', () {
    test('names every band', () {
      expect(visibilityBandName(VisibilityBand.excellent, en), 'Excellent');
      expect(visibilityBandName(VisibilityBand.good, en), 'Good');
      expect(visibilityBandName(VisibilityBand.moderate, en), 'Moderate');
      expect(visibilityBandName(VisibilityBand.poor, en), 'Poor');
    });
  });

  group('visibilityName (coarse pre-v144 bucket, issue #1608)', () {
    test('names every bucket', () {
      for (final v in Visibility.values) {
        expect(visibilityName(v, en), isNotEmpty, reason: v.name);
      }
      expect(visibilityName(Visibility.excellent, en), contains('Excellent'));
      expect(visibilityName(Visibility.poor, en), contains('Poor'));
    });
  });

  group('formatMeasuredVisibility', () {
    // Issue #5214: 0.5 m showed as 1 m on the dive.
    test('a distance under 2 m keeps its decimal', () {
      expect(
        formatMeasuredVisibility(0.5, VisibilityScale.coldWater, en, metric),
        startsWith('0.5m'),
      );
      expect(
        formatDiveVisibilityPlain(
          meters: 0.5,
          range: null,
          legacy: null,
          l10n: en,
          units: metric,
        ),
        '0.5m',
      );
    });

    test('shows the distance and the calibrated adjective', () {
      final text = formatMeasuredVisibility(
        6,
        VisibilityScale.coldWater,
        en,
        metric,
      );
      expect(text, contains('Good'));
      expect(text, contains('6'));
    });

    test('the same distance re-labels under a different calibration', () {
      // The whole point of storing the measurement: only the adjective moves.
      final cold = formatMeasuredVisibility(
        6,
        VisibilityScale.coldWater,
        en,
        metric,
      );
      final tropical = formatMeasuredVisibility(
        6,
        VisibilityScale.tropical,
        en,
        metric,
      );
      expect(cold, contains('Good'));
      expect(tropical, contains('Moderate'));
    });

    test('imperial converts the distance but not the band', () {
      final text = formatMeasuredVisibility(
        6,
        VisibilityScale.coldWater,
        en,
        imperial,
      );
      // 6 m is roughly 20 ft; the band is decided on the metric value.
      expect(text, contains('20'));
      expect(text, contains('ft'));
      expect(text, contains('Good'));
    });

    test('a 12 m cold-water day reads Excellent', () {
      expect(
        formatMeasuredVisibility(12, VisibilityScale.coldWater, en, metric),
        contains('Excellent'),
      );
    });
  });

  group('formatDiveVisibility (issue #2055)', () {
    test('a measured-only dive shows the measurement', () {
      // The shape every dive saved since v144 has: the repository clears the
      // legacy bucket once a distance is stored.
      expect(
        formatDiveVisibility(
          meters: 12,
          range: null,
          legacy: null,
          scale: VisibilityScale.tropical,
          l10n: en,
          units: metric,
        ),
        formatMeasuredVisibility(12, VisibilityScale.tropical, en, metric),
      );
    });

    test('the measurement wins over a legacy bucket', () {
      expect(
        formatDiveVisibility(
          meters: 12,
          range: null,
          legacy: Visibility.excellent,
          scale: VisibilityScale.tropical,
          l10n: en,
          units: metric,
        ),
        formatMeasuredVisibility(12, VisibilityScale.tropical, en, metric),
      );
    });

    test('a pre-v144 dive falls back to its bucket', () {
      expect(
        formatDiveVisibility(
          meters: null,
          range: null,
          legacy: Visibility.moderate,
          scale: VisibilityScale.tropical,
          l10n: en,
          units: metric,
        ),
        visibilityName(Visibility.moderate, en),
      );
    });

    test('a dive with neither has no visibility', () {
      expect(
        formatDiveVisibility(
          meters: null,
          range: null,
          legacy: null,
          scale: VisibilityScale.tropical,
          l10n: en,
          units: metric,
        ),
        isNull,
      );
    });
  });

  group('visibilityDistributionLabel', () {
    test('the spanning key reads Spans bands (issue #3226)', () {
      expect(
        visibilityDistributionLabel('range_spanning', en, metric),
        'Spans bands',
      );
    });

    test('a band key becomes its localized adjective', () {
      expect(visibilityDistributionLabel('excellent', en, metric), 'Excellent');
      expect(visibilityDistributionLabel('good', en, metric), 'Good');
      expect(visibilityDistributionLabel('moderate', en, metric), 'Moderate');
      expect(visibilityDistributionLabel('poor', en, metric), 'Poor');
    });

    test('a legacy key becomes its range, marked pre-measurement', () {
      final text = visibilityDistributionLabel('legacy_moderate', en, metric);
      expect(text, contains('5'));
      expect(text, contains('15'));
      expect(text, contains('before measurement'));
    });

    test('legacy ranges honour the diver units', () {
      final text = visibilityDistributionLabel('legacy_moderate', en, imperial);
      expect(text, contains('ft'));
    });

    test('an unknown key is surfaced verbatim, not labelled Poor', () {
      // Falling back to a real band would make a repository bug look like a
      // legitimate result.
      expect(visibilityDistributionLabel('nonsense', en, metric), 'nonsense');
    });

    test('an unknown legacy bucket keeps its raw name', () {
      final text = visibilityDistributionLabel('legacy_bogus', en, metric);
      expect(text, contains('bogus'));
    });

    test('a legacy unknown bucket falls back to its name', () {
      // Visibility.unknown has no range, so there is nothing to render.
      final text = visibilityDistributionLabel('legacy_unknown', en, metric);
      expect(text, contains('unknown'));
    });
  });

  group('formatLegacyVisibilityBand', () {
    test('renders a bounded band as a range, never an adjective', () {
      final text = formatLegacyVisibilityBand(Visibility.moderate, en, metric)!;
      expect(text, contains('5'));
      expect(text, contains('15'));
      expect(text, isNot(contains('Moderate')));
    });

    test('uses over phrasing for the unbounded top band', () {
      final text = formatLegacyVisibilityBand(
        Visibility.excellent,
        en,
        metric,
      )!;
      expect(text, contains('over'));
      expect(text, contains('30'));
      expect(text, isNot(contains('Excellent')));
    });

    test('uses under phrasing for the unbounded bottom band', () {
      final text = formatLegacyVisibilityBand(Visibility.poor, en, metric)!;
      expect(text, contains('under'));
      expect(text, contains('5'));
      expect(text, isNot(contains('Poor')));
    });

    test('converts the bounds to the diver units', () {
      final text = formatLegacyVisibilityBand(
        Visibility.moderate,
        en,
        imperial,
      )!;
      // 5 m and 15 m in feet, at the same rounding the formatter uses.
      expect(text, contains(imperial.convertDepth(5).toStringAsFixed(0)));
      expect(text, contains(imperial.convertDepth(15).toStringAsFixed(0)));
      expect(text, contains('ft'));
    });

    test('unknown has no band to render', () {
      expect(
        formatLegacyVisibilityBand(Visibility.unknown, en, metric),
        isNull,
      );
    });
  });

  group('formatVisibilityRange (issue #3226)', () {
    test('a closed range reads low-high in the depth unit', () {
      expect(
        formatVisibilityRange(
          const VisibilityRange(minM: 6, maxM: 12),
          en,
          metric,
        ),
        '6-12 m',
      );
    });

    test('open ends read under / plus', () {
      expect(
        formatVisibilityRange(const VisibilityRange(maxM: 2), en, metric),
        'under 2 m',
      );
      expect(
        formatVisibilityRange(const VisibilityRange(minM: 12), en, metric),
        '12 m+',
      );
    });

    // Issue #5214: a custom edge at 1.5 m read as "under 2 m".
    test('an end under 2 keeps its decimal', () {
      expect(
        formatVisibilityRange(const VisibilityRange(maxM: 1.5), en, metric),
        'under 1.5 m',
      );
      expect(
        formatVisibilityRange(
          const VisibilityRange(minM: 0.5, maxM: 1.5),
          en,
          metric,
        ),
        '0.5-1.5 m',
      );
    });

    test('feet convert each end', () {
      expect(
        formatVisibilityRange(
          const VisibilityRange(minM: 6, maxM: 12),
          en,
          imperial,
        ),
        '20-39 ft',
      );
    });
  });

  group('formatRangeVisibility', () {
    test('adds the band when the range sits inside one', () {
      expect(
        formatRangeVisibility(
          const VisibilityRange(minM: 6, maxM: 12),
          VisibilityScale.coldWater,
          en,
          metric,
        ),
        '6-12 m · Good',
      );
    });

    test('omits the adjective when the range spans bands', () {
      expect(
        formatRangeVisibility(
          const VisibilityRange(minM: 6, maxM: 20),
          VisibilityScale.tropical,
          en,
          metric,
        ),
        '6-20 m',
      );
    });
  });

  group('formatDiveVisibility precedence with a range', () {
    test('a range shows when there is no measurement', () {
      expect(
        formatDiveVisibility(
          meters: null,
          range: const VisibilityRange(minM: 12),
          legacy: null,
          scale: VisibilityScale.coldWater,
          l10n: en,
          units: metric,
        ),
        '12 m+ · Excellent',
      );
    });

    test('a measurement wins over a range carried alongside it', () {
      expect(
        formatDiveVisibility(
          meters: 8,
          range: const VisibilityRange(minM: 6, maxM: 12),
          legacy: null,
          scale: VisibilityScale.coldWater,
          l10n: en,
          units: metric,
        ),
        formatMeasuredVisibility(8, VisibilityScale.coldWater, en, metric),
      );
    });
  });

  group('formatDiveVisibilityPlain (PDF pages)', () {
    String? plain({
      double? meters,
      VisibilityRange? range,
      Visibility? legacy,
    }) => formatDiveVisibilityPlain(
      meters: meters,
      range: range,
      legacy: legacy,
      l10n: en,
      units: metric,
    );

    test('a range renders without an adjective', () {
      expect(plain(range: const VisibilityRange(minM: 6, maxM: 12)), '6-12 m');
    });

    test('precedence is measurement, then range, then bucket', () {
      expect(
        plain(meters: 8, range: const VisibilityRange(minM: 6)),
        metric.formatDistance(8),
      );
      expect(
        plain(range: const VisibilityRange(maxM: 2), legacy: Visibility.good),
        'under 2 m',
      );
      expect(
        plain(legacy: Visibility.good),
        visibilityName(Visibility.good, en),
      );
      expect(plain(), isNull);
    });
  });
}
