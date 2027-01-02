import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/deco/deco_model.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/bailout_key_figures.dart';
import 'package:submersion/features/planner/domain/services/bailout_solver.dart';
import 'package:submersion/features/planner/domain/services/schedule_lines.dart';
import 'package:submersion/features/planner/domain/services/schedule_minutes.dart';
import 'package:submersion/features/planner/presentation/providers/plan_background_results.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_results_providers.dart';
import 'package:submersion/features/planner/presentation/widgets/bailout_schedule_section.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_results_sheet.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../helpers/mock_providers.dart';
import '../../helpers/planner_results.dart';
import '../../helpers/test_app.dart';

const _switch = Key('bailoutGfComparison');

BailoutOutcome _solve(DivePlan plan) => const BailoutSolver().solve(plan)!;

DivePlan _at100(DivePlan plan) =>
    plan.copyWith(bailoutGfLow: 100, bailoutGfHigh: 100);

PlanScheduleRow _row(
  PlanScheduleRowKind kind,
  double depth, {
  required int seconds,
  required int endsAt,
}) => PlanScheduleRow(
  kind: kind,
  depthMeters: depth,
  durationSeconds: seconds,
  runtimeSeconds: endsAt,
  gasFO2: 0.21,
  gasFHe: 0,
);

PlanStop _stop(
  double depth, {
  required int seconds,
  required int arrival,
  bool gasSwitchOnly = false,
}) => PlanStop(
  depthMeters: depth,
  durationSeconds: seconds,
  gasFO2: 0.21,
  gasFHe: 0,
  arrivalRuntimeSeconds: arrival,
  isGasSwitchOnly: gasSwitchOnly,
);

/// A loop lost at 30 min at [depth], surfacing where the last of [rows] ends.
BailoutOutcome _outcome(
  double depth, {
  required List<PlanScheduleRow> rows,
  required List<PlanStop> stops,
}) {
  final tts = rows.last.runtimeSeconds - 1800;
  final worst = BailoutPoint(
    runtimeSeconds: 1800,
    depthMeters: depth,
    ttsSeconds: tts,
    litersRequired: 100,
    schedule: DecoSchedule(stops: const [], ttsSeconds: tts),
  );
  return BailoutOutcome(
    worstCaseCnsEnd: 0,
    points: [worst],
    worstCase: worst,
    availableLiters: 2000,
    worstCaseRows: rows,
    ccrRows: const [],
    bailoutTanks: const [],
    bailoutTankUsages: const [],
    ceilingTrace: const [],
    ocStops: stops,
  );
}

Future<(ProviderContainer, CountingPlanResultRunner)> _mount(
  WidgetTester tester,
  DivePlan plan, {
  Size size = const Size(800, 2400),
  AppSettings? settings,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final runner = CountingPlanResultRunner();
  final sheet = PlanResultsSheet(controller: ScrollController());
  await tester.pumpWidget(
    testApp(
      locale: const Locale('en'),
      overrides: [
        planResultsSettleDelayProvider.overrideWithValue(Duration.zero),
        planResultRunnerProvider.overrideWithValue(runner),
        settingsProvider.overrideWith((ref) {
          final notifier = MockSettingsNotifier();
          if (settings != null) notifier.state = settings;
          return notifier;
        }),
      ],
      child: Scaffold(body: sheet),
    ),
  );
  final container = ProviderScope.containerOf(
    tester.element(find.byWidget(sheet)),
  );
  loadPlan(container, plan);
  await tester.pumpAndSettle();
  return (container, runner);
}

Future<void> _choose(WidgetTester tester, String label) async {
  final segment = find.descendant(
    of: find.byKey(_switch),
    matching: find.text(label),
  );
  await tester.ensureVisible(segment);
  await tester.tap(segment);
  await tester.pumpAndSettle();
}

void main() {
  group('BailoutKeyFigures', () {
    test('first stop, minutes to 6 m and to the surface', () {
      final outcome = _solve(ccrWithBailoutPlan());
      final figures = BailoutKeyFigures.of(outcome);
      final minutes = bailoutScheduleMinutes(outcome);
      final atSix = outcome.ocStops.firstWhere((s) => s.depthMeters <= 6);

      expect(figures.firstStopMeters, outcome.ocStops.first.depthMeters);
      expect(figures.minutesToSurface, minutes.tts);
      expect(
        figures.minutesToShallow! * 60,
        closeTo(
          atSix.arrivalRuntimeSeconds - outcome.worstCase.runtimeSeconds,
          60,
        ),
      );
      expect(figures.minutesToShallow, lessThan(figures.minutesToSurface));
    });

    test('the first stop is the one the table lists first, also when it is '
        'held only to switch gas', () {
      final outcome = _outcome(
        45,
        rows: [
          _row(PlanScheduleRowKind.level, 45, seconds: 1800, endsAt: 1800),
          _row(PlanScheduleRowKind.ascent, 21, seconds: 160, endsAt: 1960),
          _row(PlanScheduleRowKind.stop, 21, seconds: 60, endsAt: 2020),
          _row(PlanScheduleRowKind.stop, 12, seconds: 240, endsAt: 2260),
          _row(PlanScheduleRowKind.ascent, 0, seconds: 120, endsAt: 2380),
        ],
        stops: [
          _stop(21, seconds: 60, arrival: 1960, gasSwitchOnly: true),
          _stop(12, seconds: 180, arrival: 2080),
        ],
      );
      final listed = outcome.worstCaseRows.firstWhere(
        (row) => row.kind == PlanScheduleRowKind.stop,
      );
      expect(listed.depthMeters, 21);
      expect(BailoutKeyFigures.of(outcome).firstStopMeters, 21);
    });

    test('the time to 6 m is the minute its row prints', () {
      // Twenty seconds up to a stop at 6 m print as a minute in the table.
      final outcome = _outcome(
        9,
        rows: [
          _row(PlanScheduleRowKind.level, 9, seconds: 1800, endsAt: 1800),
          _row(PlanScheduleRowKind.ascent, 6, seconds: 20, endsAt: 1820),
          _row(PlanScheduleRowKind.stop, 6, seconds: 120, endsAt: 1940),
          _row(PlanScheduleRowKind.ascent, 0, seconds: 60, endsAt: 2000),
        ],
        stops: [_stop(6, seconds: 120, arrival: 1820)],
      );
      final lines = scheduleLines(outcome.worstCaseRows);
      expect(lines[1].runtimeMinutes - lines[0].runtimeMinutes, 1);
      expect(BailoutKeyFigures.of(outcome).minutesToShallow, 1);
    });

    test('6 m reached within a row counts from the row before it', () {
      // The stop at 6 m carries the twenty seconds up from 9 m.
      final outcome = _outcome(
        12,
        rows: [
          _row(PlanScheduleRowKind.level, 12, seconds: 1800, endsAt: 1800),
          _row(PlanScheduleRowKind.ascent, 9, seconds: 20, endsAt: 1820),
          _row(PlanScheduleRowKind.stop, 9, seconds: 100, endsAt: 1920),
          _row(PlanScheduleRowKind.stop, 6, seconds: 200, endsAt: 2120),
          _row(PlanScheduleRowKind.ascent, 0, seconds: 60, endsAt: 2180),
        ],
        stops: [
          _stop(9, seconds: 100, arrival: 1820),
          _stop(6, seconds: 180, arrival: 1940),
        ],
      );
      // The table leaves 9 m at minute 32, so 6 m is minute 33 at the
      // earliest.
      expect(scheduleLines(outcome.worstCaseRows)[2].runtimeMinutes, 32);
      expect(BailoutKeyFigures.of(outcome).minutesToShallow, 3);
    });

    /// From 18 m to one hold at [stop], reached 90 seconds after the loop
    /// fails and left four minutes later.
    BailoutOutcome heldAt(double stop) => _outcome(
      18,
      rows: [
        _row(PlanScheduleRowKind.level, 18, seconds: 1800, endsAt: 1800),
        _row(PlanScheduleRowKind.ascent, stop, seconds: 90, endsAt: 1890),
        _row(PlanScheduleRowKind.stop, stop, seconds: 240, endsAt: 2130),
        _row(PlanScheduleRowKind.ascent, 0, seconds: 60, endsAt: 2190),
      ],
      stops: [_stop(stop, seconds: 240, arrival: 1890)],
    );

    test('a hold just below 6 m counts towards the time to 6 m', () {
      final held = heldAt(6.1);
      expect(scheduleLines(held.worstCaseRows)[2].runtimeMinutes, 36);
      expect(
        BailoutKeyFigures.of(held).minutesToShallow,
        greaterThanOrEqualTo(6),
      );
      expect(BailoutKeyFigures.of(heldAt(6)).minutesToShallow, 2);
    });

    test('in feet the figure runs to 20 ft, where that stop is held', () {
      const feet = DepthUnit.feet;
      expect(
        DepthUnit.meters.convert(BailoutKeyFigures.shallowMetersIn(feet), feet),
        closeTo(20, 1e-9),
      );
      // 20 ft as an import, a plan write and the metric stop grid give it.
      for (final stop in [6.096, 6.1, 6.0]) {
        expect(
          BailoutKeyFigures.of(heldAt(stop), unit: feet).minutesToShallow,
          2,
          reason: '$stop m',
        );
      }
      // 21 ft is a stop of its own.
      expect(
        BailoutKeyFigures.of(heldAt(6.4), unit: feet).minutesToShallow,
        greaterThanOrEqualTo(6),
      );
    });

    test('at 100/100 every figure is shallower or shorter', () {
      final planned = BailoutKeyFigures.of(_solve(ccrWithBailoutPlan()));
      final fast = BailoutKeyFigures.of(_solve(_at100(ccrWithBailoutPlan())));
      expect(fast.firstStopMeters, lessThan(planned.firstStopMeters!));
      expect(fast.minutesToShallow, lessThan(planned.minutesToShallow!));
      expect(fast.minutesToSurface, lessThan(planned.minutesToSurface));
    });

    test('without a stop the way through 6 m still has its time', () {
      final plan = ccrWithBailoutPlan();
      final outcome = _solve(
        plan.copyWith(
          segments: [
            plan.segments.first.copyWith(targetDepth: 18, durationSeconds: 60),
            plan.segments.last.copyWith(targetDepth: 18, durationSeconds: 300),
          ],
        ),
      );
      final figures = BailoutKeyFigures.of(outcome);
      expect(outcome.ocStops, isEmpty);
      expect(figures.firstStopMeters, isNull);
      expect(
        figures.minutesToShallow,
        inInclusiveRange(1, figures.minutesToSurface),
      );
    });
  });

  testWidgets('the time to 20 ft is the one in feet', (tester) async {
    await _mount(
      tester,
      ccrWithBailoutPlan(),
      settings: const AppSettings(depthUnit: DepthUnit.feet),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(BailoutScheduleTable)),
    );
    final figures = BailoutKeyFigures.of(
      container.read(planShownBailoutProvider).value!,
      unit: DepthUnit.feet,
    );
    expect(
      find.text('To 20ft: ${figures.minutesToShallow}\u2032'),
      findsOneWidget,
    );
  });

  testWidgets('the stop table switches to 100/100 and back, and the gas check '
      'stays', (tester) async {
    final (container, runner) = await _mount(tester, ccrWithBailoutPlan());
    BailoutScheduleTable table() =>
        tester.widget(find.byType(BailoutScheduleTable));
    final planned = container.read(planShownBailoutProvider).value!;
    expect(table().rows, planned.worstCaseRows);
    // Nothing is computed before it is asked for.
    expect(runner.runsOf(computeBailout), 1);
    final required = find.textContaining('Required ');
    final before = tester.widget<Text>(required).data;

    await _choose(tester, 'GF 100/100');
    final fast = container.read(comparisonBailoutProvider)!.value!;
    expect(fast.gradientFactors, (low: 100, high: 100));
    expect(table().rows, fast.worstCaseRows);
    final figures = BailoutKeyFigures.of(fast);
    expect(
      find.text('To the surface: ${figures.minutesToSurface}\u2032'),
      findsOneWidget,
    );
    expect(
      find.text('To 6m: ${figures.minutesToShallow}\u2032'),
      findsOneWidget,
    );
    expect(find.textContaining('stay at GF 40/80'), findsOneWidget);
    expect(tester.widget<Text>(required).data, before);
    expect(container.read(planShownBailoutProvider).value!.gradientFactors, (
      low: 40,
      high: 80,
    ));

    await _choose(tester, 'GF 40/80');
    expect(table().rows, planned.worstCaseRows);
    expect(container.read(comparisonBailoutProvider), isNull);
  });

  testWidgets('follows an edit and the previewed deviation', (tester) async {
    final (container, _) = await _mount(tester, ccrWithBailoutPlan());
    await _choose(tester, 'GF 100/100');
    final before = container.read(comparisonBailoutProvider)!.value!;

    editBottomTime(container, 45 * 60);
    await tester.pumpAndSettle();
    final longer = container.read(comparisonBailoutProvider)!;
    expect(longer.status, PlanResultStatus.current);
    expect(
      longer.value!.worstCase.ttsSeconds,
      greaterThan(before.worstCase.ttsSeconds),
    );

    container.read(contingencySelectionProvider.notifier).toggleDeeper();
    await tester.pumpAndSettle();
    final deeper = container.read(comparisonBailoutProvider)!.value!;
    expect(
      deeper.worstCase.depthMeters,
      greaterThan(longer.value!.worstCase.depthMeters),
    );
  });

  testWidgets('another plan starts on its planned table', (tester) async {
    final (container, _) = await _mount(tester, ccrWithBailoutPlan());
    await _choose(tester, 'GF 100/100');
    expect(container.read(comparisonBailoutProvider), isNotNull);

    loadPlan(container, ccrWithBailoutPlan().copyWith(id: 'other'));
    await tester.pumpAndSettle();
    expect(container.read(comparisonBailoutProvider), isNull);
    expect(
      tester
          .widget<BailoutScheduleTable>(find.byType(BailoutScheduleTable))
          .rows,
      container.read(planShownBailoutProvider).value!.worstCaseRows,
    );
  });

  testWidgets('no switch when the bailout is at 100/100 already', (
    tester,
  ) async {
    final (_, runner) = await _mount(tester, _at100(ccrWithBailoutPlan()));
    expect(find.byKey(_switch), findsNothing);
    expect(find.textContaining('To the surface: '), findsOneWidget);
    expect(runner.runsOf(computeBailout), 1);
  });

  testWidgets('no switch on an open-circuit plan', (tester) async {
    await _mount(tester, ordinaryOcPlan());
    expect(find.byKey(_switch), findsNothing);
  });

  testWidgets('fits a narrow phone, and shows feet to a diver who uses them', (
    tester,
  ) async {
    await _mount(
      tester,
      ccrWithBailoutPlan(),
      size: const Size(320, 3000),
      settings: const AppSettings(depthUnit: DepthUnit.feet),
    );
    await _choose(tester, 'GF 100/100');
    expect(tester.takeException(), isNull);
    expect(find.textContaining('To 20ft: '), findsOneWidget);
  });
}
