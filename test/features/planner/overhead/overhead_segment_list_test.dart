import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/segment_editor.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/segment_list.dart';
import 'package:submersion/features/planner/domain/entities/overhead/route_entry.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_route_rows.dart';
import 'package:submersion/features/planner/presentation/panes/plan_editor_pane.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/test_app.dart';

/// The segment list of an overhead plan, entered in the order it is dived
/// (issue #6156): where a new or edited segment starts, what it takes over
/// from before it, and what a drag moves.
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
/// to T1 for the segment after it: the team is at 20 m again there.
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
        entry: RouteEntry(
          junctions: const [
            RouteJunction(id: 'j', afterSegmentId: 'passage', label: 'T1'),
          ],
          segments: {
            if (withSegmentAfter) 'on': const SegmentRoute(startsAt: 'T1'),
          },
        ),
      ),
    );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  Finder field(String key) => find.descendant(
    of: find.byKey(Key(key)),
    matching: find.byType(TextField),
  );
  RouteEntry entryOf(ProviderContainer container) =>
      container.read(divePlanNotifierProvider).overhead!.route;
  Future<void> openNew(WidgetTester tester) async {
    final add = find.byKey(const Key('overheadAddSegment'));
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
  }

  Future<void> startAt(WidgetTester tester, String label) async {
    await tester.tap(find.byKey(const Key('overheadStartsAt')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
  }

  testWidgets('a new segment carries on, or starts at a T reached before', (
    tester,
  ) async {
    final container = await _sidePassage(tester);
    await openNew(tester);
    // Level at 15 m, where the side passage ended.
    expect(find.textContaining('15'), findsWidgets);
    final depth = find
        .descendant(
          of: find.byType(SegmentEditor),
          matching: find.byType(TextField),
        )
        .at(1);
    expect(tester.widget<TextField>(depth).controller!.text, '15');

    // From T1 it starts at 20 m, and stays level there.
    await startAt(tester, 'T1');
    expect(tester.widget<TextField>(depth).controller!.text, '20');
    await tester.enterText(field('overheadHeading'), '270');
    await tester.pump();
    await save(tester);

    final state = container.read(divePlanNotifierProvider);
    expect(state.segments.last.targetDepth, 20);
    expect(
      entryOf(container).segment(state.segments.last.id),
      const SegmentRoute(startsAt: 'T1', headingDeg: 270),
    );
    expect(find.byType(OverheadReturnRow), findsOneWidget);
  });

  testWidgets('a current is entered from the diver\'s side and carries on', (
    tester,
  ) async {
    final container = await _sidePassage(tester);
    await tester.tap(find.byTooltip('Edit segment').first);
    await tester.pumpAndSettle();
    // Nothing before it to take over, and no speed to ask for yet.
    expect(find.byKey(const Key('overheadCurrent-asBefore')), findsNothing);
    expect(find.byKey(const Key('overheadCurrentSpeed')), findsNothing);

    await tester.tap(find.text('Against me'));
    await tester.pumpAndSettle();
    // A direction without a speed is no current: it is asked for.
    await save(tester);
    expect(find.byType(SegmentEditor), findsOneWidget);
    await tester.enterText(field('overheadCurrentSpeed'), '6');
    await tester.pump();
    await save(tester);
    expect(entryOf(container).segment('descent').againstMetersPerMinute, 6);
    // Taken over by the next segment, and suggested after T1.
    expect(find.textContaining('6m/min against me'), findsNWidgets(3));
    expect(find.textContaining('Check the current'), findsOneWidget);

    await tester.tap(find.byKey(const Key('overheadCurrentOk-up')));
    await tester.pumpAndSettle();
    expect(entryOf(container).segment('up').againstMetersPerMinute, 6);
    expect(find.textContaining('Check the current'), findsNothing);
  });

  testWidgets('a current after a T can be changed or ruled out', (
    tester,
  ) async {
    final container = await _sidePassage(tester);
    final notifier = container.read(divePlanNotifierProvider.notifier);
    notifier.editOverhead(
      (o) => o.copyWith(
        entry: o.route.withSegment(
          'descent',
          const SegmentRoute(againstMetersPerMinute: 6),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> editUp() async {
      final edit = find.byTooltip('Edit segment').at(2);
      await tester.ensureVisible(edit);
      await tester.tap(edit);
      await tester.pumpAndSettle();
    }

    await editUp();
    expect(find.text('As before: 6m/min against me'), findsOneWidget);
    await tester.tap(find.byKey(const Key('overheadCurrent-none')));
    await tester.pumpAndSettle();
    await save(tester);
    expect(entryOf(container).segment('up').againstMetersPerMinute, 0);
    expect(find.textContaining('Check the current'), findsNothing);

    await editUp();
    await tester.tap(find.byKey(const Key('overheadCurrent-withMe')));
    await tester.pumpAndSettle();
    await tester.enterText(field('overheadCurrentSpeed'), '4');
    await tester.pump();
    await save(tester);
    expect(entryOf(container).segment('up').againstMetersPerMinute, -4);
    expect(find.textContaining('4m/min with me'), findsOneWidget);

    // And handed back to the plan.
    await editUp();
    await tester.tap(find.byKey(const Key('overheadCurrent-asBefore')));
    await tester.pumpAndSettle();
    await save(tester);
    expect(entryOf(container).segment('up'), SegmentRoute.empty);
  });

  testWidgets('a heading not known since a bend is not said to be as before', (
    tester,
  ) async {
    final container = await _sidePassage(tester);
    container
        .read(divePlanNotifierProvider.notifier)
        .editOverhead(
          (o) => o.copyWith(
            entry: const RouteEntry(
              segments: {
                'descent': SegmentRoute(headingDeg: 90),
                'passage': SegmentRoute(headingUnknown: true),
              },
            ),
          ),
        );
    await tester.pumpAndSettle();
    Future<void> edit(int segment) async {
      final button = find.byTooltip('Edit segment').at(segment);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    await edit(1);
    expect(find.textContaining('as before'), findsNothing);
    // Saved untouched, it is still not known; a heading settles it.
    await save(tester);
    expect(
      entryOf(container).segment('passage'),
      const SegmentRoute(headingUnknown: true),
    );
    await edit(1);
    await tester.enterText(field('overheadHeading'), '45');
    await tester.pump();
    await save(tester);
    expect(
      entryOf(container).segment('passage'),
      const SegmentRoute(headingDeg: 45),
    );
  });

  testWidgets('a heading past the compass is refused', (tester) async {
    await _sidePassage(tester);
    await openNew(tester);
    await tester.enterText(field('overheadHeading'), '400');
    await tester.pump();
    await save(tester);
    expect(find.byType(SegmentEditor), findsOneWidget);
  });

  testWidgets('a T moves alone, and never past a segment that starts at it', (
    tester,
  ) async {
    final container = await _sidePassage(tester, withSegmentAfter: true);
    List<String> rows() {
      final state = container.read(divePlanNotifierProvider);
      return [
        for (final row in state.overhead!.route.rows([
          for (final s in state.segments) s.id,
        ]))
          switch (row) {
            SegmentRow(:final segmentId) => segmentId,
            JunctionRow(:final junction) => junction.label,
          },
      ];
    }

    Future<void> drag(int from, int to) async {
      tester
          .widget<ReorderableListView>(find.byType(ReorderableListView))
          .onReorderItem!(from, to);
      await tester.pumpAndSettle();
    }

    expect(rows(), ['descent', 'passage', 'T1', 'up', 'on']);
    await drag(2, 1);
    expect(rows(), ['descent', 'T1', 'passage', 'up', 'on']);

    // "on" starts at T1: neither can pass the other.
    await drag(1, 4);
    expect(rows(), ['descent', 'T1', 'passage', 'up', 'on']);
    expect(
      find.textContaining('a segment starts at T1, so T1 has to be reached'),
      findsOneWidget,
    );
    await drag(4, 0);
    expect(rows(), ['descent', 'T1', 'passage', 'up', 'on']);

    // A segment moves alone and keeps what it carries.
    await drag(3, 0);
    expect(rows(), ['up', 'descent', 'T1', 'passage', 'on']);
    expect(entryOf(container).segment('on').startsAt, 'T1');
  });

  testWidgets('a segment that starts at a T not reached says so', (
    tester,
  ) async {
    final container = await _sidePassage(tester, withSegmentAfter: true);
    container
        .read(divePlanNotifierProvider.notifier)
        .editOverhead(
          (o) => o.copyWith(entry: RouteEntry(segments: o.route.segments)),
        );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('T1 is not reached before this segment'),
      findsOneWidget,
    );
    expect(find.byType(OverheadReturnRow), findsNothing);
  });

  testWidgets('a current that bars the way back to the T is named', (
    tester,
  ) async {
    final container = await _sidePassage(tester, withSegmentAfter: true);
    container
        .read(divePlanNotifierProvider.notifier)
        .editOverhead(
          (o) => o.copyWith(
            entry: o.route.withSegment(
              'up',
              const SegmentRoute(againstMetersPerMinute: -30),
            ),
          ),
        );
    await tester.pumpAndSettle();
    final details = find.byWidgetPredicate(
      (w) => w is OverheadSegmentDetails && w.segmentId == 'on',
    );
    expect(tester.widget<OverheadSegmentDetails>(details).blocked, isTrue);
    expect(
      find.descendant(
        of: details,
        matching: find.textContaining('the team cannot make way'),
      ),
      findsOneWidget,
    );
    expect(find.byType(OverheadReturnRow), findsNothing);
  });

  testWidgets('a start whose way back a current bars is previewed as such', (
    tester,
  ) async {
    // T0 is at the entrance, and the current with the team in the passage from
    // it cannot be swum against.
    final container = await _sidePassage(tester);
    container
        .read(divePlanNotifierProvider.notifier)
        .editOverhead(
          (o) => o.copyWith(
            entry: const RouteEntry(
              junctions: [
                RouteJunction(
                  id: 't0',
                  afterSegmentId: RouteJunction.atStart,
                  label: 'T0',
                ),
              ],
              segments: {'descent': SegmentRoute(againstMetersPerMinute: -30)},
            ),
          ),
        );
    await tester.pumpAndSettle();
    await openNew(tester);
    await startAt(tester, 'T0');
    // The team stays at 15 m, where the side passage ended.
    final depth = find
        .descendant(
          of: find.byType(SegmentEditor),
          matching: find.byType(TextField),
        )
        .at(1);
    expect(tester.widget<TextField>(depth).controller!.text, '15');
    await save(tester);
    final last = container.read(divePlanNotifierProvider).segments.last;
    expect(last.targetDepth, 15);
    expect(entryOf(container).segment(last.id).startsAt, 'T0');
  });

  testWidgets('a T left without a segment can still be renamed and removed', (
    tester,
  ) async {
    final container = await _sidePassage(tester);
    final notifier = container.read(divePlanNotifierProvider.notifier);
    for (final id in ['up', 'passage', 'descent']) {
      notifier.removeSegment(id);
    }
    await tester.pumpAndSettle();
    expect(find.text('T1 reached'), findsOneWidget);
    // The quick plan is still offered.
    expect(find.text('Quick Plan'), findsOneWidget);

    await tester.tap(find.byTooltip('Remove T'));
    await tester.pumpAndSettle();
    expect(entryOf(container).junctions, isEmpty);
    expect(find.byType(OverheadJunctionTile), findsNothing);
  });

  testWidgets('a weak current keeps its value when the segment is edited', (
    tester,
  ) async {
    final container = await _sidePassage(tester);
    void set(double against) => container
        .read(divePlanNotifierProvider.notifier)
        .editOverhead(
          (o) => o.copyWith(
            entry: o.route.withSegment(
              'descent',
              SegmentRoute(againstMetersPerMinute: against),
            ),
          ),
        );
    Future<void> edit() async {
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Edit segment').first);
      await tester.pumpAndSettle();
    }

    set(0.4);
    await edit();
    expect(find.textContaining('0.4m/min against me'), findsWidgets);
    await save(tester);
    expect(find.byType(SegmentEditor), findsNothing);
    expect(entryOf(container).segment('descent').againstMetersPerMinute, 0.4);

    // Turned round, not rounded.
    set(2.64);
    await edit();
    await tester.tap(find.byKey(const Key('overheadCurrent-withMe')));
    await tester.pumpAndSettle();
    await save(tester);
    expect(entryOf(container).segment('descent').againstMetersPerMinute, -2.64);
  });

  testWidgets('a T is renamed with the segments that start at it', (
    tester,
  ) async {
    final container = await _sidePassage(tester, withSegmentAfter: true);
    await tester.tap(find.text('T1 reached'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Edit T'),
      ),
      findsOneWidget,
    );
    await tester.enterText(find.byKey(const Key('overheadJunctionLabel')), 'A');
    await tester.pump();
    await tester.tap(find.byKey(const Key('overheadJunctionSave')));
    await tester.pumpAndSettle();
    expect(find.text('A reached'), findsOneWidget);
    expect(entryOf(container).segment('on').startsAt, 'A');
    expect(find.textContaining('Back to A'), findsOneWidget);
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
