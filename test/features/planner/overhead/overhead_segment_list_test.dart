import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/segment_editor.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/segment_list.dart';
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/presentation/panes/plan_editor_pane.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/test_app.dart';

/// The segment list of an overhead plan: where a new or edited segment
/// starts after a return, and a drag that strands a "back to" (issue #5534).
class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier() : super(const AppSettings());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<ProviderContainer> _open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(400, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    testApp(
      // The labels below are English.
      locale: const Locale('en'),
      overrides: [
        settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
      ],
      child: const PlanEditorPane(),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(PlanEditorPane)));
}

/// In to 20 m along a passage to T1, up a side passage to 15 m, then back
/// to T1: the team is at 20 m again after the side passage.
Future<ProviderContainer> _sidePassage(
  WidgetTester tester, {
  bool withSegmentAfter = false,
}) async {
  final container = await _open(tester);
  final notifier = container.read(divePlanNotifierProvider.notifier);
  final tank = container.read(divePlanNotifierProvider).tanks.first;
  notifier
    ..addSegment(
      PlanSegment.travel(
        id: 'descent',
        fromDepth: 0,
        targetDepth: 20,
        ratePerMinute: 18,
        tankId: tank.id,
        gasMix: tank.gasMix,
      ),
    )
    ..addSegment(
      PlanSegment.hold(
        id: 'passage',
        depth: 20,
        durationMinutes: 20,
        tankId: tank.id,
        gasMix: tank.gasMix,
        order: 1,
      ),
    )
    ..addSegment(
      PlanSegment.travel(
        id: 'up',
        fromDepth: 20,
        targetDepth: 15,
        ratePerMinute: 9,
        tankId: tank.id,
        gasMix: tank.gasMix,
        order: 2,
      ),
    );
  if (withSegmentAfter) {
    notifier.addSegment(
      PlanSegment.hold(
        id: 'on',
        depth: 20,
        durationMinutes: 5,
        tankId: tank.id,
        gasMix: tank.gasMix,
        order: 3,
      ),
    );
  }
  notifier
    ..setOverheadEnabled(true)
    ..editOverhead(
      (o) => o.copyWith(
        markers: const [
          RouteMarker(
            id: 'j',
            afterSegmentId: 'passage',
            kind: RouteMarkerKind.junction,
            label: 'T1',
          ),
          RouteMarker(
            id: 'b',
            afterSegmentId: 'up',
            kind: RouteMarkerKind.turnBack,
            label: 'T1',
          ),
        ],
      ),
    );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  testWidgets('a segment added after a return starts at the junction', (
    tester,
  ) async {
    await _sidePassage(tester);
    await tester.tap(find.byTooltip('Add Segment'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<SegmentEditor>(find.byType(SegmentEditor)).startDepth,
      20,
    );
  });

  testWidgets('a segment edited after a return starts at the junction', (
    tester,
  ) async {
    await _sidePassage(tester, withSegmentAfter: true);
    final edit = find.byTooltip('Edit segment').at(3);
    await tester.ensureVisible(edit);
    await tester.pumpAndSettle();
    await tester.tap(edit);
    await tester.pumpAndSettle();
    final editor = tester.widget<SegmentEditor>(find.byType(SegmentEditor));
    expect(editor.segment?.id, 'on');
    expect(editor.startDepth, 20);
  });

  testWidgets('dragging a junction past its "back to" asks first', (
    tester,
  ) async {
    final container = await _sidePassage(tester);
    List<String> order() => [
      for (final s in container.read(divePlanNotifierProvider).segments) s.id,
    ];
    void drag(int from, int to) => tester
        .widget<ReorderableListView>(find.byType(ReorderableListView))
        .onReorderItem!(from, to);

    // The passage, and the junction after it, moved past the side passage.
    drag(1, 2);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('overheadCutOffDialog')), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(order(), ['descent', 'passage', 'up']);

    drag(1, 2);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove them too'));
    await tester.pumpAndSettle();
    expect(order(), ['descent', 'up', 'passage']);
    final markers = container.read(divePlanNotifierProvider).overhead!.markers;
    expect(markers.map((m) => m.id), ['j']);
  });

  testWidgets('a drag the list moved under while asking moves nothing', (
    tester,
  ) async {
    final container = await _sidePassage(tester);
    List<String> order() => [
      for (final s in container.read(divePlanNotifierProvider).segments) s.id,
    ];
    tester
        .widget<ReorderableListView>(find.byType(ReorderableListView))
        .onReorderItem!(1, 2);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('overheadCutOffDialog')), findsOneWidget);

    // The list changes while the question is open.
    container.read(divePlanNotifierProvider.notifier).reorderSegments(0, 2);
    await tester.pumpAndSettle();
    expect(order(), ['passage', 'up', 'descent']);

    await tester.tap(find.text('Remove them too'));
    await tester.pumpAndSettle();
    // The answer was about another order: nothing moves or goes.
    expect(order(), ['passage', 'up', 'descent']);
    expect(
      container
          .read(divePlanNotifierProvider)
          .overhead!
          .markers
          .map((m) => m.id),
      ['j', 'b'],
    );
  });

  testWidgets('a drag that keeps the junction first moves without asking', (
    tester,
  ) async {
    final container = await _sidePassage(tester);
    tester
        .widget<ReorderableListView>(find.byType(ReorderableListView))
        .onReorderItem!(0, 1);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('overheadCutOffDialog')), findsNothing);
    expect(
      [for (final s in container.read(divePlanNotifierProvider).segments) s.id],
      ['passage', 'descent', 'up'],
    );
  });
  testWidgets('a flat leg the way in ends on is no stop on an overhead plan', (
    tester,
  ) async {
    final container = await _open(tester);
    final notifier = container.read(divePlanNotifierProvider.notifier);
    final tank = container.read(divePlanNotifierProvider).tanks.first;
    notifier
      ..addSegment(
        PlanSegment.travel(
          id: 'descent',
          fromDepth: 0,
          targetDepth: 30,
          ratePerMinute: 18,
          tankId: tank.id,
          gasMix: tank.gasMix,
        ),
      )
      ..addSegment(
        PlanSegment.travel(
          id: 'up',
          fromDepth: 30,
          targetDepth: 20,
          ratePerMinute: 9,
          tankId: tank.id,
          gasMix: tank.gasMix,
          order: 1,
        ),
      )
      ..addSegment(
        PlanSegment.hold(
          id: 'along',
          depth: 20,
          durationMinutes: 10,
          tankId: tank.id,
          gasMix: tank.gasMix,
          order: 2,
        ),
      );
    await tester.pumpAndSettle();
    Finder inList(IconData icon) => find.descendant(
      of: find.byType(SegmentList),
      matching: find.byIcon(icon),
    );
    // On an open-water plan the flat leg at 20 m after 30 m reads as a stop.
    expect(inList(Icons.stop_circle), findsOneWidget);

    notifier.setOverheadEnabled(true);
    await tester.pumpAndSettle();

    // In a cave the team swims on from there and back the way it came.
    expect(inList(Icons.stop_circle), findsNothing);
  });
}
