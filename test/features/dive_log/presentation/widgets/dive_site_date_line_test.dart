import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_site_date_line.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// A named dive's site and date line (issue #5470): the site gives way
/// first, and the date never overflows the line.
void main() {
  Future<void> pump(
    WidgetTester tester, {
    required String? site,
    required double width,
    bool excludeSiteSemantics = false,
    Locale locale = const Locale('en'),
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: DiveSiteDateLine(
                site: site,
                date: 'Nov 8, 2026',
                excludeSiteSemantics: excludeSiteSemantics,
              ),
            ),
          ),
        ),
      ),
    );
  }

  RenderParagraph paragraph(WidgetTester tester, String text) =>
      tester.renderObject<RenderParagraph>(
        find
            .descendant(of: find.text(text), matching: find.byType(RichText))
            .first,
      );

  testWidgets('shows the site, then the date', (tester) async {
    await pump(tester, site: 'Reef', width: 600);

    expect(find.text('Reef'), findsOneWidget);
    expect(find.text('· Nov 8, 2026'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('· Nov 8, 2026')).dx,
      greaterThan(tester.getTopRight(find.text('Reef')).dx),
    );
  });

  testWidgets('without a site it is the date alone', (tester) async {
    await pump(tester, site: null, width: 600);

    expect(find.text('Nov 8, 2026'), findsOneWidget);
    expect(find.textContaining('·'), findsNothing);
  });

  testWidgets('a long site shortens and the date stays whole', (tester) async {
    const longSite = 'San Francisco Wall on the far side of the island';
    await pump(tester, site: longSite, width: 400);

    expect(paragraph(tester, longSite).didExceedMaxLines, isTrue);
    final date = paragraph(tester, '· Nov 8, 2026');
    expect(date.didExceedMaxLines, isFalse);
    expect(date.size.width, date.getMaxIntrinsicWidth(double.infinity));
  });

  testWidgets('a line narrower than the date shortens it, never overflows', (
    tester,
  ) async {
    await pump(tester, site: 'Reef', width: 100);

    expect(tester.takeException(), isNull);
    expect(paragraph(tester, 'Nov 8, 2026').didExceedMaxLines, isTrue);
  });

  // Under the test font each glyph is 14 points: "· Nov 8, 2026" takes 182 of
  // 200, which would leave the site 14 points, not even one letter and an
  // ellipsis. The line drops the site rather than show a stray "·".
  testWidgets('no room for the site leaves the date alone, with no dot', (
    tester,
  ) async {
    await pump(tester, site: 'Reef', width: 200);

    expect(find.text('Reef'), findsNothing);
    expect(find.textContaining('·'), findsNothing);
    expect(paragraph(tester, 'Nov 8, 2026').didExceedMaxLines, isFalse);
  });

  testWidgets('the site can stay out of the semantics tree', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester, site: 'Reef', width: 600, excludeSiteSemantics: true);

    expect(find.bySemanticsLabel(RegExp('Reef')), findsNothing);
    expect(find.bySemanticsLabel('Nov 8, 2026'), findsOneWidget);
    handle.dispose();
  });

  // The separator is for the eye; a screen reader with punctuation turned up
  // would otherwise announce it before the date.
  testWidgets('the date is read without its separator', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester, site: 'Reef', width: 600);

    expect(find.bySemanticsLabel('Nov 8, 2026'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('·')), findsNothing);
    handle.dispose();
  });

  // A site with no room on screen is still a site: a row with no other
  // label naming it keeps it for a screen reader.
  testWidgets('a site with no room is still read', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester, site: 'Reef', width: 200);

    expect(find.text('Reef'), findsNothing);
    expect(find.bySemanticsLabel(RegExp(r'Reef\nNov 8, 2026')), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a site with no room stays unread where the row names it', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pump(tester, site: 'Reef', width: 200, excludeSiteSemantics: true);

    expect(find.bySemanticsLabel(RegExp('Reef')), findsNothing);
    expect(find.bySemanticsLabel('Nov 8, 2026'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('right to left, the site still leads the date', (tester) async {
    await pump(tester, site: 'Reef', width: 600, locale: const Locale('ar'));

    final site = tester.getRect(find.text('Reef'));
    final date = tester.getRect(find.textContaining('·'));
    expect(site.left, greaterThan(date.right));
  });

  // The test font draws every weight at one width, so the Bold Text setting
  // is checked where the line measures the date: with the style Text itself
  // would draw it in.
  testWidgets('the date is measured bold under the Bold Text setting', (
    tester,
  ) async {
    late TextStyle plain;
    late TextStyle bold;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: [
            Builder(
              builder: (context) {
                plain = DiveSiteDateLine.measuredStyle(context, null);
                return const SizedBox.shrink();
              },
            ),
            MediaQuery(
              data: const MediaQueryData(boldText: true),
              child: Builder(
                builder: (context) {
                  bold = DiveSiteDateLine.measuredStyle(
                    context,
                    const TextStyle(fontSize: 12),
                  );
                  return const SizedBox.shrink();
                },
              ),
            ),
          ],
        ),
      ),
    );

    expect(plain.fontWeight, isNot(FontWeight.bold));
    expect(bold.fontWeight, FontWeight.bold);
    expect(bold.fontSize, 12);
  });
}
