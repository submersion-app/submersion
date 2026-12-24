import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_checklist_template.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_session.dart';
import 'package:submersion/features/pre_dive/presentation/pages/pre_dive_session_runner_page.dart';

import 'pre_dive_runner_harness.dart';

/// What the diver did just before the page closed, or just before it caught
/// up, must land as they meant it.
void main() {
  /// Leaves the run screen for another page of the same app.
  Future<void> leave(WidgetTester tester) async {
    tester
        .state<NavigatorState>(find.byType(Navigator).first)
        .pushReplacement(
          MaterialPageRoute<void>(builder: (_) => const Text('elsewhere')),
        );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(PreDiveSessionRunnerPage), findsNothing);
  }

  for (final strict in [true, false]) {
    testWidgets('a tick made just before leaving is kept, strict: $strict', (
      tester,
    ) async {
      final store = await pumpRun(
        tester,
        session: run(strict: strict),
        items: [step(0, minutesAgo: 1), step(1)],
      );
      store.readDelay = const Duration(seconds: 5);
      await tester.tap(find.text('Step 1'));
      await leave(tester);
      await tester.pump(const Duration(seconds: 10));
      expect(store.writes.single.itemId, 'i1');
      expect(store.writes.single.state, PreDiveItemState.done);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a reading saved just before leaving is kept', (tester) async {
    final store = await pumpRun(
      tester,
      items: [
        step(0, type: PreDiveItemType.value),
        step(1),
      ],
    );
    await tester.tap(find.text('Step 0'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '11');
    store.readDelay = const Duration(seconds: 5);
    await tester.tap(find.text('OK'));
    await leave(tester);
    await tester.pump(const Duration(seconds: 10));
    expect(store.writes.single.valueNumber, 11);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a step that must be asked about is not ticked unasked', (
    tester,
  ) async {
    final store = await pumpRun(
      tester,
      items: [step(0, minutesAgo: 2), step(1)],
    );
    await tester.pump(const Duration(minutes: 20));
    store.readDelay = const Duration(seconds: 5);
    await tester.tap(find.text('Step 1'));
    await leave(tester);
    await tester.pump(const Duration(seconds: 10));
    expect(store.writes, isEmpty);
    expect(find.text('You were gone for a while'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Complete just after a No does not finish the run', (
    tester,
  ) async {
    final store = await pumpRun(tester, items: [step(0, minutesAgo: 14)]);
    store.announceChanges = false;
    await tester.tap(find.text('No, take me back'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Complete'));
    await tester.pumpAndSettle();
    expect(store.failed, ['i0']);
    expect(store.completed, isEmpty);
  });

  for (final strict in [true, false]) {
    testWidgets('Complete sees a required step reset elsewhere, '
        'strict: $strict', (tester) async {
      final store = await pumpRun(
        tester,
        session: run(strict: strict),
        items: [step(0, minutesAgo: 1), step(1, minutesAgo: 1)],
      );
      store.announceChanges = false;
      store.items = [store.items.first, step(1)];
      await tester.tap(find.text('Complete'));
      await tester.pumpAndSettle();
      expect(store.completed, isEmpty);
    });
  }

  testWidgets('Complete sees it when it happens during the confirmation', (
    tester,
  ) async {
    final store = await pumpRun(
      tester,
      items: [
        step(0, minutesAgo: 2),
        step(1, minutesAgo: 1, state: PreDiveItemState.flagged),
      ],
    );
    await tester.tap(find.text('Complete'));
    await tester.pumpAndSettle();
    expect(find.text('Complete with 1 flagged items?'), findsOneWidget);
    store.announceChanges = false;
    store.items = [step(0), store.items.last];
    await tester.tap(find.text('Complete').last);
    await tester.pumpAndSettle();
    expect(store.completed, isEmpty);
  });

  testWidgets('Complete counts a flag the page has not drawn yet', (
    tester,
  ) async {
    final store = await pumpRun(tester, items: [step(0, minutesAgo: 1)]);
    store.announceChanges = false;
    store.items = [step(0, minutesAgo: 1, state: PreDiveItemState.flagged)];
    await tester.tap(find.text('Complete'));
    await tester.pumpAndSettle();
    expect(find.text('Complete with 1 flagged items?'), findsOneWidget);
    expect(store.completed, isEmpty);
  });

  testWidgets('Complete still finishes a run that is ready', (tester) async {
    final store = await pumpRun(tester, items: [step(0, minutesAgo: 1)]);
    await tester.tap(find.text('Complete'));
    await tester.pumpAndSettle();
    expect(store.completed, ['s1']);
  });
}
