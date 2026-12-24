import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_session.dart';
import 'package:submersion/features/pre_dive/presentation/widgets/session_item_tile.dart';

import 'pre_dive_runner_harness.dart';

const _allResolved = 'All steps are resolved.';

void main() {
  final sections = [section('a', 'Assembly', 0), section('c', 'Cells', 1)];

  /// Assembly is finished; Cells has one done and two to go.
  List<PreDiveSessionItem> build() => [
    step(0, minutesAgo: 3, sectionId: 'a'),
    step(1, minutesAgo: 2, sectionId: 'a'),
    step(2, minutesAgo: 1, sectionId: 'c'),
    step(3, sectionId: 'c'),
    step(4, sectionId: 'c'),
  ];

  Future<void> toggle(WidgetTester tester) async {
    await tester.tap(find.text('Hide done'));
    await tester.pumpAndSettle();
  }

  testWidgets('every section header shows its resolved count, hidden or not', (
    tester,
  ) async {
    await pumpRun(tester, items: build(), sections: sections);
    expect(find.text('2 / 2'), findsOneWidget);
    expect(find.text('1 / 3'), findsOneWidget);
    await toggle(tester);
    expect(find.text('2 / 2'), findsOneWidget);
    expect(find.text('1 / 3'), findsOneWidget);
  });

  testWidgets('hides resolved steps, keeps the headers, and comes back', (
    tester,
  ) async {
    await pumpRun(tester, items: build(), sections: sections);
    expect(find.text('Step 0'), findsOneWidget);
    await toggle(tester);
    for (final hidden in ['Step 0', 'Step 1', 'Step 2']) {
      expect(find.text(hidden), findsNothing, reason: hidden);
    }
    expect(find.text('Step 3'), findsOneWidget);
    expect(find.text('Assembly'), findsOneWidget);
    expect(find.text('3 of 5'), findsOneWidget);
    await toggle(tester);
    expect(find.text('Step 0'), findsOneWidget);
  });

  testWidgets('a step leaves the list as it is ticked', (tester) async {
    await pumpRun(tester, items: build(), sections: sections);
    await toggle(tester);
    await tester.tap(find.text('Step 3'));
    await tester.pumpAndSettle();
    expect(find.text('Step 3'), findsNothing);
    expect(find.text('2 / 3'), findsOneWidget);
  });

  testWidgets('flagged and skipped steps hide too, and the flag chip stays', (
    tester,
  ) async {
    await pumpRun(
      tester,
      items: [
        step(0, minutesAgo: 2, state: PreDiveItemState.flagged),
        step(1, minutesAgo: 1, state: PreDiveItemState.skipped),
        step(2),
      ],
    );
    await toggle(tester);
    expect(find.text('Step 0'), findsNothing);
    expect(find.text('Step 1'), findsNothing);
    expect(find.text('1 flagged'), findsOneWidget);
  });

  testWidgets('strict order still picks the same next step', (tester) async {
    final store = await pumpRun(tester, items: build(), sections: sections);
    await toggle(tester);
    await tester.tap(find.text('Step 4'));
    await tester.pumpAndSettle();
    expect(store.writes, isEmpty);
    await tester.tap(find.text('Step 3'));
    await tester.pumpAndSettle();
    expect(store.writes.single.itemId, 'i3');
  });

  testWidgets('when every step is resolved the list says so', (tester) async {
    await pumpRun(
      tester,
      items: [
        step(0, minutesAgo: 2, sectionId: 'a'),
        step(1, minutesAgo: 1, sectionId: 'c'),
      ],
      sections: sections,
    );
    expect(find.text(_allResolved), findsNothing);
    await toggle(tester);
    expect(find.text(_allResolved), findsOneWidget);
    expect(find.text('Assembly'), findsOneWidget);
  });

  testWidgets('a run with no sections hides steps without headers', (
    tester,
  ) async {
    await pumpRun(tester, items: [step(0, minutesAgo: 1), step(1)]);
    await toggle(tester);
    expect(find.text('Step 0'), findsNothing);
    expect(find.text('Step 1'), findsOneWidget);
    expect(find.textContaining(' / '), findsNothing);
  });

  testWidgets('a locked run shows every step and no toggle', (tester) async {
    await pumpRun(
      tester,
      session: run(status: PreDiveSessionStatus.completed),
      items: build(),
      sections: sections,
      hideDone: true,
    );
    expect(find.text('Hide done'), findsNothing);
    expect(find.text('Step 0'), findsOneWidget);
    expect(find.text(_allResolved), findsNothing);
  });

  testWidgets('the remembered choice applies when a run opens', (tester) async {
    await pumpRun(tester, items: build(), sections: sections, hideDone: true);
    expect(find.text('Step 0'), findsNothing);
  });

  testWidgets('"take me back" shows a step that was hidden', (tester) async {
    await pumpRun(
      tester,
      items: [
        step(0, minutesAgo: 40, sectionId: 'a'),
        step(1, minutesAgo: 30, sectionId: 'a'),
        step(2, sectionId: 'c'),
      ],
      sections: sections,
      hideDone: true,
    );
    await tester.tap(find.text('No, take me back'));
    await tester.pumpAndSettle();
    expect(find.text('Step 1').hitTestable(), findsOneWidget);
    expect(find.text('Step 0'), findsNothing);
  });

  testWidgets('a 41-step run builds only its unresolved steps', (tester) async {
    await pumpRun(
      tester,
      hideDone: true,
      items: [
        for (var i = 0; i < 38; i++) step(i, minutesAgo: 1),
        for (var i = 38; i < 41; i++) step(i),
      ],
    );
    expect(find.byType(SessionItemTile), findsNWidgets(3));
    expect(find.text('Step 38').hitTestable(), findsOneWidget);
  });

  for (final width in [320.0, 1400.0]) {
    testWidgets('fits at $width wide and twice the text size', (tester) async {
      await pumpRun(
        tester,
        size: Size(width, 800),
        textScale: 2,
        items: [
          step(0, sectionId: 'long'),
          step(1, sectionId: 'long'),
        ],
        sections: [section('long', 'Counterlungs and loop hoses ' * 5, 0)],
      );
      expect(tester.takeException(), isNull);
      expect(find.text('0 / 2').hitTestable(), findsOneWidget);
      expect(find.text('Hide done').hitTestable(), findsOneWidget);
    });
  }
}
