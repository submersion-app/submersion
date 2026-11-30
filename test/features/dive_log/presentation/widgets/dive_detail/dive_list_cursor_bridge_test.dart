import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/list_profile_cursor_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_tracking_provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/dive_list_cursor_bridge.dart';

/// A sample every 10 s from 0 to 600 s.
final _chartProfile = [
  for (var t = 0; t <= 600; t += 10)
    DiveProfilePoint(timestamp: t, depth: t / 30),
];

void main() {
  late ProviderContainer container;
  late ValueNotifier<bool> shown;
  late ValueNotifier<List<DiveProfilePoint>> series;
  late ValueNotifier<int> generation;
  late ValueNotifier<String> diveId;

  Future<void> pump(WidgetTester tester, {int? index}) async {
    container = ProviderContainer();
    addTearDown(container.dispose);
    if (index != null) {
      container.read(profileTrackingIndexProvider('d1').notifier).state = index;
    }
    shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    series = ValueNotifier(_chartProfile);
    addTearDown(series.dispose);
    generation = ValueNotifier(0);
    addTearDown(generation.dispose);
    diveId = ValueNotifier('d1');
    addTearDown(diveId.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: ValueListenableBuilder<bool>(
          valueListenable: shown,
          builder: (context, visible, _) => visible
              ? ListenableBuilder(
                  listenable: Listenable.merge([series, generation, diveId]),
                  builder: (context, _) => DiveListCursorBridge(
                    key: ValueKey(generation.value),
                    diveId: diveId.value,
                    chartProfile: series.value,
                    child: const SizedBox.expand(),
                  ),
                )
              : const SizedBox.expand(),
        ),
      ),
    );
  }

  Future<void> setIndex(
    WidgetTester tester,
    int? index, {
    String dive = 'd1',
  }) async {
    container.read(profileTrackingIndexProvider(dive).notifier).state = index;
    await tester.pump();
  }

  Future<void> setList(WidgetTester tester, ListProfileCursor? cursor) async {
    container.read(listProfileCursorProvider.notifier).state = cursor;
    await tester.pump();
  }

  ListProfileCursor? listCursor() => container.read(listProfileCursorProvider);

  group('DiveListCursorBridge (#5223)', () {
    testWidgets('a detail scrub shows on the list', (tester) async {
      await pump(tester);

      await setIndex(tester, 30);

      expect(listCursor(), (diveId: 'd1', seconds: 300));
    });

    testWidgets('clearing the detail cursor clears the list', (tester) async {
      await pump(tester);
      await setIndex(tester, 30);

      await setIndex(tester, null);

      expect(listCursor(), isNull);
    });

    testWidgets('a detail clear leaves another dive\'s mark alone', (
      tester,
    ) async {
      await pump(tester);
      await setIndex(tester, 30);
      await setList(tester, (diveId: 'd2', seconds: 50));

      await setIndex(tester, null);

      expect(listCursor(), (diveId: 'd2', seconds: 50));
    });

    testWidgets('the list cursor moves no detail cursor', (tester) async {
      await pump(tester);

      await setList(tester, (diveId: 'd1', seconds: 125));

      expect(container.read(profileTrackingIndexProvider('d1')), isNull);
    });

    testWidgets('leaving the page clears this dive\'s mark', (tester) async {
      await pump(tester);
      await setIndex(tester, 30);

      shown.value = false;
      await tester.pump();
      await tester.pump();

      expect(listCursor(), isNull);
    });

    testWidgets('leaving the page leaves another dive\'s mark alone', (
      tester,
    ) async {
      await pump(tester);
      await setList(tester, (diveId: 'd2', seconds: 50));

      shown.value = false;
      await tester.pump();
      await tester.pump();

      expect(listCursor(), (diveId: 'd2', seconds: 50));
    });

    testWidgets('a cursor already set when the page opens shows on the list', (
      tester,
    ) async {
      await pump(tester, index: 30);
      await tester.pump();

      expect(listCursor(), (diveId: 'd1', seconds: 300));
    });

    testWidgets('a new chart series moves the list mark to its sample', (
      tester,
    ) async {
      await pump(tester);
      await setIndex(tester, 30);
      expect(listCursor(), (diveId: 'd1', seconds: 300));

      // Another computer's series, a sample every 20 s: index 30 is 600 s.
      series.value = [
        for (var t = 0; t <= 1200; t += 20)
          DiveProfilePoint(timestamp: t, depth: t / 60),
      ];
      await tester.pump();
      await tester.pump();

      expect(listCursor(), (diveId: 'd1', seconds: 600));
    });

    testWidgets('a page rebuilt for the same dive keeps its mark', (
      tester,
    ) async {
      await pump(tester);
      await setIndex(tester, 30);

      generation.value++;
      await tester.pump();
      await tester.pump();

      expect(listCursor(), (diveId: 'd1', seconds: 300));
    });

    // The detail page hands its bridge another dive without a new key (the
    // master-detail pane, or the arrow keys stepping between dives), so the
    // same state carries on under the new id.
    group('a page handed another dive', () {
      testWidgets('then left, closes without an error', (tester) async {
        await pump(tester);
        diveId.value = 'd2';
        await tester.pump();

        shown.value = false;
        await tester.pump();
        await tester.pump();

        expect(tester.takeException(), isNull);
      });

      testWidgets('clears the first dive\'s mark', (tester) async {
        await pump(tester);
        await setIndex(tester, 30);

        diveId.value = 'd2';
        await tester.pump();
        await tester.pump();

        expect(listCursor(), isNull);
      });

      testWidgets('shows the new dive\'s cursor', (tester) async {
        await pump(tester);
        diveId.value = 'd2';
        await tester.pump();

        await setIndex(tester, 30, dive: 'd2');

        expect(listCursor(), (diveId: 'd2', seconds: 300));
      });

      testWidgets('then back, still clears the first dive\'s mark on leaving', (
        tester,
      ) async {
        await pump(tester);
        diveId.value = 'd2';
        await tester.pump();
        diveId.value = 'd1';
        await tester.pump();
        await tester.pump();
        await setIndex(tester, 30);

        shown.value = false;
        await tester.pump();
        await tester.pump();

        expect(listCursor(), isNull);
      });
    });
  });
}
