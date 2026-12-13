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
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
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
      tester.renderObject<RenderParagraph>(find.text(text));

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
    expect(paragraph(tester, '· Nov 8, 2026').didExceedMaxLines, isTrue);
  });

  testWidgets('the site can stay out of the semantics tree', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester, site: 'Reef', width: 600, excludeSiteSemantics: true);

    expect(find.bySemanticsLabel('Reef'), findsNothing);
    expect(find.bySemanticsLabel('· Nov 8, 2026'), findsOneWidget);
    handle.dispose();
  });
}
