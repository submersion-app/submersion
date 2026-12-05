import 'package:flutter_test/flutter_test.dart';
// dive_field.dart re-exports the extractor and formatter extensions.
import 'package:submersion/core/constants/dive_field.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/domain/visibility/visibility_range.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

void main() {
  const metric = UnitFormatter(AppSettings(depthUnit: DepthUnit.meters));
  const imperial = UnitFormatter(AppSettings(depthUnit: DepthUnit.feet));

  Dive buildDive({double? visibilityMeters, Visibility? visibility}) => Dive(
    id: 'd1',
    dateTime: DateTime(2026, 3, 28, 10, 0),
    visibilityMeters: visibilityMeters,
    visibility: visibility,
  );

  group('DiveField.visibility extraction', () {
    test('returns the raw metric value for a measured dive', () {
      // Raw, like maxDepth and swellHeight: UnitFormatter converts at render
      // time rather than the extractor baking in a unit.
      expect(
        DiveField.visibility.extractFromDive(buildDive(visibilityMeters: 6.0)),
        6.0,
      );
    });

    test('falls back to the legacy label for a pre-v144 dive', () {
      expect(
        DiveField.visibility.extractFromDive(
          buildDive(visibility: Visibility.moderate),
        ),
        'Moderate (5-15m / 15-50ft)',
      );
    });

    test('prefers the measurement when a dive somehow has both', () {
      expect(
        DiveField.visibility.extractFromDive(
          buildDive(visibilityMeters: 6.0, visibility: Visibility.moderate),
        ),
        6.0,
      );
    });

    test('returns null when neither is set', () {
      expect(DiveField.visibility.extractFromDive(buildDive()), isNull);
    });
  });

  group('DiveField.visibility formatting', () {
    test('formats a measured value as a distance in diver units', () {
      expect(
        DiveField.visibility.formatValue(6.0, metric),
        metric.formatDistance(6.0),
      );
      expect(
        DiveField.visibility.formatValue(6.0, imperial),
        imperial.formatDistance(6.0),
      );
    });

    // Issue #5214: 0.5 m read as "1m" in every table cell.
    test('a measurement under 2 m keeps its decimal', () {
      expect(DiveField.visibility.formatValue(0.5, metric), '0.5m');
      expect(DiveField.visibility.formatValue(1.0, metric), '1m');
      expect(DiveField.visibility.formatValue(12.4, metric), '12m');
    });

    test('a range end under 2 m keeps its decimal', () {
      expect(
        DiveField.visibility.formatValue(
          const VisibilityRange(maxM: 1.5),
          metric,
        ),
        '<1.5m',
      );
    });

    test('passes the legacy label through unchanged', () {
      expect(
        DiveField.visibility.formatValue('Moderate (5-15m / 15-50ft)', metric),
        'Moderate (5-15m / 15-50ft)',
      );
    });

    test('renders null as the standard placeholder', () {
      expect(DiveField.visibility.formatValue(null, metric), '--');
    });
  });

  group('DiveField.visibility for a range dive (issue #3226)', () {
    test('extracts the range and formats it compactly', () {
      final dive = Dive(
        id: 'r',
        dateTime: DateTime.utc(2026, 1, 1),
        visibilityMinMeters: 6,
        visibilityMaxMeters: 12,
      );
      final value = DiveField.visibility.extractFromDive(dive);
      expect(value, const VisibilityRange(minM: 6, maxM: 12));
      expect(DiveField.visibility.formatValue(value, metric), '6-12m');
      expect(
        DiveField.visibility.formatValue(
          const VisibilityRange(maxM: 2),
          metric,
        ),
        '<2m',
      );
      expect(
        DiveField.visibility.formatValue(
          const VisibilityRange(minM: 12),
          metric,
        ),
        '12m+',
      );
    });
  });
}
