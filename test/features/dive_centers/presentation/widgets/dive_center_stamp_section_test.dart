import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/theme/app_colors.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_stamp_section.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/stamp_view.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/test_app.dart';

const stamp =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10">'
    '<path d="M0 0L10 0L10 10Z" fill="#2a3f9c" fill-rule="evenodd"/></svg>';

DiveCenter center({String? stampSvg}) => DiveCenter(
  id: 'dc1',
  name: 'Reef Divers',
  stampSvg: stampSvg,
  createdAt: DateTime(2020),
  updatedAt: DateTime(2020),
);

void main() {
  Future<void> pump(WidgetTester tester, DiveCenter c, {Widget? pencil}) =>
      tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          child: SingleChildScrollView(
            child: DiveCenterStampSection(center: c, pencil: pencil),
          ),
        ),
      );

  testWidgets('draws the stored stamp under its title, with the pencil', (
    tester,
  ) async {
    await pump(tester, center(stampSvg: stamp), pencil: const Icon(Icons.edit));

    expect(find.text('Stamp'), findsOneWidget);
    expect(find.byType(StampView), findsOneWidget);
    expect(find.byIcon(Icons.edit), findsOneWidget);
    expect(find.bySemanticsLabel('Stamp'), findsWidgets);
  });

  testWidgets('a stamp that is not a valid stamp document is not drawn', (
    tester,
  ) async {
    const hostile =
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10">'
        '<script>alert(1)</script></svg>';
    await pump(tester, center(stampSvg: hostile));

    expect(find.byType(StampView), findsNothing);
  });

  testWidgets('with no stamp it explains what the card is for', (tester) async {
    await pump(tester, center());

    expect(find.byType(StampView), findsNothing);
    expect(find.textContaining('Photograph the stamp'), findsOneWidget);
  });

  testWidgets('the stamp sits on light paper in dark mode too', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: StampView(stamp: drawableStamp(stamp)!)),
      ),
    );

    final paper = tester.widget<DecoratedBox>(
      find
          .descendant(
            of: find.byType(StampPaper),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    expect((paper.decoration as BoxDecoration).color, AppColors.stampPaper);
  });

  test('drawableStamp parses once per document', () {
    final a = drawableStamp(stamp);
    expect(a, isNotNull);
    expect(identical(drawableStamp(stamp), a), isTrue);
    expect(drawableStamp(null), isNull);
    expect(drawableStamp('<svg/>'), isNull);
  });
}
