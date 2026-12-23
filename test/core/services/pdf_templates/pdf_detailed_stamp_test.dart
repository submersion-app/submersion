import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/pdf_templates.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/services/pdf_templates/pdf_date_formatter.dart';
import 'package:submersion/core/services/pdf_templates/pdf_template_detailed.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/pdf_text.dart';

/// The detailed logbook prints a dive's center stamp in its Official Stamp
/// box when the diver asks for it (issue #6013).
void main() {
  const stamp =
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 20 20">'
      '<path d="M0 0L20 0L20 20L0 20ZM5 5L5 15L15 15L15 5Z" fill="#2a3f9c" '
      'fill-rule="evenodd"/></svg>';

  final dates = PdfDateFormatter(
    dateFormat: DateFormatPreference.ddmmyyyy,
    timeFormat: TimeFormat.twentyFourHour,
  );
  const units = UnitFormatter(AppSettings());

  DiveCenter center(String id, {String? stampSvg}) => DiveCenter(
    id: id,
    name: 'Blue Reef',
    stampSvg: stampSvg,
    createdAt: DateTime(2020),
    updatedAt: DateTime(2020),
  );

  Dive dive(String id, DiveCenter? c) =>
      Dive(id: id, dateTime: DateTime(2026, 8, 17, 11), diveCenter: c);

  Future<List<int>> render(
    List<Dive> dives, {
    bool verification = true,
    bool stamps = true,
    PdfTemplateDetailed? template,
  }) => (template ?? PdfTemplateDetailed()).buildPdf(
    dives: dives,
    pageSize: PdfPageSize.a4,
    dates: dates,
    units: units,
    includeVerificationAreas: verification,
    printCenterStamps: stamps,
  );

  /// The even-odd fill operator: only a stamp's paths draw with it.
  int evenOddFills(List<int> bytes) => pdfContentStreams(bytes)
      .map((s) => RegExp(r'(^|\s)f\*(\s|$)').allMatches(s).length)
      .fold(0, (a, b) => a + b);

  /// The pages' references to a shared drawing; these dives have no other.
  int stampsShown(List<int> bytes) => pdfContentStreams(bytes)
      .map((s) => RegExp(r'/X\d+ Do(\s|$)').allMatches(s).length)
      .fold(0, (a, b) => a + b);

  test('a dive at a center with a stamp prints it in the box', () async {
    final bytes = await render([dive('d1', center('c1', stampSvg: stamp))]);

    expect(evenOddFills(bytes), greaterThan(0));
    expect(stampsShown(bytes), 1);
    expect(pdfVisibleText(bytes), contains('Official Stamp'));
  });

  test('the box stays empty unless the stamps are asked for', () async {
    final dives = [dive('d1', center('c1', stampSvg: stamp))];
    final off = await render(dives, stamps: false);
    final byDefault = await PdfTemplateDetailed().buildPdf(
      dives: dives,
      pageSize: PdfPageSize.a4,
      dates: dates,
      units: units,
      includeVerificationAreas: true,
    );

    for (final bytes in [off, byDefault]) {
      expect(evenOddFills(bytes), 0);
      expect(stampsShown(bytes), 0);
      expect(pdfVisibleText(bytes), contains('Official Stamp'));
    }
  });

  test('each page lists the stamp it draws under a valid PDF name', () async {
    final bytes = await render([
      dive('d1', center('c1', stampSvg: stamp)),
      dive('d2', center('c2', stampSvg: stamp)),
    ]);

    final drawn = {
      for (final content in pdfContentStreams(bytes))
        for (final m in RegExp(r'/(X\d+) Do(\s|$)').allMatches(content)) m[1]!,
    };
    // A name in PDF starts with a slash. Without it the page's dictionary is
    // malformed, and Apple's reader refuses the whole page.
    final listed = {
      for (final dict in RegExp(
        r'/XObject\s*<<(.*?)>>',
      ).allMatches(latin1.decode(bytes)))
        ...dict[1]!.split(RegExp(r'\s*\d+ 0 R\s*')),
    }..remove('');
    expect(drawn, hasLength(2));
    expect(listed, {for (final name in drawn) '/$name'});
  });

  test('the stamp is drawn in its own ink', () async {
    final bytes = await render([dive('d1', center('c1', stampSvg: stamp))]);

    // #2a3f9c as the PDF's 0-1 channels.
    final ink = RegExp(r'0\.16\d* 0\.24\d* 0\.61\d* rg');
    expect(pdfContentStreams(bytes).any(ink.hasMatch), isTrue);
  });

  test('no center, or a center with no stamp, keeps the empty box', () async {
    final none = await render([dive('d1', null)]);
    final unstamped = await render([dive('d2', center('c1'))]);

    expect(evenOddFills(none), 0);
    expect(evenOddFills(unstamped), 0);
    expect(pdfVisibleText(unstamped), contains('Official Stamp'));
  });

  test('a stamp that is not a valid stamp document is not printed', () async {
    const hostile =
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 20 20">'
        '<path d="M0 0L20 0L20 20Z" fill="#2a3f9c" fill-rule="evenodd"/>'
        '<image href="https://example.invalid/x.png"/></svg>';
    final bytes = await render([dive('d1', center('c1', stampSvg: hostile))]);

    expect(evenOddFills(bytes), 0);
  });

  test('without verification areas there is no box and no stamp', () async {
    final bytes = await render([
      dive('d1', center('c1', stampSvg: stamp)),
    ], verification: false);

    expect(evenOddFills(bytes), 0);
    expect(pdfVisibleText(bytes), isNot(contains('Official Stamp')));
  });

  test(
    "each dive's stamp lands in its own spot, the same on every export",
    () async {
      final shared = center('c1', stampSvg: stamp);
      List<String> stampStreams(List<int> bytes) => pdfContentStreams(
        bytes,
      ).where((s) => RegExp(r'/X\d+ Do(\s|$)').hasMatch(s)).toList();

      final first = stampStreams(await render([dive('a1', shared)]));
      final again = stampStreams(await render([dive('a1', shared)]));
      final other = stampStreams(await render([dive('b7', shared)]));

      expect(first, isNotEmpty);
      expect(again, first, reason: 'a re-export must look the same');
      expect(other, isNot(first), reason: 'another dive is stamped elsewhere');
    },
  );

  test('a malformed stamp leaves an empty box, not a failed export', () async {
    for (final d in ['M', 'M1 1L5', 'M0 0Leee 1Z', 'M1e999 0L1 1Z']) {
      final bytes = await render([
        dive('d1', center('c1', stampSvg: stamp.replaceFirst('M0 0', '$d '))),
      ]);

      expect(evenOddFills(bytes), 0, reason: d);
      expect(pdfVisibleText(bytes), contains('Official Stamp'), reason: d);
    }
  });

  test("a center's stamp is in the file once, shown by each dive", () async {
    final shared = center('c1', stampSvg: stamp);
    final bytes = await render([
      for (var i = 0; i < 30; i++) dive('d$i', shared),
      dive('other', center('c2', stampSvg: stamp)),
    ]);

    expect(evenOddFills(bytes), 2, reason: 'one drawing per center');
    expect(stampsShown(bytes), 31, reason: 'one stamp per dive');
  });

  test('two exports from one template each hold the stamp', () async {
    final template = PdfTemplateDetailed();
    final dives = [dive('d1', center('c1', stampSvg: stamp))];

    for (var i = 0; i < 2; i++) {
      final bytes = await render(dives, template: template);
      expect(evenOddFills(bytes), 1);
      expect(stampsShown(bytes), 1);
    }
  });
}
