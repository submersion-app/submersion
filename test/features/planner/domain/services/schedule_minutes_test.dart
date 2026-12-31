import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/deco/deco_model.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/bailout_solver.dart';
import 'package:submersion/features/planner/domain/services/schedule_lines.dart';
import 'package:submersion/features/planner/domain/services/schedule_minutes.dart';

PlanScheduleRow _row(
  PlanScheduleRowKind kind,
  double depth,
  int startSeconds,
  int endSeconds,
) => PlanScheduleRow(
  kind: kind,
  depthMeters: depth,
  durationSeconds: endSeconds - startSeconds,
  runtimeSeconds: endSeconds,
  gasFO2: 0.21,
  gasFHe: 0,
);

const _descent = PlanScheduleRowKind.descent;
const _level = PlanScheduleRowKind.level;
const _ascent = PlanScheduleRowKind.ascent;
const _stop = PlanScheduleRowKind.stop;

/// 40 m for 25 min on air, EAN50 for deco, as the plan engine schedules it.
final _ocRows = [
  _row(_descent, 40, 0, 133),
  _row(_level, 40, 133, 1633),
  _row(_ascent, 22, 1633, 1753),
  _row(_ascent, 12, 1753, 1820),
  _row(_stop, 12, 1820, 1993),
  _row(_stop, 6, 2053, 2293),
  _row(_stop, 3, 2353, 2833),
  _row(_ascent, 0, 2833, 3013),
];

/// The same dive on a CCR, its worst-case bailout on air.
final _bailoutRows = [
  _row(_descent, 40, 0, 133),
  _row(_level, 40, 133, 1633),
  _row(_ascent, 12, 1633, 1820),
  _row(_stop, 12, 1820, 1933),
  _row(_stop, 9, 1933, 2113),
  _row(_stop, 6, 2113, 2473),
  _row(_stop, 3, 2473, 3253),
  _row(_ascent, 0, 3253, 3433),
];

void main() {
  test('the OC example adds up', () {
    final minutes = scheduleMinutes(_ocRows, ascentStartSeconds: 1633);

    expect(minutes.runtime, 50);
    expect(minutes.tts, 23);
    expect(minutes.deco, 17);
    expect(minutes.stopMinutes, {1993: 3, 2293: 5, 2833: 9});
  });

  test('the bailout example adds up', () {
    final minutes = scheduleMinutes(_bailoutRows, ascentStartSeconds: 1633);

    expect(minutes.runtime, 57);
    expect(minutes.tts, 30);
    expect(minutes.deco, 24);
    expect(minutes.stopMinutes.values, [2, 3, 6, 13]);
  });

  test('a switch-only stop keeps its minutes but is not deco', () {
    final rows = [
      _row(_level, 40, 0, 1500),
      _row(_ascent, 21, 1500, 1620),
      _row(_stop, 21, 1620, 1680),
      _row(_stop, 6, 1680, 1980),
      _row(_ascent, 0, 1980, 2040),
    ];

    final minutes = scheduleMinutes(
      rows,
      ascentStartSeconds: 1500,
      switchOnlyStopEnds: {1680},
    );

    expect(minutes.stopMinutes[1680], 1);
    expect(minutes.deco, 5);
  });

  test('an authored stop is deco', () {
    final rows = [
      _row(_level, 30, 0, 1200),
      _row(_ascent, 6, 1200, 1440),
      _row(_stop, 6, 1440, 1620),
      _row(_ascent, 0, 1620, 1680),
    ];

    final minutes = scheduleMinutes(rows, ascentStartSeconds: 1680);

    expect(minutes.deco, 3);
    expect(minutes.tts, 0);
  });

  test('a no-deco dive has no deco', () {
    final rows = [
      _row(_descent, 20, 0, 67),
      _row(_level, 20, 67, 1267),
      _row(_ascent, 0, 1267, 1387),
    ];

    final minutes = scheduleMinutes(rows, ascentStartSeconds: 1267);

    expect(minutes.deco, 0);
    expect(minutes.stopMinutes, isEmpty);
    expect(minutes.runtime, 23);
    expect(minutes.tts, 2);
  });

  test('a stop shorter than a minute shows one', () {
    // 20′00″ to 20′20″: both ends print 20, so the table bumps the stop to 1.
    final rows = [
      _row(_level, 30, 0, 1200),
      _row(_stop, 6, 1200, 1220),
      _row(_ascent, 0, 1220, 1280),
    ];

    final minutes = scheduleMinutes(rows, ascentStartSeconds: 1200);

    expect(minutes.stopMinutes[1220], 1);
  });

  test('NDL rounds down', () {
    expect(ndlMinutes(599), 9);
    expect(ndlMinutes(60), 1);
    expect(ndlMinutes(59), 0);
    expect(ndlMinutes(-1), -1);
  });

  test("a bailout reads its minutes off its worst-case rows", () {
    // Worst case at 22'35", surface at 36'40": 14'05" to the surface, which
    // the table prints as 23 to 37, 14 minutes.
    const worst = BailoutPoint(
      runtimeSeconds: 1355,
      depthMeters: 40,
      ttsSeconds: 845,
      litersRequired: 1500,
      schedule: DecoSchedule(stops: [], ttsSeconds: 845),
    );
    final bailout = BailoutOutcome(
      worstCaseCnsEnd: 0,
      points: const [worst],
      worstCase: worst,
      availableLiters: 2000,
      worstCaseRows: [_row(_level, 40, 0, 1355), _row(_ascent, 0, 1355, 2200)],
      ccrRows: const [],
      bailoutTanks: const [],
      bailoutTankUsages: const [],
      ceilingTrace: const [],
      ocStops: const [],
    );

    final minutes = bailoutScheduleMinutes(bailout);

    expect(minutes.runtime, 37);
    expect(minutes.tts, 14);
  });

  test("a loop stop before the worst case is no bailout deco", () {
    // A multilevel loop dive holds an authored 6 m stop before the loop is
    // lost; only the open-circuit stops after the worst case are bailout
    // deco.
    const worst = BailoutPoint(
      runtimeSeconds: 1800,
      depthMeters: 30,
      ttsSeconds: 600,
      litersRequired: 1500,
      schedule: DecoSchedule(stops: [], ttsSeconds: 600),
    );
    final bailout = BailoutOutcome(
      worstCaseCnsEnd: 0,
      points: const [worst],
      worstCase: worst,
      availableLiters: 2000,
      worstCaseRows: [
        _row(_level, 30, 0, 1200),
        _row(_stop, 6, 1200, 1500),
        _row(_level, 30, 1500, 1800),
        _row(_ascent, 3, 1800, 1920),
        _row(_stop, 3, 1920, 2340),
        _row(_ascent, 0, 2340, 2400),
      ],
      ccrRows: const [],
      bailoutTanks: const [],
      bailoutTankUsages: const [],
      ceilingTrace: const [],
      ocStops: const [],
    );

    expect(bailoutScheduleMinutes(bailout).deco, 7);
  });

  test("a plan's total prints to the nearest minute, at least one", () {
    expect(printedPlanRuntimeMinutes(0), 0);
    expect(printedPlanRuntimeMinutes(20), 1);
    expect(printedPlanRuntimeMinutes(40 * 60 + 13), 40);
    expect(printedPlanRuntimeMinutes(40 * 60 + 30), 41);
  });
}
