import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/deco/entities/setpoint_stage.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_result.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/segment_editor.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/segment_list.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    show PlanMode;
import 'package:submersion/features/planner/domain/services/schedule_lines.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_app.dart';

class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier() : super(const AppSettings());

  @override
  Future<void> setMapStyle(MapStyle style) async =>
      state = state.copyWith(mapStyle: style);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Widget harness({DivePlanState? plan}) => testApp(
    overrides: [
      settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
    ],
    child: SingleChildScrollView(child: SegmentList(plan: plan)),
  );

  ProviderContainer containerOf(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(SegmentList)));

  /// Appends a waypoint on the plan's primary tank unless [tank] is given.
  void addSegment(
    ProviderContainer container, {
    required String id,
    required double depth,
    required int minutes,
    DiveTank? tank,
  }) {
    final tankToUse =
        tank ?? container.read(divePlanNotifierProvider).tanks.first;
    container
        .read(divePlanNotifierProvider.notifier)
        .addSegment(
          PlanSegment(
            id: id,
            targetDepth: depth,
            durationSeconds: minutes * 60,
            tankId: tankToUse.id,
            gasMix: tankToUse.gasMix,
          ),
        );
  }

  ListTile tileAt(WidgetTester tester, int index) =>
      tester.widgetList<ListTile>(find.byType(ListTile)).elementAt(index);

  String subtitleAt(WidgetTester tester, int index) =>
      (tileAt(tester, index).subtitle! as Text).data!;

  group('edit dialog start depth', () {
    testWidgets('a later segment starts where the previous one ended', (
      tester,
    ) async {
      await tester.pumpWidget(harness());
      final container = containerOf(tester);
      // A descent to 30 m, then 20 min on the bottom at 30 m.
      addSegment(container, id: 'down', depth: 30, minutes: 2);
      addSegment(container, id: 'bottom', depth: 30, minutes: 20);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Edit segment').at(1));
      await tester.pumpAndSettle();

      final editor = tester.widget<SegmentEditor>(find.byType(SegmentEditor));
      expect(editor.startDepth, 30.0);
      // The bottom leg starts and ends at 30 m, so the derived phase line can
      // only read as level if the start depth really came from the previous
      // segment (with the old 0 m start it read as a descent).
      expect(find.text('Level at 30m'), findsOneWidget);
    });

    testWidgets('the first segment starts at the surface', (tester) async {
      await tester.pumpWidget(harness());
      final container = containerOf(tester);
      addSegment(container, id: 'down', depth: 30, minutes: 2);
      addSegment(container, id: 'bottom', depth: 30, minutes: 20);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Edit segment').first);
      await tester.pumpAndSettle();

      final editor = tester.widget<SegmentEditor>(find.byType(SegmentEditor));
      expect(editor.startDepth, 0.0);
      expect(find.textContaining('Descent 0m → 30m'), findsOneWidget);
    });
  });

  group('quick plan bottom time includes the descent (#5183)', () {
    testWidgets('reads as one bottom leg of the time entered', (tester) async {
      await tester.pumpWidget(harness());
      containerOf(tester)
          .read(divePlanNotifierProvider.notifier)
          .addSimplePlan(maxDepth: 30, bottomTimeMinutes: 20);
      await tester.pumpAndSettle();

      expect(find.byType(ListTile), findsOneWidget);
      expect(
        find.text('Bottom 30.0m for 20 min, descent included'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.horizontal_rule), findsOneWidget);
      expect(subtitleAt(tester, 0), startsWith('20:00 • RT 20′'));
    });

    testWidgets('a rate-split descent with no time left to hold still '
        'reads as a descent', (tester) async {
      await tester.pumpWidget(harness());
      final container = containerOf(tester);
      final tank = container.read(divePlanNotifierProvider).tanks.first;
      container
          .read(divePlanNotifierProvider.notifier)
          .addSegment(
            PlanSegment(
              id: 'down',
              targetDepth: 30,
              durationSeconds: 60,
              tankId: tank.id,
              gasMix: tank.gasMix,
              splitAtConfiguredRate: true,
            ),
          );
      await tester.pumpAndSettle();

      expect(find.textContaining('Descent 0.0m → 30.0m'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_downward), findsOneWidget);
    });
  });

  group('rate-split legs read as they are flown (#5183)', () {
    PlanSegment split(
      ProviderContainer container,
      String id,
      double depth,
      int minutes,
    ) {
      final tank = container.read(divePlanNotifierProvider).tanks.first;
      return PlanSegment(
        id: id,
        targetDepth: depth,
        durationSeconds: minutes * 60,
        tankId: tank.id,
        gasMix: tank.gasMix,
        splitAtConfiguredRate: true,
      );
    }

    testWidgets('a descent slower than its time shows the time it takes', (
      tester,
    ) async {
      await tester.pumpWidget(harness());
      final container = containerOf(tester);
      final notifier = container.read(divePlanNotifierProvider.notifier);
      notifier.addSegment(split(container, 'down', 40, 3));
      // 40 m at 10 m/min takes 4 min, longer than the 3 min authored.
      notifier.updateRates(descent: 10);
      await tester.pumpAndSettle();

      expect(find.textContaining('Descent 0.0m → 40.0m'), findsOneWidget);
      expect(subtitleAt(tester, 0), startsWith('04:00 • RT 4′'));
    });

    testWidgets('a split descent from a level leg keeps its start depth', (
      tester,
    ) async {
      await tester.pumpWidget(harness());
      final container = containerOf(tester);
      addSegment(container, id: 'down', depth: 20, minutes: 2);
      addSegment(container, id: 'level', depth: 20, minutes: 10);
      container
          .read(divePlanNotifierProvider.notifier)
          .addSegment(split(container, 'deeper', 30, 10));
      await tester.pumpAndSettle();

      expect(find.textContaining('Descent 20.0m → 30.0m'), findsOneWidget);
      expect(find.textContaining('descent included'), findsNothing);
    });
  });

  group('CCR segments breathe diluent only (#3220)', () {
    const bailout = DiveTank(
      id: 'bo',
      name: 'Bailout 50',
      gasMix: GasMix(o2: 50),
      order: 2,
    );
    const deep = DiveTank(
      id: 'deep',
      name: 'Deep dil',
      gasMix: GasMix(o2: 10, he: 70),
      role: TankRole.diluent,
      order: 3,
    );

    testWidgets('with one diluent the editor offers no picker and names '
        'it', (tester) async {
      await tester.pumpWidget(harness());
      final container = containerOf(tester);
      final notifier = container.read(divePlanNotifierProvider.notifier);
      notifier.updateMode(PlanMode.ccr);
      notifier.addTank(bailout);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Add Segment'));
      await tester.pumpAndSettle();

      final editor = tester.widget<SegmentEditor>(find.byType(SegmentEditor));
      expect(editor.tankLocked, isTrue);
      final diluent = container
          .read(divePlanNotifierProvider)
          .tanks
          .firstWhere((t) => t.role == TankRole.diluent);
      expect(editor.availableTanks.map((t) => t.id), [diluent.id]);
      expect(find.byType(DropdownButton<String>), findsNothing);
    });

    testWidgets('with two diluents the picker offers exactly those', (
      tester,
    ) async {
      await tester.pumpWidget(harness());
      final container = containerOf(tester);
      final notifier = container.read(divePlanNotifierProvider.notifier);
      notifier.updateMode(PlanMode.ccr);
      notifier.addTank(bailout);
      notifier.addTank(deep);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Add Segment'));
      await tester.pumpAndSettle();

      final editor = tester.widget<SegmentEditor>(find.byType(SegmentEditor));
      expect(editor.tankLocked, isFalse);
      expect(
        editor.availableTanks.map((t) => t.role),
        everyElement(TankRole.diluent),
      );
      expect(editor.availableTanks, hasLength(2));
    });

    testWidgets('editing a segment overridden off the loop offers every '
        'cylinder, so saving it keeps its own (#3898)', (tester) async {
      await tester.pumpWidget(harness());
      final container = containerOf(tester);
      final notifier = container.read(divePlanNotifierProvider.notifier);
      notifier.updateMode(PlanMode.ccr);
      notifier.addTank(bailout);
      notifier.addSegment(
        PlanSegment(
          id: 'oc',
          targetDepth: 30,
          durationSeconds: 600,
          tankId: 'bo',
          gasMix: bailout.gasMix,
          diveModeOverride: PlanMode.oc,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Edit segment').first);
      await tester.pumpAndSettle();

      final editor = tester.widget<SegmentEditor>(find.byType(SegmentEditor));
      expect(editor.tankLocked, isFalse);
      expect(editor.availableTanks.map((t) => t.id), contains('bo'));
      expect(
        find.descendant(
          of: find.byType(DropdownButton<String>),
          matching: find.text('Bailout 50'),
        ),
        findsOneWidget,
      );
    });
  });

  group('RT includes the configured gas-switch stop time (#3263)', () {
    testWidgets(
      'the switching leg\'s RT is pushed out by the configured stop time, '
      'matching the computed schedule instead of just the authored '
      'durations',
      (tester) async {
        await tester.pumpWidget(harness());
        final container = containerOf(tester);
        final notifier = container.read(divePlanNotifierProvider.notifier);
        notifier.updateMode(PlanMode.ccr);
        const deep = DiveTank(
          id: 'deep',
          name: 'Deep dil',
          gasMix: GasMix(o2: 10, he: 70),
          role: TankRole.diluent,
          order: 1,
        );
        notifier.addTank(deep);
        notifier.updateGasOptions(gasSwitchStopSeconds: 300);

        final shallowDiluent = container
            .read(divePlanNotifierProvider)
            .tanks
            .firstWhere((t) => t.id != deep.id);
        addSegment(container, id: 's1', depth: 60, minutes: 5);
        addSegment(container, id: 's2', depth: 100, minutes: 10, tank: deep);
        // Confirm the fixture actually switches diluent, same as the
        // screenshot that reported this (two different tanks, both CCR
        // diluent-eligible).
        expect(shallowDiluent.id, isNot(deep.id));
        await tester.pumpAndSettle();

        // Without the fix this read '15′' -- the two authored durations
        // (5 + 10 min) with the 5-minute configured gas-switch stop time
        // silently dropped, instead of 20'.
        expect(subtitleAt(tester, 1), contains('RT 20′'));
      },
    );
  });

  testWidgets(
    'a leg under half a minute prints its minute, as the table does',
    (tester) async {
      await tester.pumpWidget(harness());
      final container = containerOf(tester);
      final tank = container.read(divePlanNotifierProvider).tanks.first;
      final notifier = container.read(divePlanNotifierProvider.notifier);
      // A 6 m reef dive: the descent takes 20 s, which the table prints at
      // RT 1, not 0.
      for (final (id, depth, seconds) in [
        ('down', 6.0, 20),
        ('reef', 6.0, 40 * 60),
      ]) {
        notifier.addSegment(
          PlanSegment(
            id: id,
            targetDepth: depth,
            durationSeconds: seconds,
            tankId: tank.id,
            gasMix: tank.gasMix,
          ),
        );
      }
      await tester.pumpAndSettle();

      expect(subtitleAt(tester, 0), contains('RT 1′'));
      expect(subtitleAt(tester, 1), contains('RT 40′'));
    },
  );

  testWidgets('RT prints to the nearest minute, as the runtime table does', (
    tester,
  ) async {
    await tester.pumpWidget(harness());
    final container = containerOf(tester);
    final tank = container.read(divePlanNotifierProvider).tanks.first;
    container
        .read(divePlanNotifierProvider.notifier)
        .addSegment(
          PlanSegment(
            id: 'odd',
            targetDepth: 10,
            durationSeconds: 10 * 60 + 13,
            tankId: tank.id,
            gasMix: tank.gasMix,
          ),
        );
    await tester.pumpAndSettle();

    // 10′13″ is printed 10 in the table (#5038), not rounded up to 11.
    expect(subtitleAt(tester, 0), contains('RT 10′'));
  });

  testWidgets('RT gives way to a short stop where the runtime table does', (
    tester,
  ) async {
    await tester.pumpWidget(harness());
    final container = containerOf(tester);
    final tank = container.read(divePlanNotifierProvider).tanks.first;
    final notifier = container.read(divePlanNotifierProvider.notifier);
    PlanSegment segment(String id, double depth, int seconds) => PlanSegment(
      id: id,
      targetDepth: depth,
      durationSeconds: seconds,
      tankId: tank.id,
      gasMix: tank.gasMix,
    );
    notifier
      ..updateGradientFactors(30, 70)
      ..addSegment(segment('down', 30, 100))
      ..addSegment(segment('bottom', 30, 20 * 60))
      // Reaches 12 m at :40, where the computed stops start.
      ..addSegment(segment('up', 12, 120));

    // A stop there of 20 s ends in the minute the last leg rounds up to
    // (#5929), so the table prints that leg a minute lower.
    var gaveWay = 0;
    for (var minutes = 14; minutes <= 30; minutes++) {
      notifier.updateSegment('bottom', segment('bottom', 30, minutes * 60));
      await tester.pumpAndSettle();
      final lines = scheduleLines(container.read(planOutcomeProvider).schedule);
      for (var i = 0; i < 3; i++) {
        final line = lines[i];
        expect(
          subtitleAt(tester, i),
          contains('RT ${line.runtimeMinutes}′'),
          reason: '$minutes min, segment $i',
        );
        if (line.runtimeMinutes <
            ScheduleLine.minutesOf(line.row.runtimeSeconds)) {
          gaveWay++;
        }
      }
    }
    expect(gaveWay, greaterThan(0));
  });

  testWidgets('RT matches the runtime table where a leg of no time follows a '
      'short one', (tester) async {
    await tester.pumpWidget(harness());
    final container = containerOf(tester);
    final tank = container.read(divePlanNotifierProvider).tanks.first;
    // At 50/80 the stop after them leaves the short leg a minute of its own.
    final notifier = container.read(divePlanNotifierProvider.notifier)
      ..updateGradientFactors(50, 80);
    // The last two legs end at the same second, 20:20.
    for (final (id, depth, seconds) in [
      ('down', 30.0, 100),
      ('bottom', 30.0, 1100),
      ('up', 27.0, 20),
      ('none', 27.0, 0),
    ]) {
      notifier.addSegment(
        PlanSegment(
          id: id,
          targetDepth: depth,
          durationSeconds: seconds,
          tankId: tank.id,
          gasMix: tank.gasMix,
        ),
      );
    }
    await tester.pumpAndSettle();

    final lines = scheduleLines(container.read(planOutcomeProvider).schedule);
    for (final (i, minutes) in [2, 20, 21, 21].indexed) {
      expect(lines[i].runtimeMinutes, minutes, reason: 'table line $i');
      expect(
        subtitleAt(tester, i),
        contains('RT $minutes′'),
        reason: 'segment $i',
      );
    }
  });

  testWidgets('RT of a plan other than the edited one advances leg by leg', (
    tester,
  ) async {
    // The runtime table belongs to the edited plan, so this one has no lines
    // to read: each leg moves the runtime on by at least a minute.
    final other = DivePlanNotifier();
    addTearDown(other.dispose);
    final tank = other.state.tanks.first;
    for (final (id, depth, seconds) in [
      ('bottom', 30.0, 1200),
      ('up', 27.0, 20),
      ('level', 27.0, 130),
    ]) {
      other.addSegment(
        PlanSegment(
          id: id,
          targetDepth: depth,
          durationSeconds: seconds,
          tankId: tank.id,
          gasMix: tank.gasMix,
        ),
      );
    }
    await tester.pumpWidget(harness(plan: other.state));
    await tester.pumpAndSettle();

    for (final (i, minutes) in [20, 21, 23].indexed) {
      expect(
        subtitleAt(tester, i),
        contains('RT $minutes′'),
        reason: 'segment $i',
      );
    }
  });

  group('subtitle', () {
    testWidgets(
      'a leg breathing a different tank is labelled as a gas switch',
      (tester) async {
        await tester.pumpWidget(harness());
        final container = containerOf(tester);
        const decoTank = DiveTank(
          id: 'deco',
          name: 'Deco',
          gasMix: GasMix(o2: 50),
        );
        container.read(divePlanNotifierProvider.notifier).addTank(decoTank);
        addSegment(container, id: 'bottom', depth: 30, minutes: 20);
        addSegment(container, id: 'stop', depth: 6, minutes: 3, tank: decoTank);
        await tester.pumpAndSettle();

        expect(subtitleAt(tester, 0), contains('Air'));
        expect(subtitleAt(tester, 0), isNot(contains('Gas switch')));
        expect(subtitleAt(tester, 1), contains('Gas switch to EAN50'));
      },
    );

    testWidgets('a leg crossing the setpoint switch says so', (tester) async {
      await tester.pumpWidget(harness());
      final container = containerOf(tester);
      container.read(divePlanNotifierProvider.notifier)
        ..updateMode(PlanMode.ccr)
        ..updateSetpoints(low: 0.7, high: 1.3, switchDepth: 10);
      addSegment(container, id: 'down', depth: 30, minutes: 2);
      addSegment(container, id: 'bottom', depth: 30, minutes: 20);
      await tester.pumpAndSettle();

      expect(subtitleAt(tester, 0), contains('Setpoint change to 1.3 bar'));
      expect(subtitleAt(tester, 1), isNot(contains('Setpoint change')));
    });

    testWidgets('two setpoint changes on one leg are both named, in order', (
      tester,
    ) async {
      // #6021 review: a 1.0 bar override ends at 6 m; the descent after it
      // takes the low setpoint at once and the high one at the 10 m switch.
      await tester.pumpWidget(harness());
      final container = containerOf(tester);
      final notifier = container.read(divePlanNotifierProvider.notifier)
        ..updateMode(PlanMode.ccr)
        ..updateSetpoints(low: 0.7, high: 1.3, switchDepth: 10);
      final tank = container.read(divePlanNotifierProvider).tanks.first;
      notifier.addSegment(
        PlanSegment(
          id: 'override',
          targetDepth: 6,
          durationSeconds: 5 * 60,
          tankId: tank.id,
          gasMix: tank.gasMix,
          setpointBar: 1.0,
        ),
      );
      addSegment(container, id: 'down', depth: 20, minutes: 2);
      await tester.pumpAndSettle();

      expect(
        subtitleAt(tester, 1),
        contains('Setpoint change to 0.7 bar • Setpoint change to 1.3 bar'),
      );
    });

    /// A CCR plan on 0.7 / 1.3 bar, switching at 10 m, with a descent to 30 m
    /// and then a leg of [minutes] at 30 m on each of [setpoints].
    void addSetpointLegs(
      ProviderContainer container,
      List<(int minutes, double? setpointBar, DiveTank? tank)> setpoints,
    ) {
      final notifier = container.read(divePlanNotifierProvider.notifier)
        ..updateMode(PlanMode.ccr)
        ..updateSetpoints(low: 0.7, high: 1.3, switchDepth: 10);
      final loopTank = container
          .read(divePlanNotifierProvider)
          .tanks
          .firstWhere((t) => t.role == TankRole.diluent);
      addSegment(container, id: 'down', depth: 30, minutes: 2, tank: loopTank);
      for (final (i, (minutes, setpointBar, tank)) in setpoints.indexed) {
        final breathed = tank ?? loopTank;
        notifier.addSegment(
          PlanSegment(
            id: 'leg$i',
            targetDepth: 30,
            durationSeconds: minutes * 60,
            tankId: breathed.id,
            gasMix: breathed.gasMix,
            setpointBar: setpointBar,
          ),
        );
      }
    }

    testWidgets('a setpoint change on a diluent switch stop is named on the '
        'segment the stop leads into', (tester) async {
      // #6021 review: the stop is a leg of its own with no row here, so its
      // change was dropped.
      await tester.pumpWidget(harness());
      final container = containerOf(tester);
      const second = DiveTank(
        id: 'dil2',
        name: 'Diluent 2',
        gasMix: GasMix(o2: 18, he: 45),
        role: TankRole.diluent,
      );
      container.read(divePlanNotifierProvider.notifier)
        ..updateMode(PlanMode.ccr)
        ..addTank(second)
        ..updateGasOptions(gasSwitchStopSeconds: 300);
      addSetpointLegs(container, [(20, null, null), (10, 1.1, second)]);
      await tester.pumpAndSettle();

      expect(subtitleAt(tester, 1), isNot(contains('Setpoint change')));
      expect(subtitleAt(tester, 2), contains('Setpoint change to 1.1 bar'));
    });

    testWidgets('a zero-minute leg names its own setpoint change', (
      tester,
    ) async {
      // #6021 review: it was named on the leg after it.
      await tester.pumpWidget(harness());
      final container = containerOf(tester);
      addSetpointLegs(container, [(0, 1.1, null), (10, null, null)]);
      await tester.pumpAndSettle();

      expect(subtitleAt(tester, 1), contains('Setpoint change to 1.1 bar'));
      expect(subtitleAt(tester, 2), contains('Setpoint change to 1.3 bar'));
      expect(subtitleAt(tester, 2), isNot(contains('1.1 bar')));
    });

    testWidgets('a zero-minute last leg names its setpoint change', (
      tester,
    ) async {
      await tester.pumpWidget(harness());
      final container = containerOf(tester);
      addSetpointLegs(container, [(20, null, null), (0, 1.1, null)]);
      await tester.pumpAndSettle();

      expect(subtitleAt(tester, 2), contains('Setpoint change to 1.1 bar'));
    });

    testWidgets(
      'a rate-split segment that holds at an ascent switch names it',
      (tester) async {
        // #5923: the change comes as the diver arrives, on the hold half the
        // engine splits off, which has no row of its own here.
        await tester.pumpWidget(harness());
        final container = containerOf(tester);
        final notifier = container.read(divePlanNotifierProvider.notifier)
          ..updateMode(PlanMode.ccr)
          ..updateSetpoints(low: 0.7, high: 1.3, switchDepth: 10)
          ..updateAscentSetpointStages(const [
            SetpointStage(depthMeters: 6, setpointBar: 1.5),
          ]);
        final tank = container
            .read(divePlanNotifierProvider)
            .tanks
            .firstWhere((t) => t.role == TankRole.diluent);
        addSegment(container, id: 'down', depth: 30, minutes: 2, tank: tank);
        addSegment(container, id: 'bottom', depth: 30, minutes: 20, tank: tank);
        notifier.addSegment(
          PlanSegment(
            id: 'stop6',
            targetDepth: 6,
            durationSeconds: 20 * 60,
            tankId: tank.id,
            gasMix: tank.gasMix,
            splitAtConfiguredRate: true,
          ),
        );
        await tester.pumpAndSettle();

        // The way up crosses the 10 m switch to the low setpoint first.
        expect(
          subtitleAt(tester, 2),
          contains('Setpoint change to 0.7 bar • Setpoint change to 1.5 bar'),
        );
        expect(subtitleAt(tester, 1), isNot(contains('Setpoint change')));
      },
    );

    testWidgets('open circuit names no setpoint', (tester) async {
      await tester.pumpWidget(harness());
      final container = containerOf(tester);
      addSegment(container, id: 'down', depth: 30, minutes: 2);
      await tester.pumpAndSettle();

      expect(find.textContaining('Setpoint change'), findsNothing);
    });

    testWidgets('staying on the same tank is not a gas switch', (tester) async {
      await tester.pumpWidget(harness());
      final container = containerOf(tester);
      addSegment(container, id: 'down', depth: 30, minutes: 2);
      addSegment(container, id: 'bottom', depth: 30, minutes: 20);
      await tester.pumpAndSettle();

      expect(find.textContaining('Gas switch'), findsNothing);
      expect(subtitleAt(tester, 1), contains('Air'));
    });
  });

  group('phase description and icon', () {
    testWidgets('ascent and deco stop legs read as such', (tester) async {
      await tester.pumpWidget(harness());
      final container = containerOf(tester);
      // Descent, bottom, ascent to 5 m, a flat 5 m stop, ascent to the
      // surface. The flat leg at 5 m is a stop because it is shallower than
      // the deepest point and nothing deeper follows it.
      addSegment(container, id: 'down', depth: 30, minutes: 2);
      addSegment(container, id: 'bottom', depth: 30, minutes: 20);
      addSegment(container, id: 'up', depth: 5, minutes: 3);
      addSegment(container, id: 'stop', depth: 5, minutes: 3);
      addSegment(container, id: 'surface', depth: 0, minutes: 1);
      await tester.pumpAndSettle();

      expect(find.text('Descent 0.0m → 30.0m'), findsOneWidget);
      expect(find.text('Bottom 30.0m for 20 min'), findsOneWidget);
      expect(find.text('Ascent 30.0m → 5.0m'), findsOneWidget);
      expect(find.text('Deco 5.0m for 3 min'), findsOneWidget);
      expect(find.text('Ascent 5.0m → 0.0m'), findsOneWidget);

      expect(find.byIcon(Icons.arrow_downward), findsOneWidget);
      expect(find.byIcon(Icons.horizontal_rule), findsOneWidget);
      expect(find.byIcon(Icons.arrow_upward), findsNWidgets(2));
      expect(find.byIcon(Icons.stop_circle), findsOneWidget);
    });

    testWidgets('a flat leg that the dive later goes deeper than is a bottom', (
      tester,
    ) async {
      await tester.pumpWidget(harness());
      final container = containerOf(tester);
      // Multi-level: 18 m, then down to 30 m. The 18 m flat leg is not a stop
      // because the profile has not begun its final ascent yet.
      addSegment(container, id: 'down1', depth: 18, minutes: 1);
      addSegment(container, id: 'level1', depth: 18, minutes: 10);
      addSegment(container, id: 'down2', depth: 30, minutes: 1);
      addSegment(container, id: 'level2', depth: 30, minutes: 10);
      await tester.pumpAndSettle();

      expect(find.text('Bottom 18.0m for 10 min'), findsOneWidget);
      expect(find.text('Bottom 30.0m for 10 min'), findsOneWidget);
      expect(find.textContaining('Deco'), findsNothing);
      expect(find.byIcon(Icons.stop_circle), findsNothing);
    });
  });
}
