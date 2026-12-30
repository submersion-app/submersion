import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/pdf_templates.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/services/pdf_templates/pdf_date_formatter.dart';
import 'package:submersion/core/services/pdf_templates/pdf_template_builder.dart';
import 'package:submersion/core/services/pdf_templates/pdf_template_detailed.dart';
import 'package:submersion/core/services/pdf_templates/pdf_template_naui.dart';
import 'package:submersion/core/services/pdf_templates/pdf_template_padi.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/signatures/domain/entities/signature.dart';

import '../../../helpers/pdf_text.dart';

/// Issue #6303: a diver's signature on their own dive prints as the diver's,
/// never in the instructor's place, and does not head a section "Verified By".
void main() {
  // A valid 1x1 transparent PNG, so the PDF image decoder has real bytes.
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGA'
    'hKmMIQAAAABJRU5ErkJggg==',
  );

  Signature by(String name, SignatureType type) => Signature(
    id: name,
    diveId: 'd1',
    imageData: png,
    signerName: name,
    signedAt: DateTime(2026),
    type: type,
  );
  final self = by('Marco', SignatureType.self);
  final instructor = by('Ines', SignatureType.instructor);

  Future<List<int>> render(
    PdfTemplateBuilder template,
    List<Signature> signatures,
  ) => template.buildPdf(
    dives: [Dive(id: 'd1', diveNumber: 1, dateTime: DateTime(2026))],
    pageSize: PdfPageSize.a4,
    dates: PdfDateFormatter(
      dateFormat: DateFormatPreference.yyyymmdd,
      timeFormat: TimeFormat.twentyFourHour,
    ),
    units: const UnitFormatter(AppSettings()),
    diveSignatures: {'d1': signatures},
  );

  group('Detailed', () {
    test('a self-signature is labelled Diver, under Signatures', () async {
      final text = pdfVisibleText(
        await render(PdfTemplateDetailed(), [self, instructor]),
      );
      expect(text, contains('Marco Diver'));
      expect(text, contains('Ines Instructor'));
      expect(text, contains('SIGNATURES'));
      expect(text, isNot(contains('VERIFIED BY')));
    });

    test('without one the section is still Verified By', () async {
      final text = pdfVisibleText(
        await render(PdfTemplateDetailed(), [instructor]),
      );
      expect(text, contains('VERIFIED BY'));
      expect(text, isNot(contains('SIGNATURES')));
    });
  });

  for (final (name, template) in [
    ('PADI', PdfTemplatePadi()),
    ('NAUI', PdfTemplateNaui()),
  ]) {
    group(name, () {
      test('a self-signature has a line of its own, and leaves the '
          'instructor\'s blank', () async {
        final one = pdfImageCount(await render(template, [instructor]));
        expect(one, greaterThan(0));

        final signed = await render(template, [self]);
        expect(pdfTextTokens(signed), contains(startsWith('Diver')));
        expect(pdfImageCount(signed), one);

        expect(
          pdfImageCount(await render(template, [self, instructor])),
          2 * one,
        );
      });

      test('a dive the diver did not sign has no Diver line', () async {
        final tokens = pdfTextTokens(await render(template, [instructor]));
        expect(tokens, isNot(contains(startsWith('Diver'))));
      });
    });
  }
}
