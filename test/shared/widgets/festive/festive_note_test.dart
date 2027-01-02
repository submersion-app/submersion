import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/festive/festive_calendar.dart';
import 'package:submersion/core/festive/festive_motif.dart';
import 'package:submersion/core/presentation/widgets/festive/festive_effect_painter.dart';
import 'package:submersion/core/presentation/widgets/ocean_background.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/festive/festive_day.dart';
import 'package:submersion/shared/widgets/festive/festive_note.dart';

import '../../../helpers/global_test_defaults.dart';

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
      _app(const FestiveNote(motif: FestiveMotif.hanukkah)),
    );
    await tester.tap(find.text('Today: Hanukkah'));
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

  testWidgets('the day changes at midnight and on resume', (tester) async {
    addTearDown(applyGlobalTestDefaults);
    FestiveCalendar.enabled = true;
    var now = DateTime(2027, 12, 26, 23, 59, 50);
    await withClock(Clock(() => now), () async {
      await tester.pumpWidget(
        _app(
          FestiveDay(builder: (_, motif) => Text(motif?.name ?? 'ordinary')),
        ),
      );
      expect(find.text('christmas'), findsOneWidget);

      now = DateTime(2027, 12, 27, 0, 0, 1);
      await tester.pump(const Duration(seconds: 11));
      expect(find.text('hanukkah'), findsOneWidget);

      now = DateTime(2028, 1, 3, 9);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      expect(find.text('ordinary'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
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
