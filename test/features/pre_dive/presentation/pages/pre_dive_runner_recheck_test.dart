import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/pre_dive/domain/checklist_recheck_pause.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_checklist_template.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_session.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import 'pre_dive_runner_harness.dart';

const _title = 'You were gone for a while';
const _yes = "Yes, it's done";
const _no = 'No, take me back';

/// Settings still loading: the default pause is in [state] until [gate]
/// completes, then the diver's own choice replaces it.
class _LoadingSettings extends MockSettingsNotifier {
  _LoadingSettings(this.gate, AppSettings stored) {
    gate.future.then((_) => state = stored);
  }

  final Completer<void> gate;

  @override
  Future<void> get settingsLoaded => gate.future;
}

void main() {
  void resume(WidgetTester tester) {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

  testWidgets('opening a strict run after the pause asks about the last tick', (
    tester,
  ) async {
    await pumpRun(
      tester,
      items: [
        step(0, minutesAgo: 14, title: 'Loop assembled', notes: 'Both sides'),
        step(1),
      ],
    );
    final dialog = find.byType(AlertDialog);
    expect(find.text(_title), findsOneWidget);
    expect(find.text('Your last tick was 14 min ago, on:'), findsOneWidget);
    expect(
      find.descendant(of: dialog, matching: find.text('Loop assembled')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.text('Both sides')),
      findsOneWidget,
    );
    expect(find.text('Did you complete this step?'), findsOneWidget);
  });

  testWidgets('Yes records the answer and the next tap goes through', (
    tester,
  ) async {
    final store = await pumpRun(
      tester,
      items: [step(0, minutesAgo: 14), step(1)],
    );
    await tester.tap(find.text(_yes));
    await tester.pumpAndSettle();
    expect(store.reconfirmed, ['i0']);
    expect(store.failed, isEmpty);
    expect(find.text(_title), findsNothing);

    await tester.tap(find.text('Step 1'));
    await tester.pumpAndSettle();
    expect(store.writes.single.itemId, 'i1');
  });

  testWidgets('No resets that step, and the next tap is not asked again', (
    tester,
  ) async {
    final store = await pumpRun(
      tester,
      items: [step(0, minutesAgo: 60), step(1, minutesAgo: 30), step(2)],
    );
    await tester.tap(find.text(_no));
    await tester.pumpAndSettle();
    expect(store.failed, ['i1']);
    expect(store.reconfirmed, isEmpty);
    expect(store.writes, isEmpty);

    // Step 1 is next again. Step 0 is older still, but one answer settles it.
    await tester.tap(find.text('Step 1'));
    await tester.pumpAndSettle();
    expect(find.text(_title), findsNothing);
    expect(store.writes.single.itemId, 'i1');
    expect(store.writes.single.state, PreDiveItemState.done);
  });

  testWidgets('No scrolls back to a step far off screen', (tester) async {
    await pumpRun(
      tester,
      items: [step(0, minutesAgo: 2), for (var i = 1; i < 41; i++) step(i)],
    );
    await tester.scrollUntilVisible(
      find.text('Step 40'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Step 0').hitTestable(), findsNothing);

    await tester.pump(const Duration(minutes: 20));
    resume(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text(_no));
    await tester.pumpAndSettle();
    expect(find.text('Step 0').hitTestable(), findsOneWidget);
  });

  testWidgets('a tap after the pause is held back by the dialog', (
    tester,
  ) async {
    final store = await pumpRun(
      tester,
      items: [step(0, minutesAgo: 2), step(1)],
    );
    expect(find.text(_title), findsNothing);
    await tester.pump(const Duration(minutes: 20));
    await tester.tap(find.text('Step 1'));
    await tester.pumpAndSettle();
    expect(find.text(_title), findsOneWidget);
    expect(store.writes, isEmpty);
  });

  testWidgets('skip, flag and Complete are held back too', (tester) async {
    final store = await pumpRun(
      tester,
      items: [step(0, minutesAgo: 2), step(1, required: false)],
    );
    for (final menuItem in ['Skip', 'Flag']) {
      await tester.pump(const Duration(minutes: 20));
      await tester.tap(find.byType(PopupMenuButton<String>).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(menuItem).last);
      await tester.pumpAndSettle();
      expect(find.text(_title), findsOneWidget, reason: menuItem);
      await tester.tap(find.text(_yes));
      await tester.pumpAndSettle();
    }
    await tester.pump(const Duration(minutes: 20));
    await tester.tap(find.text('Complete'));
    await tester.pumpAndSettle();
    expect(find.text(_title), findsOneWidget);
    expect(store.writes, isEmpty);
    expect(store.completed, isEmpty);
  });

  testWidgets('resuming the app after the pause asks', (tester) async {
    await pumpRun(tester, items: [step(0, minutesAgo: 2), step(1)]);
    await tester.pump(const Duration(minutes: 20));
    resume(tester);
    await tester.pumpAndSettle();
    expect(find.text(_title), findsOneWidget);
  });

  testWidgets('a second trigger while the dialog is open shows nothing new', (
    tester,
  ) async {
    await pumpRun(tester, items: [step(0, minutesAgo: 14), step(1)]);
    resume(tester);
    resume(tester);
    await tester.pumpAndSettle();
    expect(find.text(_title), findsOneWidget);
    await tester.tap(find.text(_yes));
    await tester.pumpAndSettle();
    expect(find.text(_title), findsNothing);
  });

  testWidgets('a reading typed before the pause is kept on Yes', (
    tester,
  ) async {
    final store = await pumpRun(
      tester,
      items: [
        step(0, minutesAgo: 2),
        step(1, type: PreDiveItemType.value, unit: 'mV'),
      ],
    );
    await tester.tap(find.text('Step 1'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '11');
    await tester.pump(const Duration(minutes: 20));
    resume(tester);
    await tester.pumpAndSettle();
    expect(find.text(_title), findsNothing, reason: 'not over another dialog');

    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text(_title), findsOneWidget);
    expect(store.writes, isEmpty);
    await tester.tap(find.text(_yes));
    await tester.pumpAndSettle();
    expect(store.writes.single.valueNumber, 11);
  });

  testWidgets('a reading typed before the pause is dropped on No', (
    tester,
  ) async {
    final store = await pumpRun(
      tester,
      items: [
        step(0, minutesAgo: 2),
        step(1, type: PreDiveItemType.value),
      ],
    );
    await tester.tap(find.text('Step 1'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '11');
    await tester.pump(const Duration(minutes: 20));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_no));
    await tester.pumpAndSettle();
    expect(store.failed, ['i0']);
    expect(store.writes, isEmpty);
  });

  for (final answer in [_yes, _no]) {
    testWidgets('"$answer" on a run locked elsewhere is dropped quietly', (
      tester,
    ) async {
      final store = await pumpRun(
        tester,
        items: [step(0, minutesAgo: 14), step(1)],
      );
      store.lockedElsewhere = true;
      await tester.tap(find.text(answer));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(_title), findsNothing);
      expect(store.reconfirmed, isEmpty);
      expect(store.failed, isEmpty);
    });
  }

  testWidgets('no dialog on a free-order run', (tester) async {
    await pumpRun(
      tester,
      session: run(strict: false),
      items: [step(0, minutesAgo: 600), step(1)],
    );
    expect(find.text(_title), findsNothing);
  });

  testWidgets('no dialog with the pause off', (tester) async {
    await pumpRun(
      tester,
      pause: ChecklistRecheckPause.off,
      items: [step(0, minutesAgo: 600), step(1)],
    );
    expect(find.text(_title), findsNothing);
  });

  testWidgets('no dialog within the pause', (tester) async {
    await pumpRun(
      tester,
      pause: ChecklistRecheckPause.min30,
      items: [step(0, minutesAgo: 14), step(1)],
    );
    expect(find.text(_title), findsNothing);
  });

  testWidgets('a diver who chose Off is not asked while settings load', (
    tester,
  ) async {
    final gate = Completer<void>();
    await pumpRun(
      tester,
      settings: _LoadingSettings(
        gate,
        const AppSettings(checklistRecheckPause: ChecklistRecheckPause.off),
      ),
      items: [step(0, minutesAgo: 600), step(1)],
    );
    expect(find.text(_title), findsNothing);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text(_title), findsNothing);
  });

  testWidgets('the dialog cannot be dismissed without an answer', (
    tester,
  ) async {
    await pumpRun(tester, items: [step(0, minutesAgo: 14), step(1)]);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text(_title), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(_title), findsOneWidget);
  });

  testWidgets('a pause of 26 hours is worded in days and hours', (
    tester,
  ) async {
    await pumpRun(
      tester,
      items: [
        step(0, minutesAgo: 26 * 60),
        step(1),
      ],
    );
    expect(find.text('Your last tick was 1d 2h ago, on:'), findsOneWidget);
  });

  testWidgets('a long step fits a narrow phone at twice the text size', (
    tester,
  ) async {
    await pumpRun(
      tester,
      size: const Size(320, 640),
      textScale: 2,
      items: [
        step(0, minutesAgo: 14, title: 'Loop hoses and O-rings ' * 6),
        step(1),
      ],
    );
    expect(tester.takeException(), isNull);
    expect(find.text(_no), findsOneWidget);
  });

  for (final answer in [_yes, _no]) {
    testWidgets('"$answer" about a tick replaced elsewhere is dropped', (
      tester,
    ) async {
      final store = await pumpRun(
        tester,
        items: [
          step(0, minutesAgo: 2),
          step(1, type: PreDiveItemType.value, label: 'Cell 1'),
        ],
      );
      await tester.tap(find.text('Step 1'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '11');
      await tester.pump(const Duration(minutes: 20));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text(_title), findsOneWidget);

      // Another device reset the step and ticked it again meanwhile.
      store.items = [step(0, minutesAgo: 1), store.items.last];
      await tester.tap(find.text(answer));
      await tester.pumpAndSettle();

      expect(store.reconfirmed, isEmpty);
      expect(store.failed, isEmpty);
      expect(store.items.first.state, PreDiveItemState.done);
      expect(store.writes, isEmpty, reason: 'nothing goes on without it');
    });
  }

  group('the page has not caught up with the store', () {
    testWidgets('a step ticked elsewhere since is not asked about', (
      tester,
    ) async {
      final store = await pumpRun(
        tester,
        items: [step(0, minutesAgo: 2), step(1), step(2)],
      );
      await tester.pump(const Duration(minutes: 20));
      store.announceChanges = false;
      store.items = [store.items.first, step(1, minutesAgo: 1), step(2)];
      resume(tester);
      await tester.pumpAndSettle();
      expect(find.text(_title), findsNothing);
      expect(store.failed, isEmpty);
    });

    testWidgets('an answer is not asked for twice', (tester) async {
      final store = await pumpRun(
        tester,
        items: [step(0, minutesAgo: 14), step(1)],
      );
      store.announceChanges = false;
      await tester.tap(find.text(_yes));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Step 1'));
      await tester.pumpAndSettle();
      expect(find.text(_title), findsNothing);
      expect(store.reconfirmed, ['i0']);
      expect(store.writes.single.itemId, 'i1');
    });

    testWidgets('a step is not ticked out of order after a No', (tester) async {
      final store = await pumpRun(
        tester,
        items: [step(0, minutesAgo: 14), step(1)],
      );
      store.announceChanges = false;
      await tester.tap(find.text(_no));
      await tester.pumpAndSettle();
      // Still drawn as the next step, though step 0 is pending again.
      await tester.tap(find.text('Step 1'));
      await tester.pumpAndSettle();
      expect(store.writes, isEmpty);
    });
  });

  testWidgets('the wait grows while the question stands', (tester) async {
    await pumpRun(tester, items: [step(0, minutesAgo: 14), step(1)]);
    expect(find.text('Your last tick was 14 min ago, on:'), findsOneWidget);
    await tester.pump(const Duration(hours: 2));
    await tester.pump();
    expect(find.text('Your last tick was 2h 14m ago, on:'), findsOneWidget);
  });

  testWidgets('a free-order run does not wait for the settings', (
    tester,
  ) async {
    final store = await pumpRun(
      tester,
      session: run(strict: false),
      settings: _LoadingSettings(Completer<void>(), const AppSettings()),
      items: [step(0)],
    );
    await tester.tap(find.text('Step 0'));
    await tester.pumpAndSettle();
    expect(store.writes.single.itemId, 'i0');
  });

  testWidgets('taps queued behind the settings open one dialog', (
    tester,
  ) async {
    final gate = Completer<void>();
    await pumpRun(
      tester,
      settings: _LoadingSettings(gate, const AppSettings()),
      items: [step(0, type: PreDiveItemType.value)],
    );
    await tester.tap(find.text('Step 0'));
    await tester.tap(find.text('Step 0'));
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('resuming under another dialog does not stack the question', (
    tester,
  ) async {
    await pumpRun(
      tester,
      nested: true,
      items: [step(0, minutesAgo: 2), step(1)],
    );
    final context = tester.element(find.text('Step 1'));
    unawaited(
      showDialog<void>(
        context: context,
        builder: (_) => const AlertDialog(content: Text('Sync conflict')),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(minutes: 20));
    resume(tester);
    await tester.pumpAndSettle();
    expect(find.text('Sync conflict'), findsOneWidget);
    expect(find.text(_title), findsNothing);
  });

  Future<void> reset(WidgetTester tester, int row) async {
    await tester.tap(find.byType(PopupMenuButton<String>).at(row));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset to pending'));
    await tester.pumpAndSettle();
  }

  testWidgets('undoing the last tick does not ask about the step before', (
    tester,
  ) async {
    final store = await pumpRun(
      tester,
      items: [step(0, minutesAgo: 12), step(1, minutesAgo: 1), step(2)],
    );
    await reset(tester, 1);
    await tester.tap(find.text('Step 1'));
    await tester.pumpAndSettle();
    expect(find.text(_title), findsNothing);
    expect(store.writes.map((w) => w.state), [
      PreDiveItemState.pending,
      PreDiveItemState.done,
    ]);
  });

  testWidgets('undoing two ticks in a row does not ask either', (tester) async {
    await pumpRun(
      tester,
      items: [
        step(0, minutesAgo: 40),
        step(1, minutesAgo: 25),
        step(2, minutesAgo: 1),
      ],
    );
    await reset(tester, 2);
    await reset(tester, 1);
    await tester.tap(find.text('Step 1'));
    await tester.pumpAndSettle();
    expect(find.text(_title), findsNothing);
  });

  testWidgets('a pause after an undo still asks', (tester) async {
    await pumpRun(
      tester,
      items: [step(0, minutesAgo: 12), step(1, minutesAgo: 1), step(2)],
    );
    await reset(tester, 1);
    await tester.pump(const Duration(minutes: 11));
    await tester.tap(find.text('Step 1'));
    await tester.pumpAndSettle();
    expect(find.text(_title), findsOneWidget);
  });

  testWidgets('resetting an earlier step does not settle a pause', (
    tester,
  ) async {
    await pumpRun(
      tester,
      items: [step(0, minutesAgo: 3), step(1, minutesAgo: 2), step(2)],
    );
    await tester.pump(const Duration(minutes: 20));
    await reset(tester, 0);
    await tester.tap(find.text('Step 0'));
    await tester.pumpAndSettle();
    expect(find.text(_title), findsOneWidget);
  });

  group('a Yes about a step that changed meanwhile', () {
    testWidgets('does not let the waiting reading through', (tester) async {
      final store = await pumpRun(
        tester,
        items: [
          step(0, minutesAgo: 2),
          step(1, type: PreDiveItemType.value),
        ],
      );
      await tester.tap(find.text('Step 1'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '11');
      await tester.pump(const Duration(minutes: 20));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text(_title), findsOneWidget);

      // Reset on another device while the question stands.
      store.announceChanges = false;
      store.items = [step(0), store.items.last];
      await tester.tap(find.text(_yes));
      await tester.pumpAndSettle();
      expect(store.reconfirmed, isEmpty);
      expect(store.writes, isEmpty);
    });
  });
}
