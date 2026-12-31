import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/screen_awake.dart';
import 'package:submersion/features/pre_dive/domain/checklist_recheck_pause.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_session.dart';

import 'pre_dive_runner_harness.dart';

void main() {
  setUp(() {
    ScreenAwake.debugReset();
    ScreenAwake.debugToggle = ({required bool enable}) async {};
    addTearDown(() {
      ScreenAwake.debugToggle = null;
      ScreenAwake.debugReset();
    });
  });

  testWidgets('a strict run in progress holds the screen', (tester) async {
    await pumpRun(tester, items: [step(0), step(1)]);
    expect(ScreenAwake.debugHolders, 1);
  });

  testWidgets('a free-order run does not', (tester) async {
    await pumpRun(tester, session: run(strict: false), items: [step(0)]);
    expect(ScreenAwake.debugHolders, 0);
    await tester.tap(find.text('Step 0'));
    await tester.pumpAndSettle();
    expect(ScreenAwake.debugHolders, 0);
  });

  testWidgets('a locked run does not', (tester) async {
    await pumpRun(
      tester,
      session: run(status: PreDiveSessionStatus.completed),
      items: [step(0, minutesAgo: 1)],
    );
    expect(ScreenAwake.debugHolders, 0);
  });

  testWidgets('the hold lapses after the pause and returns on an action', (
    tester,
  ) async {
    await pumpRun(tester, items: [step(0), step(1)]);
    await tester.pump(const Duration(minutes: 9));
    expect(ScreenAwake.debugHolders, 1);
    await tester.pump(const Duration(minutes: 2));
    expect(ScreenAwake.debugHolders, 0);

    await tester.tap(find.text('Step 0'));
    await tester.pumpAndSettle();
    expect(ScreenAwake.debugHolders, 1);
  });

  testWidgets('each action restarts the bound', (tester) async {
    await pumpRun(tester, items: [step(0), step(1), step(2)]);
    await tester.pump(const Duration(minutes: 8));
    await tester.tap(find.text('Step 0'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(minutes: 8));
    expect(ScreenAwake.debugHolders, 1);
    await tester.pump(const Duration(minutes: 3));
    expect(ScreenAwake.debugHolders, 0);
  });

  testWidgets('the diver\'s own pause is the bound', (tester) async {
    await pumpRun(tester, pause: ChecklistRecheckPause.min30, items: [step(0)]);
    await tester.pump(const Duration(minutes: 29));
    expect(ScreenAwake.debugHolders, 1);
    await tester.pump(const Duration(minutes: 2));
    expect(ScreenAwake.debugHolders, 0);
  });

  testWidgets('with the pause off it still lapses after 10 minutes', (
    tester,
  ) async {
    await pumpRun(tester, pause: ChecklistRecheckPause.off, items: [step(0)]);
    await tester.pump(const Duration(minutes: 9));
    expect(ScreenAwake.debugHolders, 1);
    await tester.pump(const Duration(minutes: 2));
    expect(ScreenAwake.debugHolders, 0);
  });

  testWidgets('answering a re-check takes the hold back', (tester) async {
    await pumpRun(tester, items: [step(0, minutesAgo: 1), step(1)]);
    await tester.pump(const Duration(minutes: 20));
    expect(ScreenAwake.debugHolders, 0);
    await tester.tap(find.text('Step 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Yes, it's done"));
    await tester.pumpAndSettle();
    expect(ScreenAwake.debugHolders, 1);
  });

  testWidgets('completing the run releases it', (tester) async {
    await pumpRun(tester, items: [step(0, minutesAgo: 1)]);
    expect(ScreenAwake.debugHolders, 1);
    await tester.tap(find.text('Complete'));
    await tester.pumpAndSettle();
    expect(ScreenAwake.debugHolders, 0);
  });

  testWidgets('closing the page releases it and leaves no timer', (
    tester,
  ) async {
    await pumpRun(tester, items: [step(0)]);
    expect(ScreenAwake.debugHolders, 1);
    await tester.pumpWidget(const SizedBox());
    expect(ScreenAwake.debugHolders, 0);
    await tester.pump(const Duration(minutes: 30));
    expect(tester.takeException(), isNull);
    expect(ScreenAwake.debugHolders, 0);
  });
}
