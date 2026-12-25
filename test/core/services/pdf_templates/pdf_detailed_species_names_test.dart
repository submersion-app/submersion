import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/pdf_templates.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/services/pdf_templates/pdf_date_formatter.dart';
import 'package:submersion/core/services/pdf_templates/pdf_localization.dart';
import 'package:submersion/core/services/pdf_templates/pdf_template_detailed.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/pdf_text.dart';
import 'package:submersion/features/marine_life/domain/entities/sighting_abundance.dart';

/// #4339: the Marine Life section of the Detailed report printed each
/// sighting under its stored English name, whatever the report's language.
void main() {
  final dates = PdfDateFormatter(
    dateFormat: DateFormatPreference.ddmmyyyy,
    timeFormat: TimeFormat.twentyFourHour,
  );
  const units = UnitFormatter(AppSettings());

  final dive = Dive(
    id: 'd1',
    diveNumber: 3,
    dateTime: DateTime(2026, 9, 20, 10),
    runtime: const Duration(minutes: 40),
    maxDepth: 12,
    sightings: const [
      MarineSighting(
        id: 's1',
        speciesId: 'sp_european_perch',
        speciesName: 'European Perch',
        abundance: SightingAbundance.exact,
        count: 4,
      ),
      MarineSighting(
        id: 's2',
        speciesId: '3f2b6c1e-0d4a-4b7e-9c1a-2e5f8d9b0a11',
        speciesName: 'Mein Barsch',
      ),
    ],
  );

  Future<String> render(String languageCode) async => pdfVisibleText(
    await PdfTemplateDetailed().buildPdf(
      dives: [dive],
      pageSize: PdfPageSize.a4,
      dates: dates,
      units: units,
      localization: PdfLocalization.forLanguageCode(languageCode),
    ),
  );

  test('a catalog species prints under its German name', () async {
    final text = await render('de');

    expect(text, contains('Flussbarsch x4'));
    expect(text, isNot(contains('European Perch')));
  });

  test('a custom species prints the name the diver gave it', () async {
    final text = await render('de');

    expect(text, contains('Mein Barsch'));
  });

  test('English still prints the catalog name', () async {
    final text = await render('en');

    expect(text, contains('European Perch x4'));
  });

  // Issue #656: the sightings print by the names printed. A dive's
  // sightings carry no category in the report, so it is one alphabetical
  // run in every language.
  group('order', () {
    final sharks = Dive(
      id: 'd2',
      diveNumber: 4,
      dateTime: DateTime(2026, 9, 21, 10),
      runtime: const Duration(minutes: 40),
      maxDepth: 12,
      sightings: const [
        MarineSighting(
          id: 'a',
          speciesId: 'sp_great_white_shark',
          speciesName: 'Great White Shark',
        ),
        MarineSighting(
          id: 'b',
          speciesId: 'sp_whale_shark',
          speciesName: 'Whale Shark',
        ),
      ],
    );

    Future<String> renderSharks(String languageCode) async => pdfVisibleText(
      await PdfTemplateDetailed().buildPdf(
        dives: [sharks],
        pageSize: PdfPageSize.a4,
        dates: dates,
        units: units,
        localization: PdfLocalization.forLanguageCode(languageCode),
      ),
    );

    test('German prints by the German names', () async {
      final text = await renderSharks('de');

      expect(text.indexOf('Walhai'), lessThan(text.indexOf('Weißer Hai')));
    });

    test('groups print after the species (issue #5692)', () async {
      final text = pdfVisibleText(
        await PdfTemplateDetailed().buildPdf(
          dives: [
            sharks.copyWith(
              sightings: [
                const MarineSighting(
                  id: 'g',
                  speciesId: 'butterflyfish',
                  speciesName: 'Butterflyfish',
                  isGroup: true,
                ),
                ...sharks.sightings,
              ],
            ),
          ],
          pageSize: PdfPageSize.a4,
          dates: dates,
          units: units,
          localization: PdfLocalization.forLanguageCode('en'),
        ),
      );
      expect(
        text.indexOf('Whale Shark'),
        lessThan(text.indexOf('Butterflyfish')),
      );
    });

    test('English prints by the English names', () async {
      final text = await renderSharks('en');

      expect(
        text.indexOf('Great White Shark'),
        lessThan(text.indexOf('Whale Shark')),
      );
    });
  });
}
