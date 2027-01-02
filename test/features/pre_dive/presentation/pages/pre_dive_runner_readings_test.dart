import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_checklist_template.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_session.dart';

import 'pre_dive_runner_harness.dart';

const _title = 'Outside the expected range';

void main() {
  PreDiveSessionItem cell({bool required = true, bool valueOptional = false}) =>
      step(
        0,
        type: PreDiveItemType.value,
        unit: 'mV',
        label: 'Cell 3 mV in O2',
        min: 50,
        max: 62,
        required: required,
        valueOptional: valueOptional,
      );

  Future<void> enter(
    WidgetTester tester,
    String reading, {
    String? note,
  }) async {
    await tester.tap(find.text('Step 0'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), reading);
    if (note != null) {
      await tester.enterText(find.widgetWithText(TextField, 'Add note'), note);
    }
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
  }

  testWidgets('an in-range reading saves as done with no second dialog', (
    tester,
  ) async {
    final store = await pumpRun(tester, items: [cell(), step(1)]);
    await enter(tester, '55');
    expect(find.text(_title), findsNothing);
    expect(store.writes.single.state, PreDiveItemState.done);
    expect(store.writes.single.valueNumber, 55);
  });

  testWidgets('an out-of-range reading asks before anything is written', (
    tester,
  ) async {
    final store = await pumpRun(tester, items: [cell(), step(1)]);
    await enter(tester, '38');
    expect(find.text(_title), findsOneWidget);
    expect(
      find.text('Cell 3 mV in O2: you entered 38 mV. Expected 50 mV to 62 mV.'),
      findsOneWidget,
    );
    expect(store.writes, isEmpty);
  });

  testWidgets('it asks on a free-order run too', (tester) async {
    await pumpRun(tester, session: run(strict: false), items: [cell()]);
    await enter(tester, '38');
    expect(find.text(_title), findsOneWidget);
  });

  testWidgets('Keep and flag saves the reading on a flagged step', (
    tester,
  ) async {
    final store = await pumpRun(tester, items: [cell(), step(1)]);
    await enter(tester, '38', note: 'sluggish');
    await tester.tap(find.text('Keep and flag'));
    await tester.pumpAndSettle();
    expect(store.writes.single.state, PreDiveItemState.flagged);
    expect(store.writes.single.valueNumber, 38);
    expect(store.writes.single.note, 'sluggish');
    expect(find.text('1 flagged'), findsOneWidget);
  });

  testWidgets('Keep and flag writes no note of its own', (tester) async {
    final store = await pumpRun(tester, items: [cell(), step(1)]);
    await enter(tester, '38');
    await tester.tap(find.text('Keep and flag'));
    await tester.pumpAndSettle();
    expect(store.items.first.note, isEmpty);
  });

  testWidgets('Fix it returns to the entry with the text and note kept', (
    tester,
  ) async {
    final store = await pumpRun(tester, items: [cell(), step(1)]);
    await enter(tester, '38.0', note: 'sluggish');
    await tester.tap(find.text('Fix it'));
    await tester.pumpAndSettle();
    expect(find.text('38.0'), findsOneWidget);
    expect(find.text('sluggish'), findsOneWidget);
    expect(store.writes, isEmpty);

    await tester.enterText(find.byType(TextFormField), '58');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(store.writes.single.state, PreDiveItemState.done);
    expect(store.writes.single.valueNumber, 58);
    expect(store.writes.single.note, 'sluggish');
  });

  testWidgets('dismissing the question goes back to the entry', (tester) async {
    final store = await pumpRun(tester, items: [cell(), step(1)]);
    await enter(tester, '38');
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsOneWidget);
    expect(store.writes, isEmpty);
  });

  testWidgets('a low linearity result asks too', (tester) async {
    final store = await pumpRun(
      tester,
      session: run(strict: false),
      items: [
        step(
          0,
          type: PreDiveItemType.cellLinearity,
          unit: 'mV',
          min: 95,
          sourceItemId: 'i1',
        ),
        step(1, type: PreDiveItemType.value, minutesAgo: 1, value: 10),
      ],
    );
    await enter(tester, '43.5');
    expect(
      find.text('Linearity: you entered 91%. Expected at least 95%.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Keep and flag'));
    await tester.pumpAndSettle();
    expect(store.items.first.state, PreDiveItemState.flagged);
    expect(store.items.first.sourceValueNumber, 10);
  });

  testWidgets('a step that was reset starts from its last reading', (
    tester,
  ) async {
    final store = await pumpRun(
      tester,
      items: [
        step(0, type: PreDiveItemType.value, unit: 'mV', value: 55.5),
        step(1),
      ],
    );
    await tester.tap(find.text('Step 0'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextFormField, '55.5'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(store.writes.single.valueNumber, 55.5);
  });

  testWidgets('a required reading cannot be saved blank', (tester) async {
    final store = await pumpRun(tester, items: [cell(), step(1)]);
    await enter(tester, '');
    expect(find.text('Enter a reading'), findsOneWidget);
    expect(store.writes, isEmpty);
  });

  group('a required step with an optional value (#6271)', () {
    testWidgets('is done with a blank reading and says so', (tester) async {
      final store = await pumpRun(tester, items: [cell(valueOptional: true)]);
      await tester.tap(find.text('Step 0'));
      await tester.pumpAndSettle();
      expect(find.text('Optional'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(store.writes.single.state, PreDiveItemState.done);
      expect(store.writes.single.valueNumber, isNull);
      expect(find.text('Cell 3 mV in O2: No value recorded'), findsOneWidget);
    });

    testWidgets('still checks a reading against its range', (tester) async {
      final store = await pumpRun(tester, items: [cell(valueOptional: true)]);
      await enter(tester, '38');
      expect(find.text(_title), findsOneWidget);
      expect(store.writes, isEmpty);
    });

    testWidgets('still blocks completing and cannot be skipped', (
      tester,
    ) async {
      final store = await pumpRun(tester, items: [cell(valueOptional: true)]);
      await tester.tap(find.byType(PopupMenuButton<String>).last);
      await tester.pumpAndSettle();
      expect(find.text('Skip'), findsNothing);
      expect(find.text('Flag'), findsOneWidget);
      expect(await store.completeSession('s1'), isFalse);
    });

    testWidgets('a linearity result says when it had no air reading', (
      tester,
    ) async {
      // 38 mV is far under the floor for any healthy air reading, but with
      // none there is no percentage to hold against it.
      final store = await pumpRun(
        tester,
        items: [
          step(0, type: PreDiveItemType.value, unit: 'mV', valueOptional: true),
          step(
            1,
            type: PreDiveItemType.cellLinearity,
            unit: 'mV',
            min: 95,
            sourceItemId: 'i0',
          ),
        ],
      );
      await tester.tap(find.text('Step 0'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('In air: No value recorded'), findsNothing);

      await tester.tap(find.text('Step 1'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '38');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(store.writes.last.valueNumber, 38);
      expect(find.text('In air: No value recorded'), findsOneWidget);
    });

    testWidgets('a step that insists on its value says nothing of optional', (
      tester,
    ) async {
      await pumpRun(tester, items: [cell()]);
      await tester.tap(find.text('Step 0'));
      await tester.pumpAndSettle();
      expect(find.text('Optional'), findsNothing);
    });
  });

  testWidgets('an optional reading still saves blank', (tester) async {
    final store = await pumpRun(tester, items: [cell(required: false)]);
    await enter(tester, '');
    expect(store.writes.single.state, PreDiveItemState.done);
    expect(store.writes.single.valueNumber, isNull);
  });

  testWidgets('an optional reading erased after a reset is removed', (
    tester,
  ) async {
    final store = await pumpRun(tester, items: [cell(required: false)]);
    await enter(tester, '38');
    await tester.tap(find.text('Keep and flag'));
    await tester.pumpAndSettle();
    expect(store.items.single.valueNumber, 38);
    store.items = [
      store.items.single.copyWith(
        state: PreDiveItemState.pending,
        completedAt: null,
      ),
    ];
    store.announce();
    await tester.pumpAndSettle();

    await enter(tester, '');

    expect(store.items.single.state, PreDiveItemState.done);
    expect(store.items.single.valueNumber, isNull);
  });

  testWidgets('a long label fits a narrow phone at twice the text size', (
    tester,
  ) async {
    await pumpRun(
      tester,
      size: const Size(320, 640),
      textScale: 2,
      items: [
        step(
          0,
          type: PreDiveItemType.value,
          unit: 'mV',
          label: 'Third oxygen sensor reading ' * 4,
          min: 50,
          max: 62,
        ),
      ],
    );
    await enter(tester, '38');
    expect(find.text(_title), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
