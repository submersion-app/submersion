import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/universal_import/presentation/widgets/import_formats_text.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

void main() {
  // The logbook databases File Import reads where SQLite opens. The web app
  // cannot open any of them (issue #5945).
  const databaseApps = ['MacDive', 'Diving Log', 'DiveMate', 'Shearwater'];
  const fileFormats = ['CSV', 'UDDF', 'Subsurface XML', 'Garmin FIT'];

  List<String> textsOf(ImportFormatsText text) => [
    text.transferSubtitle,
    text.transferAbout,
    text.fileSelection,
  ];

  group('ImportFormatsText', () {
    for (final locale in AppLocalizations.supportedLocales) {
      final l10n = lookupAppLocalizations(locale);

      test('names the logbook databases where SQLite opens ($locale)', () {
        final texts = textsOf(ImportFormatsText(l10n, readsDatabases: true));

        for (final text in texts) {
          for (final app in databaseApps) {
            expect(text, contains(app));
          }
        }
      });

      test('names only the file formats in the web app ($locale)', () {
        final texts = textsOf(ImportFormatsText(l10n, readsDatabases: false));

        for (final text in texts) {
          for (final app in databaseApps) {
            expect(text, isNot(contains(app)));
          }
          for (final format in fileFormats) {
            expect(text, contains(format));
          }
        }
      });
    }

    test('keeps each native text as it was', () {
      final en = lookupAppLocalizations(const Locale('en'));
      final text = ImportFormatsText(en, readsDatabases: true);

      expect(text.transferSubtitle, en.transfer_import_fileImportSubtitle);
      expect(text.transferAbout, en.transfer_import_aboutContent);
      expect(
        text.fileSelection,
        en.universalImport_description_supportedFormats,
      );
    });
  });
}
