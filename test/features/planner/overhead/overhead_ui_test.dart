import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    show PlanMode;
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/entities/mission/dpv_mission.dart';
import 'package:submersion/features/planner/presentation/mission/mission_toggle_row.dart';
import 'package:submersion/features/planner/presentation/panes/plan_editor_pane.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_hover.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_runtime_table.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_returns_in_profile.dart';

import '../../../helpers/test_app.dart';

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
      overrides: [
        settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
      ],
      child: const PlanEditorPane(),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(PlanEditorPane)));
}

/// A way in: a descent to 20 m and 20 minutes along the passage.
void _addWayIn(ProviderContainer container) {
  final notifier = container.read(divePlanNotifierProvider.notifier);
  final tank = container.read(divePlanNotifierProvider).tanks.first;
  notifier.addSegment(
    PlanSegment.travel(
      id: 'descent',
      fromDepth: 0,
      targetDepth: 20,
      ratePerMinute: 18,
      tankId: tank.id,
      gasMix: tank.gasMix,
    ),
  );
  notifier.addSegment(
    PlanSegment.hold(
      id: 'passage',
      depth: 20,
      durationMinutes: 20,
      tankId: tank.id,
      gasMix: tank.gasMix,
      order: 1,
    ),
  );
}

Future<void> _turnOn(WidgetTester tester) async {
  await tester.tap(
    find.descendant(
      of: find.byKey(const Key('overheadToggle')),
      matching: find.byType(Switch),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _keyStartsWith(String prefix) => find.byWidgetPredicate(
  (w) =>
      w.key is ValueKey<String> &&
      (w.key! as ValueKey<String>).value.startsWith(prefix),
);

void main() {
  testWidgets('the overhead toggle opens the section and hides the mission', (
    tester,
  ) async {
    final container = await _open(tester);
    expect(find.byKey(const Key('overheadToggle')), findsOneWidget);
    expect(find.byKey(const Key('overheadSection')), findsNothing);

    await _turnOn(tester);

    expect(container.read(divePlanNotifierProvider).overhead?.enabled, isTrue);
    expect(find.byKey(const Key('overheadSection')), findsOneWidget);
    expect(find.byType(MissionToggleRow), findsNothing);

    await _turnOn(tester);

    expect(container.read(divePlanNotifierProvider).overhead?.enabled, isFalse);
    expect(find.byKey(const Key('overheadSection')), findsNothing);
    expect(find.byType(MissionToggleRow), findsOneWidget);
  });

  testWidgets('turning the mission on hides the overhead toggle', (
    tester,
  ) async {
    await _open(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(MissionToggleRow),
        matching: find.byType(SwitchListTile),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('overheadToggle')), findsNothing);
  });

  testWidgets('a plan with both a mission and overhead keeps the mission '
      'toggle to resolve them', (tester) async {
    final container = await _open(tester);
    container.read(divePlanNotifierProvider.notifier)
      ..setOverheadEnabled(true)
      ..enableMission(const DpvMission());
    await tester.pumpAndSettle();
    expect(find.byType(MissionToggleRow), findsOneWidget);
  });

  testWidgets('off open circuit the toggle can still switch overhead off', (
    tester,
  ) async {
    final container = await _open(tester);
    await _turnOn(tester);
    final notifier = container.read(divePlanNotifierProvider.notifier);
    notifier.updateMode(PlanMode.ccr);
    notifier.markSaved();
    await tester.pumpAndSettle();

    await _turnOn(tester);

    final state = container.read(divePlanNotifierProvider);
    expect(state.overhead?.enabled, isFalse);
    expect(state.isDirty, isTrue);
  });

  testWidgets('switching overhead to what it is changes nothing', (
    tester,
  ) async {
    final container = await _open(tester);
    final notifier = container.read(divePlanNotifierProvider.notifier);
    notifier.setOverheadEnabled(true);
    notifier.markSaved();
    notifier.setOverheadEnabled(true);
    expect(container.read(divePlanNotifierProvider).isDirty, isFalse);
  });

  testWidgets('a turn back makes the chart read-only, a junction does not', (
    tester,
  ) async {
    final container = await _open(tester);
    _addWayIn(container);
    final notifier = container.read(divePlanNotifierProvider.notifier);
    notifier.setOverheadEnabled(true);
    RouteMarker marker(RouteMarkerKind kind) => RouteMarker(
      id: kind.name,
      afterSegmentId: 'passage',
      kind: kind,
      label: 'T1',
    );
    notifier.editOverhead(
      (o) => o.copyWith(markers: [marker(RouteMarkerKind.junction)]),
    );
    expect(
      container.read(divePlanNotifierProvider).overheadReturnsInProfile,
      isFalse,
    );
    notifier.editOverhead(
      (o) =>
          o.copyWith(markers: [...o.markers, marker(RouteMarkerKind.turnBack)]),
    );
    expect(
      container.read(divePlanNotifierProvider).overheadReturnsInProfile,
      isTrue,
    );
    notifier.setOverheadEnabled(false);
    expect(
      container.read(divePlanNotifierProvider).overheadReturnsInProfile,
      isFalse,
    );
  });

  testWidgets('removing a junction asks about the returns that lead to it', (
    tester,
  ) async {
    final container = await _open(tester);
    _addWayIn(container);
    final notifier = container.read(divePlanNotifierProvider.notifier);
    final tank = container.read(divePlanNotifierProvider).tanks.first;
    notifier.addSegment(
      PlanSegment.hold(
        id: 'side',
        depth: 20,
        durationMinutes: 5,
        tankId: tank.id,
        gasMix: tank.gasMix,
        order: 2,
      ),
    );
    notifier.setOverheadEnabled(true);
    notifier.editOverhead(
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
            afterSegmentId: 'side',
            kind: RouteMarkerKind.turnBack,
            label: 'T1',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    Future<void> deleteJunction() async {
      await tester.tap(find.byKey(const ValueKey('overheadMarker-j')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove marker'));
      await tester.pumpAndSettle();
    }

    // Cancel leaves both.
    await deleteJunction();
    expect(find.byKey(const Key('overheadCutOffDialog')), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    List<String> ids() => [
      for (final m
          in container.read(divePlanNotifierProvider).overhead!.markers)
        m.id,
    ];
    expect(ids(), ['j', 'b']);

    // "Remove them too" takes the return along.
    await deleteJunction();
    await tester.tap(find.text('Remove them too'));
    await tester.pumpAndSettle();
    expect(ids(), isEmpty);
  });

  testWidgets('the deco schedule marks junctions and the turn (#5540)', (
    tester,
  ) async {
    final container = await _open(tester);
    _addWayIn(container);
    final notifier = container.read(divePlanNotifierProvider.notifier);
    final tank = container.read(divePlanNotifierProvider).tanks.first;
    notifier.addSegment(
      PlanSegment.hold(
        id: 'on',
        depth: 20,
        durationMinutes: 10,
        tankId: tank.id,
        gasMix: tank.gasMix,
        order: 2,
      ),
    );
    notifier.setOverheadEnabled(true);
    notifier.editOverhead(
      (o) => o.copyWith(
        markers: const [
          RouteMarker(
            id: 'j',
            afterSegmentId: 'passage',
            kind: RouteMarkerKind.junction,
            label: 'T1',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    final outcome = container.read(planOutcomeProvider);
    expect(outcome.overhead, isNotNull);

    await tester.pumpWidget(
      testApp(
        // The same overrides as the editor: the scope stays the same.
        overrides: [
          settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
        ],
        child: SingleChildScrollView(
          child: PlanRuntimeTable(
            outcome: outcome,
            units: const UnitFormatter(AppSettings()),
            editable: false,
            stopMinimums: const {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // T1 on the way in and again on the way out, and the turn between.
    final junctions = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith(
            'planRouteMark-junction-',
          ),
    );
    expect(junctions, findsNWidgets(2));
    expect(find.text('At T1'), findsNWidgets(2));
    expect(
      find.byKey(
        ValueKey('planRouteMark-turn-${outcome.overhead!.turnSeconds}'),
      ),
      findsOneWidget,
    );
    expect(find.text('Turn'), findsOneWidget);
    expect(find.byType(PlanHoverTarget), findsWidgets);

    // A table of another plan, such as a logged dive's, stays out of the
    // editor's shared hover.
    await tester.pumpWidget(
      testApp(
        overrides: [
          settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
        ],
        child: SingleChildScrollView(
          child: PlanRuntimeTable(
            outcome: outcome,
            units: const UnitFormatter(AppSettings()),
            editable: false,
            stopMinimums: const {},
            sharesHover: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(PlanHoverTarget), findsNothing);
    expect(find.text('At T1'), findsNWidgets(2));
  });

  testWidgets('a segment after a return starts at the junction (#5540)', (
    tester,
  ) async {
    final container = await _open(tester);
    _addWayIn(container);
    final notifier = container.read(divePlanNotifierProvider.notifier);
    final tank = container.read(divePlanNotifierProvider).tanks.first;
    notifier.addSegment(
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
    notifier.addSegment(
      PlanSegment.travel(
        id: 'on',
        fromDepth: 15,
        targetDepth: 25,
        ratePerMinute: 10,
        tankId: tank.id,
        gasMix: tank.gasMix,
        order: 3,
      ),
    );
    notifier.setOverheadEnabled(true);
    notifier.editOverhead(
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

    // Back at T1 the team is at 20 m again, not at the 15 m of the side
    // passage it swam back out of.
    final on = RegExp(r'Descent 20(\.0)?m → 25(\.0)?m');
    expect(find.textContaining(on), findsOneWidget);

    // The "back to" chip stands for its return in the shared hover.
    final chip = find.byKey(const ValueKey('overheadMarker-b'));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(chip));
    await tester.pump();
    final ranges = container.read(planHoverRangeProvider);
    expect(ranges, isNotNull);
    final range = ranges!.first;
    expect(range.end, greaterThan(range.start));
    expect(tester.widget<ActionChip>(chip).backgroundColor, isNotNull);

    await mouse.moveTo(Offset.zero);
    await tester.pump();
    expect(container.read(planHoverRangeProvider), isNull);
    expect(tester.widget<ActionChip>(chip).backgroundColor, isNull);

    // The profile pointer inside the return lights the chip as well.
    container.read(scrubTimeProvider.notifier).state = (range.start + 1)
        .toDouble();
    await tester.pump();
    expect(tester.widget<ActionChip>(chip).backgroundColor, isNotNull);
    container.read(scrubTimeProvider.notifier).state = null;
    await tester.pump();

    // A segment stands for every time the team is in its passage: the side
    // passage it swims in is swum again on the way back to T1.
    final side = find.textContaining(RegExp(r'20(\.0)?m → 15(\.0)?m'));
    await mouse.moveTo(tester.getCenter(side.first));
    await tester.pump();
    final sideRanges = container.read(planHoverRangeProvider);
    // Its own stretch, and the passage's: the way in there and the return
    // that follows it at once.
    expect(sideRanges, hasLength(2));
    expect(sideRanges![1].end, greaterThan(sideRanges[0].end));
    await mouse.moveTo(Offset.zero);
    await tester.pump();
  });

  testWidgets('a deleted segment takes its markers with it', (tester) async {
    final container = await _open(tester);
    _addWayIn(container);
    final notifier = container.read(divePlanNotifierProvider.notifier);
    notifier.setOverheadEnabled(true);
    notifier.editOverhead(
      (o) => o.copyWith(
        markers: const [
          RouteMarker(
            id: 'm',
            afterSegmentId: 'passage',
            kind: RouteMarkerKind.junction,
            label: 'T1',
          ),
        ],
      ),
    );
    notifier.removeSegment('passage');
    expect(container.read(divePlanNotifierProvider).overhead!.markers, isEmpty);
  });

  testWidgets('a buddy added through the editor joins the team', (
    tester,
  ) async {
    final container = await _open(tester);
    await _turnOn(tester);

    await tester.ensureVisible(find.byKey(const Key('overheadAddBuddy')));
    await tester.tap(find.byKey(const Key('overheadAddBuddy')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('overheadBuddyName')), 'Kim');
    await tester.tap(find.byKey(const Key('overheadBuddySave')));
    await tester.pumpAndSettle();

    final team = container.read(divePlanNotifierProvider).overhead!.team;
    expect(team.map((b) => b.name), ['Kim']);
    expect(_keyStartsWith('overheadBuddy-'), findsOneWidget);
  });

  testWidgets('a segment marker names a junction and shows as a chip', (
    tester,
  ) async {
    final container = await _open(tester);
    _addWayIn(container);
    await _turnOn(tester);
    final segments = container.read(divePlanNotifierProvider).segments;
    expect(segments, hasLength(2));

    final add = find.byKey(Key('overheadAddMarker-${segments.first.id}'));
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.enterText(find.byKey(const Key('overheadMarkerLabel')), 'T1');
    await tester.pump();
    await tester.tap(find.byKey(const Key('overheadMarkerSave')));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);

    final markers = container.read(divePlanNotifierProvider).overhead!.markers;
    expect(markers, hasLength(1));
    expect(markers.single.label, 'T1');
    expect(markers.single.afterSegmentId, segments.first.id);
    expect(_keyStartsWith('overheadMarker-'), findsOneWidget);
    // One marker per segment: the add action is gone for that segment.
    expect(add, findsNothing);
  });

  testWidgets('a bend needs no name and shows its heading as a chip', (
    tester,
  ) async {
    final container = await _open(tester);
    _addWayIn(container);
    await _turnOn(tester);
    final segments = container.read(divePlanNotifierProvider).segments;

    final add = find.byKey(Key('overheadAddMarker-${segments.first.id}'));
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bend'));
    await tester.pumpAndSettle();
    // No name for a bend, and it can be saved straight away.
    expect(find.byKey(const Key('overheadMarkerLabel')), findsNothing);
    await tester.enterText(
      find
          .descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextField),
          )
          .first,
      '45',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('overheadMarkerSave')));
    await tester.pumpAndSettle();

    final marker = container
        .read(divePlanNotifierProvider)
        .overhead!
        .markers
        .single;
    expect(marker.kind, RouteMarkerKind.bend);
    expect(marker.label, isEmpty);
    expect(marker.next.headingDeg, 45);
    expect(find.text('Bend, compass heading 45°'), findsOneWidget);
  });

  testWidgets('a segment with marker chips shows one drag handle on desktop', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final container = await _open(tester);
      _addWayIn(container);
      await _turnOn(tester);
      container
          .read(divePlanNotifierProvider.notifier)
          .editOverhead(
            (o) => o.copyWith(
              markers: [
                const RouteMarker(
                  id: 'm1',
                  afterSegmentId: 'descent',
                  kind: RouteMarkerKind.junction,
                  label: 'T1',
                ),
              ],
            ),
          );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.drag_handle), findsNWidgets(2));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('the result card and the sketch show for a planned way in', (
    tester,
  ) async {
    _addWayIn(await _open(tester));
    await _turnOn(tester);
    expect(find.byKey(const Key('overheadResult')), findsOneWidget);
    expect(find.byKey(const Key('overheadRouteSketch')), findsOneWidget);
    // Without buddies the check covers only the diver's own exit.
    expect(
      find.text(
        'Worst case: gas above the reserve / gas needed to get yourself '
        'out under stress.',
      ),
      findsOneWidget,
    );

    await tester.ensureVisible(find.byKey(const Key('overheadAssumptions')));
    await tester.tap(find.byKey(const Key('overheadAssumptions')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('overheadAssumptionsSheet')), findsOneWidget);
  });

  testWidgets('two bends the exit passes at once each get a schedule row', (
    tester,
  ) async {
    final container = await _open(tester);
    _addWayIn(container);
    final notifier = container.read(divePlanNotifierProvider.notifier);
    notifier.setOverheadEnabled(true);
    // Two markers after one segment, as a plan file can hold: nothing is
    // swum between them, so the exit passes both at the same moment.
    notifier.editOverhead(
      (o) => o.copyWith(
        markers: const [
          RouteMarker(
            id: 'b1',
            afterSegmentId: 'passage',
            kind: RouteMarkerKind.bend,
            label: '',
          ),
          RouteMarker(
            id: 'b2',
            afterSegmentId: 'passage',
            kind: RouteMarkerKind.bend,
            label: '',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    final outcome = container.read(planOutcomeProvider);

    await tester.pumpWidget(
      testApp(
        overrides: [
          settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
        ],
        child: SingleChildScrollView(
          child: PlanRuntimeTable(
            outcome: outcome,
            units: const UnitFormatter(AppSettings()),
            editable: false,
            stopMinimums: const {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(_keyStartsWith('planRouteMark-bend-'), findsNWidgets(2));
  });

  testWidgets('removing a segment names the junction its returns lead to', (
    tester,
  ) async {
    final container = await _open(tester);
    _addWayIn(container);
    final notifier = container.read(divePlanNotifierProvider.notifier);
    final tank = container.read(divePlanNotifierProvider).tanks.first;
    notifier.addSegment(
      PlanSegment.hold(
        id: 'side',
        depth: 20,
        durationMinutes: 5,
        tankId: tank.id,
        gasMix: tank.gasMix,
        order: 2,
      ),
    );
    notifier.setOverheadEnabled(true);
    // Two junctions after one segment, as a plan file can hold; only B has
    // a return leading to it.
    notifier.editOverhead(
      (o) => o.copyWith(
        markers: const [
          RouteMarker(
            id: 'a',
            afterSegmentId: 'passage',
            kind: RouteMarkerKind.junction,
            label: 'A',
          ),
          RouteMarker(
            id: 'b',
            afterSegmentId: 'passage',
            kind: RouteMarkerKind.junction,
            label: 'B',
          ),
          RouteMarker(
            id: 'back',
            afterSegmentId: 'side',
            kind: RouteMarkerKind.turnBack,
            label: 'B',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.delete).at(1));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('overheadCutOffDialog')), findsOneWidget);
    expect(find.text('Markers lead back to B'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });
}
