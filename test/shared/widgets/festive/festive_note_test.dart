import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/festive/festive_motif.dart';
import 'package:submersion/core/presentation/widgets/festive/festive_effect_painter.dart';
import 'package:submersion/core/presentation/widgets/ocean_background.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/festive/festive_note.dart';

Widget _app(Widget child, {Locale locale = const Locale('en')}) => MaterialApp(
  locale: locale,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: child),
);

void main() {
  testWidgets('the note names the festival and explains it on a tap', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(const FestiveNote(motif: FestiveMotif.diwali)),
    );
    await tester.tap(find.text('Today: Diwali'));
    await tester.pumpAndSettle();
    expect(find.textContaining('festival of lights'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('a moon-sighted festival does not claim the exact day', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(const FestiveNote(motif: FestiveMotif.eidAlFitr)),
    );
    expect(find.text('These days: Eid al-Fitr'), findsOneWidget);
  });

  testWidgets('every mark opens its explanation on a small phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final locale in AppLocalizations.supportedLocales) {
      for (final motif in FestiveMotif.values) {
        await tester.pumpWidget(
          _app(FestiveAction(motif: motif), locale: locale),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(FestiveAction));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(tester.takeException(), isNull, reason: '$locale $motif');
        await tester.tap(find.byType(TextButton));
        await tester.pumpAndSettle();
      }
    }
  });

  testWidgets('a motif takes the place of the bubbles', (tester) async {
    for (final direction in TextDirection.values) {
      for (final motif in FestiveMotif.values) {
        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: direction,
              child: OceanBackground(
                motif: motif,
                textAtStart: true,
                child: const SizedBox.expand(),
              ),
            ),
          ),
        );
        final paint = tester.widget<CustomPaint>(
          find.byWidgetPredicate(
            (w) => w is CustomPaint && w.painter is OceanEffectPainter,
          ),
        );
        expect((paint.painter! as OceanEffectPainter).showBubbles, isFalse);
        final festive = paint.foregroundPainter! as FestiveEffectPainter;
        expect(festive.motif, motif);
        expect(festive.textSide, direction);
      }
    }
  });
}
