import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/insights/domain/map/map_place_records.dart';
import 'package:submersion/features/insights/presentation/formatters/map_place_labels.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The words on a dive center's card and its "Size by" choice (issue #6306).
void main() {
  final en = lookupAppLocalizations(const Locale('en'));

  test('every fill mix is counted under its own name', () {
    expect(
      {for (final mix in MapFillMix.values) mix: fillMixCount(en, mix, 3)},
      {
        MapFillMix.air: '3 air',
        MapFillMix.nitrox: '3 nitrox',
        MapFillMix.oxygen: '3 oxygen',
        MapFillMix.trimix: '3 trimix',
        MapFillMix.heliox: '3 heliox',
        MapFillMix.unknown: '3 mix not recorded',
      },
    );
  });

  test('every size choice has its own label', () {
    expect(
      {for (final by in MapCentreSizeBy.values) by: centreSizeByLabel(en, by)},
      {
        MapCentreSizeBy.dives: 'Dives',
        MapCentreSizeBy.fills: 'Gas fills',
        MapCentreSizeBy.same: 'Same size',
      },
    );
  });
}
