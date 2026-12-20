import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/dive_log/presentation/widgets/active_filter_chip_labels.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_de.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

/// Chip text is translated, never assembled from English fragments. German
/// is the probe: an English literal cannot pass for it by accident.
void main() {
  List<String> labels(DiveFilterState f, {bool german = false}) => [
    for (final c in activeFilterChipLabels(
      f,
      german ? AppLocalizationsDe() : AppLocalizationsEn(),
      const AppSettings(),
      siteName: (_) => null,
      speciesName: (_) => null,
      computerName: (_) => null,
    ))
      c.label,
  ];

  test('a weekday count is a translated plural', () {
    expect(labels(const DiveFilterState(weekdays: [6, 7])), ['2 weekdays']);
    expect(labels(const DiveFilterState(weekdays: [1])), ['1 weekday']);
    expect(labels(const DiveFilterState(weekdays: [6, 7]), german: true), [
      '2 Wochentage',
    ]);
  });

  test('bottom time uses the translated minutes unit', () {
    final de = labels(
      const DiveFilterState(minBottomTimeMinutes: 45),
      german: true,
    );
    expect(de.single, contains('45 Min.'));
    expect(de.single, isNot(contains('45 min')));
    final range = labels(
      const DiveFilterState(minBottomTimeMinutes: 30, maxBottomTimeMinutes: 60),
      german: true,
    );
    expect(range.single, contains('60 Min.'));
  });

  // Issue #5214: a 0.5 m bound read as 1 m on the chip.
  test('a visibility bound keeps its decimal under 2', () {
    expect(
      labels(const DiveFilterState(minVisibility: 0.5)).single,
      contains('0.5'),
    );
    expect(
      labels(
        const DiveFilterState(minVisibility: 0.5, maxVisibility: 12.4),
      ).single,
      allOf(contains('0.5'), contains('12'), isNot(contains('12.4'))),
    );
  });

  // Issue #5783: an altitude chip names altitude, so ">800m" is never read
  // as a depth.
  test('an altitude bound names altitude, in its own unit', () {
    expect(labels(const DiveFilterState(minAltitude: 800)), [
      'Altitude over 800m',
    ]);
    expect(labels(const DiveFilterState(maxAltitude: -430)), [
      'Altitude under -430m',
    ]);
    expect(labels(const DiveFilterState(minAltitude: 800, maxAltitude: 2000)), [
      'Altitude 800 to 2,000m',
    ]);
    expect(
      labels(const DiveFilterState(minAltitude: 800), german: true).single,
      contains('H\u00f6he'),
    );
  });

  test('each altitude chip clears only its own bound', () {
    final chips = activeFilterChipLabels(
      const DiveFilterState(minAltitude: 800),
      AppLocalizationsEn(),
      const AppSettings(),
      siteName: (_) => null,
      speciesName: (_) => null,
      computerName: (_) => null,
    );
    final next = chips.single.clear(
      const DiveFilterState(minAltitude: 800, maxDepth: 30),
    );
    expect(next.minAltitude, isNull);
    expect(next.maxDepth, 30);
  });
}
