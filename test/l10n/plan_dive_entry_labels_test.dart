import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Regression coverage for issue #5576: the dashboard button that opens the
/// dive planner and the Add Dive sheet entry that creates a planned logbook
/// entry were both "Tauchgang planen" in German (and alike in every other
/// language). The planner keeps its own name; every entry point that creates
/// a logbook entry ahead of the dive says "log in advance" instead.
void main() {
  test('English names the planner and the logbook entries apart', () {
    final en = lookupAppLocalizations(const Locale('en'));

    expect(en.planning_card_divePlanner_title, 'Dive Planner');
    expect(en.diveLog_listPage_bottomSheet_planDive, 'Log in advance');
    expect(en.trips_detail_dives_planDive, 'Log a dive in advance');
    expect(en.trips_siteWishes_planDive, 'Log a dive here in advance');
  });

  test('German no longer gives both features the same label', () {
    final de = lookupAppLocalizations(const Locale('de'));

    expect(de.diveLog_listPage_bottomSheet_planDive, 'Vorab erfassen');
    expect(de.trips_detail_dives_planDive, 'Tauchgang vorab erfassen');
  });

  for (final locale in AppLocalizations.supportedLocales) {
    test('${locale.toLanguageTag()}: no logbook entry point reads as the '
        'planner', () {
      final l10n = lookupAppLocalizations(locale);
      final planner = l10n.planning_card_divePlanner_title;
      final entryPoints = {
        'diveLog_listPage_bottomSheet_planDive':
            l10n.diveLog_listPage_bottomSheet_planDive,
        'trips_detail_dives_planDive': l10n.trips_detail_dives_planDive,
        'trips_siteWishes_planDive': l10n.trips_siteWishes_planDive,
      };

      for (final MapEntry(:key, :value) in entryPoints.entries) {
        expect(
          value,
          isNot(planner),
          reason: '$key opens the logbook, not the planner',
        );
      }
    });
  }
}
