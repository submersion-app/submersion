import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_centers/data/repositories/dive_center_repository.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_affiliations_editor.dart';
import 'package:submersion/features/dive_centers/presentation/pages/dive_center_detail_page.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// The detail page shows the number each agency gives a center (issue #5661).
void main() {
  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  Future<void> pumpDetail(
    WidgetTester tester, {
    required List<String> affiliations,
    required Map<String, String> numbers,
    double textScale = 1,
    double width = 360,
  }) async {
    tester.view.physicalSize = Size(width, 1600);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.reset);
    final now = DateTime(2026);
    final center = await DiveCenterRepository().createDiveCenter(
      DiveCenter(
        id: '',
        name: 'Toucan Diving',
        affiliations: affiliations,
        affiliationNumbers: numbers,
        createdAt: now,
        updatedAt: now,
      ),
    );
    final overrides = await getBaseOverrides();
    final router = GoRouter(
      initialLocation: '/dive-centers/${center.id}',
      routes: [
        GoRoute(
          path: '/dive-centers/:id',
          builder: (_, s) =>
              DiveCenterDetailPage(centerId: s.pathParameters['id']!),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: MaterialApp.router(
          locale: const Locale('en'),
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Checks that the whole of [text] is drawn, inside its chip.
  void expectNotCut(WidgetTester tester, String text) {
    final label = find.text(text);
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: label, matching: find.byType(RichText)),
    );
    expect(paragraph.didExceedMaxLines, isFalse, reason: text);
    if (!paragraph.softWrap) {
      expect(
        paragraph.getMaxIntrinsicWidth(double.infinity),
        lessThanOrEqualTo(paragraph.size.width + 0.5),
        reason: text,
      );
    }
    // A chip can wrap its label yet give it the height of fewer lines.
    expect(
      paragraph.getMaxIntrinsicHeight(paragraph.size.width),
      lessThanOrEqualTo(paragraph.size.height + 0.5),
      reason: text,
    );
    final chip = tester.getRect(
      find.ancestor(of: label, matching: find.byType(Chip)),
    );
    final drawn = tester.getRect(label);
    expect(chip.expandToInclude(drawn), chip, reason: text);
  }

  testWidgets('a chip carries its number, and one without is a name alone', (
    tester,
  ) async {
    await pumpDetail(
      tester,
      affiliations: ['SSI', 'PADI'],
      numbers: {'SSI': '810100'},
    );
    expect(find.text('SSI #810100'), findsOneWidget);
    expect(find.text('PADI'), findsOneWidget);
  });

  testWidgets('many long numbers fit a phone', (tester) async {
    final all = [...diveCenterAffiliationChoices, 'A Long Custom Agency Name'];
    await pumpDetail(
      tester,
      affiliations: all,
      numbers: {for (final a in all) a: 'W' * 40},
    );
    expect(tester.takeException(), isNull);
    for (final a in all) {
      expectNotCut(tester, '$a #${'W' * 40}');
    }
  });

  // At some widths a label only just fits one line fewer than it gets.
  testWidgets('a long agency name leaves its number readable', (tester) async {
    const agency = 'Florida Keys Dive Training Alliance';
    for (final textScale in [1.0, 2.0]) {
      for (var width = 320.0; width <= 640; width += 10) {
        await pumpDetail(
          tester,
          affiliations: [agency],
          numbers: {agency: '2024-FL-000123'},
          textScale: textScale,
          width: width,
        );
        expect(tester.takeException(), isNull);
        expectNotCut(tester, '$agency #2024-FL-000123');
      }
    }
  });
}
