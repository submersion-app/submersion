import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/core/utils/visibility_number.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// Issue #5214: a visibility under 2 in the shown unit keeps one decimal, so
/// 0.5 m no longer reads as 1 m; from 2 up it stays whole.
void main() {
  const metric = UnitFormatter(AppSettings(depthUnit: DepthUnit.meters));
  const imperial = UnitFormatter(AppSettings(depthUnit: DepthUnit.feet));

  group('formatVisibility', () {
    test('keeps one decimal below 2 m', () {
      expect(metric.formatVisibility(0.5), '0.5m');
      expect(metric.formatVisibility(1.5), '1.5m');
      expect(metric.formatVisibility(0.25), '0.3m');
      expect(metric.formatVisibility(0.04), '0m');
    });

    test('drops a trailing zero, so a whole metre reads whole', () {
      expect(metric.formatVisibility(1), '1m');
      expect(metric.formatVisibility(0), '0m');
    });

    test('a value that rounds up to 2 reads 2, not 2.0', () {
      expect(metric.formatVisibility(1.97), '2m');
    });

    test('from 2 m up the distance stays whole', () {
      expect(metric.formatVisibility(2), '2m');
      expect(metric.formatVisibility(2.4), '2m');
      expect(metric.formatVisibility(12.5), '13m');
    });

    test('the rule applies to the number in feet', () {
      // 0.5 m is 1.64 ft, under 2 ft; 1 m is 3.28 ft, over it.
      expect(imperial.formatVisibility(0.5), '1.6ft');
      expect(imperial.formatVisibility(1), '3ft');
    });
  });

  group('visibilityNumber', () {
    test('is the same text without the unit symbol', () {
      expect(metric.visibilityNumber(0.5), '0.5');
      expect(metric.visibilityNumber(6), '6');
      expect(imperial.visibilityNumber(0.5), '1.6');
    });
  });

  group('visibilityInputText', () {
    test('seeds an editor at the same precision', () {
      expect(metric.visibilityInputText(0.5), '0.5');
      expect(metric.visibilityInputText(1), '1');
      expect(metric.visibilityInputText(12.4), '12');
      expect(imperial.visibilityInputText(0.5), '1.6');
    });
  });

  group('comma-decimal locale', () {
    late String? previousLocale;

    setUp(() => previousLocale = Intl.defaultLocale);
    tearDown(() => Intl.defaultLocale = previousLocale);

    test('display and input use the locale separator', () {
      Intl.defaultLocale = 'de';
      expect(metric.formatVisibility(0.5), '0,5m');
      expect(metric.visibilityNumber(1.5), '1,5');
      expect(metric.visibilityInputText(0.5), '0,5');
    });
  });
}
