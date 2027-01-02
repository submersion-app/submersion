import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/dive_field.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/environment_enum_display.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The Entry Method and Exit Method cells name a method the way the dive
/// detail page does (issue #6380): the column header says entry or exit, so
/// the cell holds the method alone, in the app language. The shared English
/// [EntryMethod.displayName] says "Shore Entry", which read wrong in the
/// Exit Method column.
void main() {
  late AppLocalizations en;
  late AppLocalizations de;

  setUpAll(() {
    en = lookupAppLocalizations(const Locale('en'));
    de = lookupAppLocalizations(const Locale('de'));
  });

  Dive diveWith({EntryMethod? entry, EntryMethod? exit, DiveSite? site}) =>
      Dive(
        id: 'd',
        dateTime: DateTime(2026, 1, 1),
        entryMethod: entry,
        exitMethod: exit,
        site: site,
      );

  group('with l10n (on-screen table and cards)', () {
    test('a shore exit never reads as an entry', () {
      final dive = diveWith(entry: EntryMethod.shore, exit: EntryMethod.shore);
      expect(DiveField.entryMethod.extractFromDive(dive, l10n: en), 'Shore');
      expect(DiveField.exitMethod.extractFromDive(dive, l10n: en), 'Shore');
    });

    test('a boat exit never reads as an entry', () {
      final dive = diveWith(entry: EntryMethod.boat, exit: EntryMethod.boat);
      expect(DiveField.entryMethod.extractFromDive(dive, l10n: en), 'Boat');
      expect(DiveField.exitMethod.extractFromDive(dive, l10n: en), 'Boat');
    });

    test('names every method in the app language', () {
      for (final method in EntryMethod.values) {
        final dive = diveWith(entry: method, exit: method);
        final entry = DiveField.entryMethod.extractFromDive(dive, l10n: de);
        final exit = DiveField.exitMethod.extractFromDive(dive, l10n: de);
        expect(entry, method.localizedName(de), reason: '$method');
        expect(exit, method.localizedName(de), reason: '$method');
      }
    });

    test('the site fallback for the entry method is localized too', () {
      final dive = diveWith(
        site: const DiveSite(
          id: 's',
          name: 'Site',
          entryMethods: [EntryMethod.shore],
        ),
      );
      expect(DiveField.entryMethod.extractFromDive(dive, l10n: en), 'Shore');
    });

    test('no method stays blank', () {
      final dive = diveWith();
      expect(DiveField.entryMethod.extractFromDive(dive, l10n: en), isNull);
      expect(DiveField.exitMethod.extractFromDive(dive, l10n: en), isNull);
    });
  });
}
