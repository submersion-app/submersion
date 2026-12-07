import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_computer/presentation/editing/dive_computer_stand_in_sitting.dart';
import 'package:submersion/features/dive_computer/presentation/widgets/dive_computer_stand_in_card.dart';
import 'package:submersion/features/dive_computer/presentation/widgets/stand_in_sweep_offer.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The sidemount stand-in card on a dive computer's page (issue #5484).
void main() {
  Widget host(Widget child) => MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );

  const off = (on: false, realSlot: 0, leftSlot: 0);
  const on = (on: true, realSlot: 0, leftSlot: 0);

  testWidgets('off: the switch and no picks', (tester) async {
    await tester.pumpWidget(
      host(const DiveComputerStandInCard(shown: off, stored: off)),
    );

    expect(find.text('Sidemount with a stand-in gas'), findsOneWidget);
    expect(
      tester
          .widget<SwitchListTile>(
            find.byKey(const ValueKey('dive_computer_stand_in')),
          )
          .value,
      isFalse,
    );
    expect(find.byKey(const ValueKey('stand_in_real_slot')), findsNothing);
    expect(find.byKey(const ValueKey('stand_in_apply_past')), findsNothing);
  });

  testWidgets('turning it on hands back the choice with the default picks', (
    tester,
  ) async {
    StandInChoice? held;
    await tester.pumpWidget(
      host(
        DiveComputerStandInCard(
          shown: off,
          stored: off,
          onChanged: (next) => held = next,
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('dive_computer_stand_in')));
    expect(held, on);
  });

  testWidgets('on: both picks, and choosing Transmitter 2 hands it back', (
    tester,
  ) async {
    StandInChoice? held;
    await tester.pumpWidget(
      host(
        DiveComputerStandInCard(
          shown: on,
          stored: off,
          onChanged: (next) => held = next,
        ),
      ),
    );

    expect(find.byKey(const ValueKey('stand_in_real_slot')), findsOneWidget);
    expect(find.byKey(const ValueKey('stand_in_left_slot')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('stand_in_real_slot')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Transmitter 2').last);
    await tester.pumpAndSettle();
    expect(held, (on: true, realSlot: 1, leftSlot: 0));
  });

  testWidgets('a locked page shows the choice but takes no change', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(const DiveComputerStandInCard(shown: on, stored: on)),
    );

    expect(
      tester
          .widget<SwitchListTile>(
            find.byKey(const ValueKey('dive_computer_stand_in')),
          )
          .onChanged,
      isNull,
    );
  });

  testWidgets('Apply to past dives shows only while the stored setting is '
      'on', (tester) async {
    var asked = 0;
    await tester.pumpWidget(
      host(
        DiveComputerStandInCard(
          shown: on,
          stored: on,
          onApplyPast: () => asked++,
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('stand_in_apply_past')));
    expect(asked, 1);
  });

  // Review M4: the button runs the saved setting, so it hides while the card
  // holds a different one.
  testWidgets('Apply to past dives hides while a different choice is held', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        DiveComputerStandInCard(
          shown: const (on: true, realSlot: 1, leftSlot: 0),
          stored: on,
          onApplyPast: () {},
        ),
      ),
    );

    expect(find.byKey(const ValueKey('stand_in_apply_past')), findsNothing);
  });

  group('offerStandInSweep', () {
    Future<void> pumpOffer(
      WidgetTester tester, {
      required int count,
      required Future<int> Function() apply,
    }) async {
      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => offerStandInSweep(
                context,
                count: () async => count,
                apply: apply,
              ),
              child: const Text('go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
    }

    testWidgets('no dives to fix: says so, asks nothing', (tester) async {
      await pumpOffer(tester, count: 0, apply: () async => 0);

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('No past dives to fix'), findsOneWidget);
    });

    testWidgets('three dives: asks, and Fix applies', (tester) async {
      var applied = 0;
      await pumpOffer(
        tester,
        count: 3,
        apply: () async {
          applied++;
          return 3;
        },
      );

      expect(find.text('Fix 3 past dives from this computer?'), findsOneWidget);
      await tester.tap(find.text('Fix'));
      await tester.pumpAndSettle();
      expect(applied, 1);
      expect(find.text('3 dives fixed'), findsOneWidget);
    });

    testWidgets('Not now applies nothing', (tester) async {
      var applied = 0;
      await pumpOffer(
        tester,
        count: 3,
        apply: () async {
          applied++;
          return 3;
        },
      );

      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(applied, 0);
    });
  });
}
