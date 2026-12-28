import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/l10n/arb/app_localizations.dart';

/// Texts about File Import whose meaning rests on names that a translation
/// can drop or get wrong (issues #5945 and #4165).
void main() {
  const formats = [
    'CSV',
    'UDDF',
    'Subsurface XML',
    'Garmin FIT',
    'MacDive',
    'Diving Log',
    'DiveMate',
    'Shearwater',
  ];

  for (final locale in AppLocalizations.supportedLocales) {
    final l10n = lookupAppLocalizations(locale);

    test('File Import names every format it reads ($locale)', () {
      for (final text in [
        l10n.transfer_import_fileImportSubtitle,
        l10n.transfer_import_aboutContent,
        l10n.universalImport_description_supportedFormats,
      ]) {
        for (final format in formats) {
          expect(text, contains(format));
        }
      }
    });

    test('the kept logs notices name the way to Re-parse ($locale)', () {
      for (final body in [
        l10n.universalImport_summary_noticeProfileUndecodableOnPlatformBody,
        l10n.universalImport_summary_noticeMacdiveLogKeptBody,
      ]) {
        expect(
          body,
          contains(
            [
              l10n.settings_section_data_title,
              l10n.settings_data_dataTools,
              l10n.settings_reparseDives_title,
            ].join(' > '),
          ),
        );
      }
    });
  }
}
