import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/screen_awake.dart';
import 'package:submersion/features/dive_day/presentation/pages/dive_day_page.dart';
import 'package:submersion/features/dive_day/presentation/widgets/dive_day_action_button.dart';

import '../../dive_day_test_support.dart';

Finder _button(String label) => find.widgetWithText(DiveDayActionButton, label);

/// When the Dive day page keeps the screen on (#6052): between dives and in
/// the debrief, while it is being used, and never in a dry bag.
void main() {
  final toggles = <bool>[];

  setUp(() {
    toggles.clear();
    ScreenAwake.debugToggle = ({required bool enable}) async =>
        toggles.add(enable);
  });
  tearDown(ScreenAwake.debugReset);

  testWidgets('held between dives', (tester) async {
    await pumpDiveDay(tester, recording: true);

    expect(ScreenAwake.debugHolders, 1);
    expect(toggles, [true]);
  });

  testWidgets('held during the debrief', (tester) async {
    await pumpDiveDay(
      tester,
      recording: true,
      dives: [dayDive('owed', entry: wall(9), exit: wall(10))],
    );

    expect(find.text('How was the visibility?'), findsOneWidget);
    expect(ScreenAwake.debugHolders, 1);
  });

  testWidgets('not held before the day starts', (tester) async {
    await pumpDiveDay(tester);

    expect(ScreenAwake.debugHolders, 0);
    expect(toggles, isEmpty);
  });

  testWidgets('released on going in, and taken again on surfacing', (
    tester,
  ) async {
    await pumpDiveDay(tester, recording: true);
    expect(ScreenAwake.debugHolders, 1);

    await tester.tap(_button('Entered water'));
    await settleStep(tester);
    expect(_button('Surfaced'), findsOneWidget);
    expect(ScreenAwake.debugHolders, 0);

    await tester.tap(_button('Surfaced'));
    await tester.pumpAndSettle();
    expect(ScreenAwake.debugHolders, 1);
  });

  testWidgets('released after five minutes without a touch, and taken '
      'again on a touch', (tester) async {
    await pumpDiveDay(tester, recording: true);
    expect(ScreenAwake.debugHolders, 1);
    // The five minutes run from the last touch: make one now, so the time
    // the page took to settle does not count.
    await tester.tapAt(const Offset(195, 60));
    await tester.pump();

    await tester.pump(kDiveDayScreenHold - const Duration(seconds: 1));
    expect(ScreenAwake.debugHolders, 1);
    await tester.pump(const Duration(seconds: 2));
    expect(ScreenAwake.debugHolders, 0);

    await tester.tapAt(const Offset(195, 60));
    await tester.pump();
    expect(ScreenAwake.debugHolders, 1);
  });

  testWidgets('a touch restarts the five minutes', (tester) async {
    await pumpDiveDay(tester, recording: true);

    await tester.pump(const Duration(minutes: 4));
    await tester.tapAt(const Offset(195, 60));
    await tester.pump(const Duration(minutes: 4));

    expect(ScreenAwake.debugHolders, 1);
  });

  testWidgets('released on leaving the page', (tester) async {
    await pumpDiveDay(tester, recording: true);
    expect(ScreenAwake.debugHolders, 1);

    await tester.pumpWidget(const SizedBox());

    expect(ScreenAwake.debugHolders, 0);
    expect(toggles, [true, false]);
  });

  testWidgets('released while a page it opened covers it, and taken again '
      'on coming back', (tester) async {
    final day = await pumpDiveDay(tester, recording: true);
    expect(ScreenAwake.debugHolders, 1);

    unawaited(day.router.push('/dives/a'));
    await tester.pumpAndSettle();
    expect(find.text('dive page a'), findsOneWidget);
    expect(ScreenAwake.debugHolders, 0);

    day.router.pop();
    await tester.pumpAndSettle();
    expect(_button('Entered water'), findsOneWidget);
    expect(ScreenAwake.debugHolders, 1);
  });

  testWidgets('released when End dive day returns the page to Ready', (
    tester,
  ) async {
    await pumpDiveDay(tester, recording: true);

    await tester.tap(_button('End dive day'));
    await tester.pumpAndSettle();

    expect(_button('Start dive day'), findsOneWidget);
    expect(ScreenAwake.debugHolders, 0);
  });
}
