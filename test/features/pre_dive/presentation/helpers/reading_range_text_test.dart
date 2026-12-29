import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_checklist_template.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_session.dart';
import 'package:submersion/features/pre_dive/presentation/helpers/reading_range_text.dart';
import 'package:submersion/l10n/arb/app_localizations_de.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

void main() {
  final l10n = AppLocalizationsEn();
  final now = DateTime(2026, 12, 13);

  // Numbers follow Intl.defaultLocale, a process global the app sets.
  late String? previousLocale;
  setUp(() {
    previousLocale = Intl.defaultLocale;
    Intl.defaultLocale = 'en_US';
  });
  tearDown(() => Intl.defaultLocale = previousLocale);

  PreDiveSessionItem value(
    double number, {
    double? min,
    double? max,
    String? unit,
    String? label,
  }) => PreDiveSessionItem(
    id: 'i1',
    sessionId: 's1',
    title: 'Battery check',
    itemType: PreDiveItemType.value,
    valueNumber: number,
    valueMin: min,
    valueMax: max,
    valueUnit: unit,
    valueLabel: label,
    createdAt: now,
    updatedAt: now,
  );

  PreDiveSessionItem linearity({
    required double air,
    required double o2,
    double? min,
    double? max,
  }) => PreDiveSessionItem(
    id: 'i1',
    sessionId: 's1',
    title: 'Cell 1 mV in O2',
    itemType: PreDiveItemType.cellLinearity,
    valueNumber: o2,
    sourceValueNumber: air,
    valueUnit: 'mV',
    valueMin: min,
    valueMax: max,
    createdAt: now,
    updatedAt: now,
  );

  test('both limits use the between form', () {
    expect(
      outOfRangeMessage(
        l10n,
        value(38, min: 50, max: 62, unit: 'mV', label: 'Cell 3 mV in O2'),
      ),
      'Cell 3 mV in O2: you entered 38 mV. Expected 50 mV to 62 mV.',
    );
  });

  test('a minimum alone uses at least', () {
    expect(
      outOfRangeMessage(l10n, value(7.1, min: 7.6, unit: 'V', label: 'Ext 9V')),
      'Ext 9V: you entered 7.1 V. Expected at least 7.6 V.',
    );
  });

  test('a maximum alone uses at most', () {
    expect(
      outOfRangeMessage(l10n, value(4, max: 3.5, unit: 'bar', label: 'Drop')),
      'Drop: you entered 4 bar. Expected at most 3.5 bar.',
    );
  });

  test('no label falls back to the title, no unit leaves bare numbers', () {
    expect(
      outOfRangeMessage(l10n, value(1, min: 2)),
      'Battery check: you entered 1. Expected at least 2.',
    );
  });

  test('a linearity item reports the percentage against its floor', () {
    // 43.5 / (10.0 / 0.209) = 90.9%
    expect(
      outOfRangeMessage(l10n, linearity(air: 10, o2: 43.5, min: 95)),
      'Linearity: you entered 91%. Expected at least 95%.',
    );
  });

  test('a linearity just under its floor never reads as the floor', () {
    // 45.4 / (10.0 / 0.209) = 94.886%, which rounds to 95%.
    final probe = linearity(air: 10, o2: 45.4, min: 95);
    expect(probe.valueOutOfRange, isTrue);
    expect(
      outOfRangeMessage(l10n, probe),
      'Linearity: you entered 94.8%. Expected at least 95%.',
    );
  });

  test('a linearity just over its ceiling never reads as the ceiling', () {
    // 50.3 / (10.0 / 0.209) = 105.127%, which rounds to 105%.
    final probe = linearity(air: 10, o2: 50.3, min: 95, max: 105);
    expect(probe.valueOutOfRange, isTrue);
    expect(
      outOfRangeMessage(l10n, probe),
      'Linearity: you entered 105.2%. Expected 95% to 105%.',
    );
  });

  test('inverted limits read the right way round', () {
    expect(
      outOfRangeMessage(
        l10n,
        value(5, min: 62, max: 50, unit: 'mV', label: 'Cell 1'),
      ),
      'Cell 1: you entered 5 mV. Expected 50 mV to 62 mV.',
    );
  });

  test('a reading between inverted limits is in range', () {
    expect(value(55, min: 62, max: 50).valueOutOfRange, isFalse);
    expect(value(49, min: 62, max: 50).valueOutOfRange, isTrue);
    expect(value(63, min: 62, max: 50).valueOutOfRange, isTrue);
  });

  group('the expected range of a reading', () {
    test('names both limits, one, or none', () {
      expect(
        expectedRangeLine(l10n, value(0, min: 8.5, max: 13, unit: 'mV')),
        'Expected 8.5 to 13 mV',
      );
      expect(
        expectedRangeLine(l10n, value(0, min: 62, max: 50, unit: 'mV')),
        'Expected 50 to 62 mV',
      );
      expect(
        expectedRangeLine(l10n, value(0, min: 7.6, unit: 'V')),
        'Expected at least 7.6 V',
      );
      expect(expectedRangeLine(l10n, value(0, max: 3)), 'Expected at most 3');
      expect(expectedRangeLine(l10n, value(0)), isNull);
    });

    test('is a percentage for a linearity item', () {
      expect(
        expectedRangeLine(l10n, linearity(air: 10, o2: 48, min: 95)),
        'Expected at least 95%',
      );
      expect(
        expectedRangeLine(l10n, linearity(air: 10, o2: 48, min: 95, max: 105)),
        'Expected 95 to 105%',
      );
    });
  });

  test('numbers follow the diver\'s decimal separator', () {
    Intl.defaultLocale = 'de';
    expect(
      outOfRangeMessage(
        AppLocalizationsDe(),
        value(7.1, min: 7.6, unit: 'V', label: '9V'),
      ),
      allOf(contains('7,1 V'), contains('7,6 V')),
    );
  });
}
