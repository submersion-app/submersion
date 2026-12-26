import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/deco/deco_model.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/providers/source_dive_deco_provider.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_source_dive_compare_strip.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

PlanOutcome _outcome() {
  return const PlanOutcome(
    runtimeSeconds: 1800,
    maxDepth: 30,
    ndlAtBottom: -1,
    ttsAtBottom: 300,
    stops: [
      PlanStop(
        depthMeters: 6,
        durationSeconds: 240,
        gasFO2: 0.21,
        gasFHe: 0,
        arrivalRuntimeSeconds: 1500,
      ),
    ],
    // The table the figures are read from (#5038): 25 min at 30 m, the 6 m
    // stop, then the surface at 30.
    schedule: [
      PlanScheduleRow(
        kind: PlanScheduleRowKind.level,
        depthMeters: 30,
        durationSeconds: 1500,
        runtimeSeconds: 1500,
        gasFO2: 0.21,
        gasFHe: 0,
      ),
      PlanScheduleRow(
        kind: PlanScheduleRowKind.stop,
        depthMeters: 6,
        durationSeconds: 240,
        runtimeSeconds: 1740,
        gasFO2: 0.21,
        gasFHe: 0,
      ),
      PlanScheduleRow(
        kind: PlanScheduleRowKind.ascent,
        depthMeters: 0,
        durationSeconds: 60,
        runtimeSeconds: 1800,
        gasFO2: 0.21,
        gasFHe: 0,
      ),
    ],
    segmentOutcomes: [],
    tankUsages: [
      PlanTankUsage(tankId: 'back', litersUsed: 1800, percentUsed: 60),
    ],
    cnsEnd: 15,
    otuTotal: 20,
    issues: [],
    endTissue: BuhlmannState(compartments: [], gfLowCeilingAnchor: 0),
    surfacedTissue: BuhlmannState(compartments: [], gfLowCeilingAnchor: 0),
    tissueTimeline: [],
    ceilingTrace: [],
  );
}

/// Two stops with a minute of travel between them: 3′ at the stops, 4′ on
/// the table's stop lines, which carry that travel.
PlanOutcome _twoStopOutcome() {
  return const PlanOutcome(
    runtimeSeconds: 1800,
    maxDepth: 30,
    ndlAtBottom: -1,
    ttsAtBottom: 300,
    stops: [
      PlanStop(
        depthMeters: 9,
        durationSeconds: 150,
        gasFO2: 0.21,
        gasFHe: 0,
        arrivalRuntimeSeconds: 1500,
      ),
      PlanStop(
        depthMeters: 3,
        durationSeconds: 30,
        gasFO2: 0.21,
        gasFHe: 0,
        arrivalRuntimeSeconds: 1710,
      ),
    ],
    schedule: [
      PlanScheduleRow(
        kind: PlanScheduleRowKind.level,
        depthMeters: 30,
        durationSeconds: 1500,
        runtimeSeconds: 1500,
        gasFO2: 0.21,
        gasFHe: 0,
      ),
      PlanScheduleRow(
        kind: PlanScheduleRowKind.stop,
        depthMeters: 9,
        durationSeconds: 150,
        runtimeSeconds: 1650,
        gasFO2: 0.21,
        gasFHe: 0,
      ),
      PlanScheduleRow(
        kind: PlanScheduleRowKind.stop,
        depthMeters: 3,
        durationSeconds: 30,
        runtimeSeconds: 1740,
        gasFO2: 0.21,
        gasFHe: 0,
      ),
      PlanScheduleRow(
        kind: PlanScheduleRowKind.ascent,
        depthMeters: 0,
        durationSeconds: 60,
        runtimeSeconds: 1800,
        gasFO2: 0.21,
        gasFHe: 0,
      ),
    ],
    segmentOutcomes: [],
    tankUsages: [],
    cnsEnd: 15,
    otuTotal: 20,
    issues: [],
    endTissue: BuhlmannState(compartments: [], gfLowCeilingAnchor: 0),
    surfacedTissue: BuhlmannState(compartments: [], gfLowCeilingAnchor: 0),
    tissueTimeline: [],
    ceilingTrace: [],
  );
}

/// 24 m for 16 min on air: one 20 s stop at 3 m, 19:40 to 20:00.
PlanOutcome _shortStopOutcome() {
  return const PlanOutcome(
    runtimeSeconds: 1380,
    maxDepth: 24,
    ndlAtBottom: -1,
    ttsAtBottom: 340,
    stops: [
      PlanStop(
        depthMeters: 3,
        durationSeconds: 20,
        gasFO2: 0.21,
        gasFHe: 0,
        arrivalRuntimeSeconds: 1180,
      ),
    ],
    schedule: [
      PlanScheduleRow(
        kind: PlanScheduleRowKind.level,
        depthMeters: 24,
        durationSeconds: 1040,
        runtimeSeconds: 1040,
        gasFO2: 0.21,
        gasFHe: 0,
      ),
      PlanScheduleRow(
        kind: PlanScheduleRowKind.ascent,
        depthMeters: 3,
        durationSeconds: 140,
        runtimeSeconds: 1180,
        gasFO2: 0.21,
        gasFHe: 0,
      ),
      PlanScheduleRow(
        kind: PlanScheduleRowKind.stop,
        depthMeters: 3,
        durationSeconds: 20,
        runtimeSeconds: 1200,
        gasFO2: 0.21,
        gasFHe: 0,
      ),
      PlanScheduleRow(
        kind: PlanScheduleRowKind.ascent,
        depthMeters: 0,
        durationSeconds: 180,
        runtimeSeconds: 1380,
        gasFO2: 0.21,
        gasFHe: 0,
      ),
    ],
    segmentOutcomes: [],
    tankUsages: [],
    cnsEnd: 5,
    otuTotal: 5,
    issues: [],
    endTissue: BuhlmannState(compartments: [], gfLowCeilingAnchor: 0),
    surfacedTissue: BuhlmannState(compartments: [], gfLowCeilingAnchor: 0),
    tissueTimeline: [],
    ceilingTrace: [],
  );
}

void main() {
  testWidgets(
    "planned Deco is the time at the stops, as the logged dive's is",
    (tester) async {
      final dive = Dive(
        id: 'd1',
        dateTime: DateTime(2026, 1, 1),
        maxDepth: 30,
        entryTime: DateTime(2026, 1, 1, 9),
        exitTime: DateTime(2026, 1, 1, 9, 30),
      );

      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: [
            settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
            sourceDiveForPlanProvider.overrideWith((ref) async => dive),
            sourceDiveTtsSecondsProvider.overrideWith((ref) async => null),
            sourceDiveDecoSecondsProvider.overrideWith((ref) async => null),
            activePlanOutcomeProvider.overrideWithValue(_twoStopOutcome()),
          ],
          child: const PlanSourceDiveCompareStrip(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('3′'), findsOneWidget);
      expect(find.text('4′'), findsNothing);
    },
  );

  testWidgets('a planned stop of seconds reads one minute of Deco, not none', (
    tester,
  ) async {
    // #5929: a stop held only to the dive clock's next minute can be a
    // plan's whole deco.
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          sourceDiveForPlanProvider.overrideWith(
            (ref) async => Dive(id: 'd1', dateTime: DateTime(2026, 1, 1)),
          ),
          sourceDiveTtsSecondsProvider.overrideWith((ref) async => null),
          sourceDiveDecoSecondsProvider.overrideWith((ref) async => null),
          activePlanOutcomeProvider.overrideWithValue(_shortStopOutcome()),
        ],
        child: const PlanSourceDiveCompareStrip(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('0′'), findsNothing);
    expect(find.text('1′'), findsOneWidget);
  });

  testWidgets('renders nothing when the plan has no source dive', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          sourceDiveForPlanProvider.overrideWith((ref) async => null),
          sourceDiveTtsSecondsProvider.overrideWith((ref) async => null),
          sourceDiveDecoSecondsProvider.overrideWith((ref) async => null),
        ],
        child: const PlanSourceDiveCompareStrip(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(PlanSourceDiveCompareStrip), findsOneWidget);
    expect(find.byType(Card), findsNothing);
  });

  testWidgets('shows runtime/depth/gas diffs against the source dive', (
    tester,
  ) async {
    final dive = Dive(
      id: 'd1',
      dateTime: DateTime(2026, 1, 1),
      maxDepth: 28,
      entryTime: DateTime(2026, 1, 1, 9),
      exitTime: DateTime(2026, 1, 1, 9, 32),
      tanks: [
        const DiveTank(
          id: 'back',
          name: 'Primary',
          volume: 11.1,
          startPressure: 200,
          endPressure: 60,
        ),
      ],
    );

    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          sourceDiveForPlanProvider.overrideWith((ref) async => dive),
          sourceDiveTtsSecondsProvider.overrideWith((ref) async => 28 * 60),
          sourceDiveDecoSecondsProvider.overrideWith((ref) async => 22 * 60),
          activePlanOutcomeProvider.overrideWithValue(_outcome()),
        ],
        child: const PlanSourceDiveCompareStrip(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('vs. original dive'), findsOneWidget);
    expect(find.textContaining('30′'), findsOneWidget); // planned runtime
    expect(find.textContaining('32′'), findsOneWidget); // actual runtime
    expect(find.text('TTS'), findsOneWidget);
    expect(find.text('5′'), findsOneWidget); // planned TTS
    expect(find.text('28′'), findsOneWidget); // actual computer TTS
    // TTS is the whole tail to the surface; deco time is only the hanging in
    // it, so the two are separate rows rather than one standing in for the
    // other.
    expect(find.text('Deco time'), findsOneWidget);
    expect(find.text('4′'), findsOneWidget); // planned: the 240 s stop
    expect(find.text('22′'), findsOneWidget); // actual, from the profile
  });

  testWidgets(
    'an Avelo Hydrotank shows the planned gas but no actual (#4657)',
    (tester) async {
      // Its pressure rises with the water pumped in, so its drop is no gas
      // used to compare the plan with.
      final dive = Dive(
        id: 'd1',
        dateTime: DateTime(2026, 1, 1),
        maxDepth: 28,
        entryTime: DateTime(2026, 1, 1, 9),
        exitTime: DateTime(2026, 1, 1, 9, 32),
        tanks: [
          const DiveTank(
            id: 'back',
            name: 'Avelo',
            volume: 10,
            startPressure: 200,
            endPressure: 185,
            role: TankRole.hydrotank,
          ),
        ],
      );

      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: [
            settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
            sourceDiveForPlanProvider.overrideWith((ref) async => dive),
            sourceDiveTtsSecondsProvider.overrideWith((ref) async => 28 * 60),
            sourceDiveDecoSecondsProvider.overrideWith((ref) async => 22 * 60),
            activePlanOutcomeProvider.overrideWithValue(_outcome()),
          ],
          child: const PlanSourceDiveCompareStrip(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Avelo'), findsOneWidget);
      expect(find.textContaining('150'), findsNothing);
      expect(find.text('--'), findsOneWidget);
    },
  );

  // Issue #2545: computers such as the OSTC log CNS only every few samples,
  // so the last sample of the dive usually carries none. The actual CNS is
  // the last reading the computer logged.
  testWidgets('a source dive with only a bottom time has no runtime to '
      'compare', (tester) async {
    final dive = Dive(
      id: 'd1',
      dateTime: DateTime(2026, 1, 1),
      maxDepth: 28,
      bottomTime: const Duration(minutes: 41),
    );

    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          sourceDiveForPlanProvider.overrideWith((ref) async => dive),
          sourceDiveTtsSecondsProvider.overrideWith((ref) async => null),
          sourceDiveDecoSecondsProvider.overrideWith((ref) async => null),
          activePlanOutcomeProvider.overrideWithValue(_outcome()),
        ],
        child: const PlanSourceDiveCompareStrip(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('30′'), findsOneWidget); // planned runtime
    expect(find.textContaining('41′'), findsNothing);
  });

  testWidgets('shows the last computer CNS reading when the final sample '
      'has none', (tester) async {
    final dive = Dive(
      id: 'd1',
      dateTime: DateTime(2026, 1, 1),
      maxDepth: 28,
      profile: const [
        DiveProfilePoint(timestamp: 0, depth: 0, cns: 3.0),
        DiveProfilePoint(timestamp: 60, depth: 20),
        DiveProfilePoint(timestamp: 120, depth: 20, cns: 21.6),
        DiveProfilePoint(timestamp: 180, depth: 0),
      ],
    );

    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          sourceDiveForPlanProvider.overrideWith((ref) async => dive),
          sourceDiveTtsSecondsProvider.overrideWith((ref) async => null),
          sourceDiveDecoSecondsProvider.overrideWith((ref) async => null),
          diveAnalysisSeriesProvider('d1').overrideWith(
            (ref) async =>
                (points: dive.profile, sourceProfile: null, source: null),
          ),
          activePlanOutcomeProvider.overrideWithValue(_outcome()),
        ],
        child: const PlanSourceDiveCompareStrip(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('CNS'), findsOneWidget);
    expect(find.text('15%'), findsOneWidget); // planned
    expect(find.text('22%'), findsOneWidget); // actual: the last reading
  });

  testWidgets('the cylinders compare in gas order (issue #5806)', (
    tester,
  ) async {
    DiveTank used(String name, double o2, int order) => DiveTank(
      id: name,
      name: name,
      volume: 12,
      startPressure: 200,
      endPressure: 100,
      gasMix: GasMix(o2: o2),
      order: order,
    );
    final dive = Dive(
      id: 'd1',
      dateTime: DateTime.utc(2026),
      maxDepth: 28,
      tanks: [used('Rich', 50, 0), used('Lean', 21, 1)],
    );
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          sourceDiveForPlanProvider.overrideWith((ref) async => dive),
          sourceDiveTtsSecondsProvider.overrideWith((ref) async => null),
          sourceDiveDecoSecondsProvider.overrideWith((ref) async => null),
          activePlanOutcomeProvider.overrideWithValue(_outcome()),
        ],
        child: const PlanSourceDiveCompareStrip(),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester.getTopLeft(find.textContaining('Lean')).dy,
      lessThan(tester.getTopLeft(find.textContaining('Rich')).dy),
    );
  });
}
