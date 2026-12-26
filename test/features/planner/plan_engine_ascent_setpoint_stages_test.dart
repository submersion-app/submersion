import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/deco/entities/breathing_config.dart';
import 'package:submersion/core/deco/entities/setpoint_stage.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/domain/services/plan_setpoint_changes.dart';
import 'package:submersion/features/planner/domain/services/schedule_lines.dart';
import 'package:submersion/features/planner/domain/services/schedule_minutes.dart';

/// A CCR plan raises its setpoint in steps on the ascent (#5923): 1.2 bar at
/// the bottom, 1.4 bar from 21 m, 1.5 bar from 6 m.
const _diluent = GasMix(o2: 18, he: 45);
const _oxygen = GasMix(o2: 100);

const _stages = [
  SetpointStage(depthMeters: 21, setpointBar: 1.4),
  SetpointStage(depthMeters: 6, setpointBar: 1.5),
];

DiveTank _tank(String id, GasMix gas, TankRole role) =>
    DiveTank(id: id, volume: 12, startPressure: 200, gasMix: gas, role: role);

domain.DivePlan _plan({
  List<SetpointStage>? stages,
  double depth = 50,
  int minutes = 25,
  List<PlanSegment> extraSegments = const [],
}) => domain.DivePlan(
  id: 'staged',
  name: 'Staged',
  mode: domain.PlanMode.ccr,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
  problemSolvingMinutes: 0,
  setpointLow: 1.2,
  setpointHigh: 1.2,
  setpointSwitchOff: true,
  ascentSetpointStages: stages,
  tanks: [
    _tank('dil', _diluent, TankRole.diluent),
    _tank('o2', _oxygen, TankRole.oxygenSupply),
    _tank('bo', const GasMix(o2: 21), TankRole.bailout),
  ],
  segments: [
    PlanSegment.travel(
      id: 'descent',
      fromDepth: 0,
      targetDepth: depth,
      tankId: 'dil',
      gasMix: _diluent,
      order: 0,
      ratePerMinute: 18,
    ),
    PlanSegment.hold(
      id: 'bottom',
      depth: depth,
      durationMinutes: minutes,
      tankId: 'dil',
      gasMix: _diluent,
      order: 1,
    ),
    ...extraSegments,
  ],
);

double _rowPpO2At(PlanOutcome outcome, double depth) => outcome.schedule
    .firstWhere(
      (row) =>
          row.kind == PlanScheduleRowKind.stop &&
          (row.depthMeters - depth).abs() < 1e-6,
    )
    .ppO2;

/// When the computed ascent arrives at its [depth] m stop.
int _arrivalAt(PlanOutcome outcome, double depth) => outcome.stops
    .firstWhere((stop) => (stop.depthMeters - depth).abs() < 1e-6)
    .arrivalRuntimeSeconds;

void main() {
  group('PlanEngineConfig.ascentSetpointStagesFor', () {
    const settings = [SetpointStage(depthMeters: 9, setpointBar: 1.6)];
    const config = PlanEngineConfig(ccrAscentSetpointStages: settings);

    test('an unset plan follows the Settings stages', () {
      expect(config.ascentSetpointStagesFor(_plan()), settings);
    });

    test('the plan\'s own stages win, sorted deepest first', () {
      final plan = _plan(stages: _stages.reversed.toList());
      expect(config.ascentSetpointStagesFor(plan), _stages);
    });

    test('an empty plan list turns the Settings stages off', () {
      expect(config.ascentSetpointStagesFor(_plan(stages: const [])), isEmpty);
    });

    test('resolvedFor keeps the Settings stages', () {
      expect(config.resolvedFor(_plan()).ccrAscentSetpointStages, settings);
    });
  });

  group('setpointAt', () {
    const config = PlanEngineConfig();

    test('applies the stages on the final ascent only', () {
      final plan = _plan(stages: _stages);
      expect(setpointAt(plan, 15, config: config), 1.2);
      expect(setpointAt(plan, 15, config: config, onFinalAscent: true), 1.4);
      expect(setpointAt(plan, 3, config: config, onFinalAscent: true), 1.5);
      expect(setpointAt(plan, 30, config: config, onFinalAscent: true), 1.2);
    });

    test('a per-segment setpoint still wins', () {
      final plan = _plan(stages: _stages);
      final segment = plan.segments.last.copyWith(setpointBar: 1.0);
      expect(
        setpointAt(
          plan,
          3,
          config: config,
          segment: segment,
          onFinalAscent: true,
        ),
        1.0,
      );
    });
  });

  group('breathingFor', () {
    const config = PlanEngineConfig();
    const rich = GasMix(o2: 40, he: 20);
    final plan = _plan(
      stages: const [SetpointStage(depthMeters: 40, setpointBar: 0.7)],
    );

    test('a stage gives no less than the diluent alone', () {
      final loop = breathingFor(
        plan,
        rich,
        30,
        config: config,
        onFinalAscent: true,
      ).inspiredAt(4);
      final diluent = const OpenCircuit(fO2: 0.4, fHe: 0.2).inspiredAt(4);
      expect(loop.pO2, closeTo(diluent.pO2, 1e-12));
      expect(loop.pN2, closeTo(diluent.pN2, 1e-12));
      expect(loop.pHe, closeTo(diluent.pHe, 1e-12));
    });

    test('a setpoint that is no stage is read as set', () {
      final low = plan.copyWith(setpointLow: 0.7, setpointHigh: 0.7);
      expect(
        breathingFor(low, rich, 30, config: config).inspiredAt(4).pO2,
        0.7,
      );
      final segment = plan.segments.last.copyWith(setpointBar: 0.8);
      expect(
        breathingFor(
          plan,
          rich,
          30,
          config: config,
          segment: segment,
          onFinalAscent: true,
        ).inspiredAt(4).pO2,
        0.8,
      );
    });
  });

  group('PlanEngine', () {
    test('no stages computes exactly as before', () {
      final none = const PlanEngine().compute(_plan());
      final off = const PlanEngine().compute(_plan(stages: const []));
      expect(off.runtimeSeconds, none.runtimeSeconds);
      expect(off.cnsEnd, closeTo(none.cnsEnd, 1e-12));
      expect(off.otuTotal, closeTo(none.otuTotal, 1e-12));
    });

    test('the stops breathe the staged setpoints', () {
      final staged = const PlanEngine().compute(_plan(stages: _stages));
      // The first stop is 18 m: the diver raises to 1.4 bar on the way up
      // through 21 m, which needs no stop of its own.
      expect(staged.stops.first.depthMeters, 18);
      expect(_rowPpO2At(staged, 18), closeTo(1.4, 1e-9));
      expect(_rowPpO2At(staged, 9), closeTo(1.4, 1e-9));
      expect(_rowPpO2At(staged, 6), closeTo(1.5, 1e-9));
    });

    test('raising the setpoint shortens the deco and adds O2 exposure', () {
      final flat = const PlanEngine().compute(_plan());
      final staged = const PlanEngine().compute(_plan(stages: _stages));
      expect(staged.runtimeSeconds, lessThan(flat.runtimeSeconds));
      expect(staged.otuTotal, greaterThan(flat.otuTotal - 1e-9));
      expect(
        staged.cnsEnd / staged.runtimeSeconds,
        greaterThan(flat.cnsEnd / flat.runtimeSeconds),
      );
    });

    test('the Settings stages apply to a plan that sets none', () {
      final viaSettings = const PlanEngine(
        config: PlanEngineConfig(ccrAscentSetpointStages: _stages),
      ).compute(_plan());
      final viaPlan = const PlanEngine().compute(_plan(stages: _stages));
      expect(viaSettings.runtimeSeconds, viaPlan.runtimeSeconds);
      expect(viaSettings.cnsEnd, closeTo(viaPlan.cnsEnd, 1e-9));
    });

    test('the table marks the setpoint changes', () {
      final staged = const PlanEngine().compute(_plan(stages: _stages));
      final changes = [
        for (final row in staged.schedule)
          if (row.setpointChange) (row.kind, row.depthMeters),
      ];
      // The 20 s from 21 m to 18 m share the travel's line, so the change
      // to 1.4 bar is that line's.
      expect(changes, [
        (PlanScheduleRowKind.ascent, 18.0),
        (PlanScheduleRowKind.stop, 6.0),
      ]);
    });

    test('a line is marked wherever the loop changes setpoint on it', () {
      // The plain low/high switch on a no-stop dive: up to 1.3 bar on the
      // one descent line, down to 0.7 bar on the one ascent line.
      final outcome = const PlanEngine().compute(
        _plan(depth: 18, minutes: 10).copyWith(
          setpointLow: 0.7,
          setpointHigh: 1.3,
          setpointSwitchOff: false,
          setpointSwitchDepth: 10,
        ),
      );
      expect(outcome.stops, isEmpty);
      expect(
        [for (final row in outcome.schedule) (row.kind, row.setpointChange)],
        [
          (PlanScheduleRowKind.descent, true),
          (PlanScheduleRowKind.level, false),
          (PlanScheduleRowKind.ascent, true),
        ],
      );
    });

    test('a change just below the first stop takes no minute from it', () {
      // The plain low/high switch, no stages: the loop drops to 0.7 bar at
      // 10 m, 7 s short of the 9 m stop. A line prints at least a minute, so
      // one for those 7 s would leave the 2 min stop 1 min.
      final outcome = const PlanEngine().compute(
        _plan(depth: 30, minutes: 40).copyWith(
          setpointLow: 0.7,
          setpointHigh: 1.3,
          setpointSwitchOff: false,
          gfLow: 40,
          gfHigh: 80,
        ),
      );
      final ascent = scheduleLines(outcome.schedule).skip(2).take(2).toList();
      expect(
        [for (final line in ascent) (line.row.kind, line.row.depthMeters)],
        [(PlanScheduleRowKind.ascent, 9.0), (PlanScheduleRowKind.stop, 9.0)],
      );
      expect(ascent.first.row.ppO2, closeTo(1.3, 1e-9));
      expect(ascent.first.row.setpointChange, isTrue);
      expect(ascent.last.row.setpointChange, isFalse);
      expect(ascent.last.row.durationSeconds, 120);
      expect(ascent.last.durationMinutes, 2);
    });

    test('the travel to the first stop splits where each part is a minute', () {
      final outcome = const PlanEngine().compute(
        _plan(stages: const [SetpointStage(depthMeters: 36, setpointBar: 1.4)]),
      );
      final travel = outcome.schedule
          .where((row) => row.kind == PlanScheduleRowKind.ascent)
          .take(2)
          .toList();
      expect([for (final row in travel) row.depthMeters], [36.0, 18.0]);
      expect(travel.first.durationSeconds, greaterThanOrEqualTo(60));
      expect(travel.last.durationSeconds, greaterThanOrEqualTo(60));
      expect(travel.last.setpointChange, isTrue);
      expect(travel.last.ppO2, closeTo(1.4, 1e-9));
    });

    test('a split takes no minute from the first stop when the printed clock '
        'runs ahead', () {
      // Four legs of 3 s print a minute each, so the printed runtime is ahead
      // of the dive when the ascent starts: a second line for the travel
      // would push it a minute further, out of the first stop.
      PlanSegment bob(String id, double from, double to, int order) =>
          PlanSegment.travel(
            id: id,
            fromDepth: from,
            targetDepth: to,
            tankId: 'dil',
            gasMix: _diluent,
            order: order,
            ratePerMinute: 18,
          );
      final outcome = const PlanEngine().compute(
        _plan(
          stages: const [SetpointStage(depthMeters: 36, setpointBar: 1.4)],
          extraSegments: [
            bob('up1', 50, 49, 2),
            bob('down1', 49, 50, 3),
            bob('up2', 50, 49, 4),
            bob('down2', 49, 50, 5),
          ],
        ),
      );
      final lines = scheduleLines(outcome.schedule);
      final stop = lines.indexWhere(
        (line) => line.row.kind == PlanScheduleRowKind.stop,
      );
      final arrival = outcome.stops.first.arrivalRuntimeSeconds;
      final bottomEnd = lines[5].row.runtimeSeconds;
      expect(
        lines[stop - 1].runtimeMinutes,
        printedRuntimeMinutes(
          previousMinutes: lines[5].runtimeMinutes,
          runtimeSeconds: arrival,
          durationSeconds: arrival - bottomEnd,
        ),
      );
      // The change the travel line no longer names on a line of its own.
      expect(lines[stop - 1].row.setpointChange, isTrue);
    });

    test('a line carries the highest ppO2 on it as well as its own', () {
      // 21 m is 3 m short of the 18 m stop, so the travel stays one line,
      // read at 50 m on 1.2 bar.
      final travel = const PlanEngine()
          .compute(_plan(stages: _stages))
          .schedule
          .firstWhere((row) => row.kind == PlanScheduleRowKind.ascent);
      expect(travel.depthMeters, 18);
      expect(travel.ppO2, closeTo(1.2, 1e-9));
      expect(travel.peakPpO2, closeTo(1.4, 1e-9));
    });

    test('a stop\'s highest ppO2 covers the travel folded into it', () {
      // 1.6 bar from 7.5 m, which the loop no longer holds at 6 m.
      final stop = const PlanEngine()
          .compute(
            _plan(
              stages: const [SetpointStage(depthMeters: 7.5, setpointBar: 1.6)],
            ),
          )
          .schedule
          .firstWhere(
            (row) =>
                row.kind == PlanScheduleRowKind.stop && row.depthMeters == 6,
          );
      expect(stop.ppO2, lessThan(1.58));
      expect(stop.peakPpO2, closeTo(1.6, 1e-9));
    });

    test('an authored ascent line carries the highest ppO2 on it', () {
      final outcome = const PlanEngine().compute(
        _plan(
          stages: const [
            SetpointStage(depthMeters: 40, setpointBar: 1.4),
            SetpointStage(depthMeters: 25, setpointBar: 1.0),
          ],
          extraSegments: [
            PlanSegment.travel(
              id: 'up',
              fromDepth: 50,
              targetDepth: 18,
              tankId: 'dil',
              gasMix: _diluent,
              order: 2,
              ratePerMinute: 9,
            ),
          ],
        ),
      );
      expect(outcome.schedule[2].ppO2, closeTo(1.0, 1e-9));
      expect(outcome.schedule[2].peakPpO2, closeTo(1.4, 1e-9));
    });

    test('each stage the ascent passes is a recorded setpoint change', () {
      // The chart flags and the table marks read these (#6017).
      final outcome = const PlanEngine().compute(_plan(stages: _stages));
      expect(
        outcome.setpointChanges.map((c) => (c.depthMeters, c.setpointBar)),
        [(21.0, 1.4), (6.0, 1.5)],
      );
      final marked = setpointChangesByRow(
        outcome.schedule,
        outcome.setpointChanges,
      );
      expect(marked.values, [1.4, 1.5]);
      final last = outcome.schedule[marked.keys.last];
      expect((last.kind, last.depthMeters), (PlanScheduleRowKind.stop, 6.0));
    });

    test('a split ascent is marked on the line that starts at the change', () {
      // Whatever whole second the split rounds to: at 3 to 18 m/min the 6 m
      // crossing falls before, on and after it. A rate too fast for two
      // lines within the leg's own minutes keeps it one, which is marked.
      var split = 0;
      for (var rate = 3.0; rate <= 18; rate += 0.7) {
        final outcome = PlanEngine(config: PlanEngineConfig(ascentRate: rate))
            .compute(
              _plan(
                depth: 15,
                minutes: 10,
                stages: const [SetpointStage(depthMeters: 6, setpointBar: 1.5)],
              ),
            );
        final marked = setpointChangesByRow(
          outcome.schedule,
          outcome.setpointChanges,
        );
        expect(marked.values, [1.5], reason: '$rate m/min');
        final row = outcome.schedule[marked.keys.single];
        expect(row.depthMeters, 0, reason: '$rate m/min');
        final ascent = outcome.schedule.where(
          (row) => row.kind == PlanScheduleRowKind.ascent,
        );
        if (ascent.length == 1) continue;
        split++;
        expect(row.ppO2, closeTo(1.5, 1e-9), reason: '$rate m/min');
      }
      expect(split, greaterThan(5));
    });

    test('switches on the way up add no minute to the printed runtime', () {
      // Four stretches of 60, 20, 20 and 20 s: a line each would print 16
      // min for a dive of 14.
      final outcome = const PlanEngine().compute(
        _plan(
          depth: 18,
          minutes: 10,
          stages: const [
            SetpointStage(depthMeters: 9, setpointBar: 1.3),
            SetpointStage(depthMeters: 6, setpointBar: 1.4),
            SetpointStage(depthMeters: 3, setpointBar: 1.2),
          ],
        ),
      );
      final unstaged = const PlanEngine().compute(
        _plan(depth: 18, minutes: 10),
      );
      expect(outcome.stops, isEmpty);
      expect(outcome.runtimeSeconds, unstaged.runtimeSeconds);
      final printed = planScheduleMinutes(outcome);
      expect(printed.runtime, planScheduleMinutes(unstaged).runtime);
      expect(printed.tts, planScheduleMinutes(unstaged).tts);
      expect(
        [
          for (final row in outcome.schedule)
            if (row.kind == PlanScheduleRowKind.ascent) row.depthMeters,
        ],
        [9.0, 0.0],
      );
    });

    test('an authored leg ending on a stage reads the setpoint it was on', () {
      PlanSegment up(String id, double from, double to, int order) =>
          PlanSegment.travel(
            id: id,
            fromDepth: from,
            targetDepth: to,
            tankId: 'dil',
            gasMix: _diluent,
            order: order,
            ratePerMinute: 9,
          );
      final outcome = const PlanEngine().compute(
        _plan(
          stages: _stages,
          extraSegments: [up('to21', 50, 21, 2), up('to6', 21, 6, 3)],
        ),
      );
      final rows = outcome.schedule.skip(2).take(2).toList();
      expect(rows.first.ppO2, closeTo(1.2, 1e-9));
      expect(rows.first.setpointChange, isFalse);
      expect(rows.last.ppO2, closeTo(1.4, 1e-9));
      expect(rows.last.setpointChange, isTrue);
      final marked = setpointChangesByRow(
        outcome.schedule,
        outcome.setpointChanges,
      );
      expect(marked[2], isNull);
      expect(marked[3], 1.4);
    });

    test('one setpoint for the whole dive keeps a no-stop ascent one line', () {
      final outcome = const PlanEngine().compute(
        _plan(depth: 15, minutes: 10).copyWith(setpointSwitchOff: false),
      );
      expect(outcome.stops, isEmpty);
      expect(
        [
          for (final row in outcome.schedule)
            if (row.kind == PlanScheduleRowKind.ascent) row.depthMeters,
        ],
        [0.0],
      );
    });

    test('a no-stop ascent shows the switch it passes', () {
      final outcome = const PlanEngine().compute(
        _plan(
          depth: 15,
          minutes: 10,
          stages: const [SetpointStage(depthMeters: 6, setpointBar: 1.5)],
        ),
      );
      expect(outcome.stops, isEmpty);
      final ascent = outcome.schedule
          .where((row) => row.kind == PlanScheduleRowKind.ascent)
          .toList();
      expect([for (final row in ascent) row.depthMeters], [6.0, 0.0]);
      expect(ascent.first.ppO2, closeTo(1.2, 1e-9));
      expect(ascent.last.setpointChange, isTrue);
      expect(ascent.last.ppO2, closeTo(1.5, 1e-9));
      // Split, not stretched: the two lines take the leg's own time.
      expect(ascent.last.runtimeSeconds, outcome.runtimeSeconds);
    });

    test('a stage shallower than the last stop shows on the surfacing', () {
      final staged = _plan(
        stages: const [
          ..._stages,
          SetpointStage(depthMeters: 2, setpointBar: 1.0),
        ],
      );
      final outcome = const PlanEngine().compute(staged);
      expect(outcome.stops.last.depthMeters, 3);
      final surfacing = outcome.schedule.reversed
          .takeWhile((row) => row.kind == PlanScheduleRowKind.ascent)
          .toList()
          .reversed
          .toList();
      expect([for (final row in surfacing) row.depthMeters], [2.0, 0.0]);
      expect(surfacing.last.setpointChange, isTrue);
      expect(surfacing.last.ppO2, closeTo(1.0, 1e-9));
      // The slow final leg has a minute for each line, so neither is extra.
      expect(
        planScheduleMinutes(outcome).runtime,
        planScheduleMinutes(
          const PlanEngine().compute(
            staged.copyWith(ascentSetpointStages: _stages),
          ),
        ).runtime,
      );
    });

    test('an authored ascent leg takes the stages as well', () {
      final authored = _plan(
        stages: _stages,
        extraSegments: [
          PlanSegment.travel(
            id: 'up',
            fromDepth: 50,
            targetDepth: 18,
            tankId: 'dil',
            gasMix: _diluent,
            order: 2,
            ratePerMinute: 9,
          ),
        ],
      );
      final staged = const PlanEngine().compute(authored);
      final flat = const PlanEngine().compute(
        authored.copyWith(ascentSetpointStages: const []),
      );
      final upStaged = staged.segmentOutcomes.firstWhere(
        (s) => s.segmentId == 'up',
      );
      final upFlat = flat.segmentOutcomes.firstWhere(
        (s) => s.segmentId == 'up',
      );
      expect(upStaged.maxPpO2, closeTo(1.4, 1e-9));
      expect(upFlat.maxPpO2, closeTo(1.2, 1e-9));
      expect(upStaged.cns, greaterThan(upFlat.cns));
    });
  });

  group('unreachable stages', () {
    PlanSegment up(
      String id,
      double from,
      double to,
      int order, {
      double? sp,
    }) => PlanSegment.travel(
      id: id,
      fromDepth: from,
      targetDepth: to,
      tankId: 'dil',
      gasMix: _diluent,
      order: order,
      ratePerMinute: 9,
      setpointBar: sp,
    );

    test('warn of a setpoint the loop cannot reach at its depth', () {
      final outcome = const PlanEngine().compute(
        _plan(stages: const [SetpointStage(depthMeters: 3, setpointBar: 1.5)]),
      );
      final issue = outcome.issues.singleWhere(
        (i) => i.type == PlanIssueType.setpointStageUnreachable,
      );
      expect(issue.severity, PlanIssueSeverity.warning);
      expect(issue.atDepth, 3);
      expect(issue.value, 1.5);
      expect(issue.threshold, lessThan(1.5));
      expect(issue.atRuntime, _arrivalAt(outcome, 3));
    });

    test('warn of a setpoint below the diluent there', () {
      final outcome = const PlanEngine().compute(
        _plan(stages: const [SetpointStage(depthMeters: 40, setpointBar: 0.7)]),
      );
      final issue = outcome.issues.singleWhere(
        (i) => i.type == PlanIssueType.setpointStageUnreachable,
      );
      expect(issue.value, 0.7);
      // The diluent's own 18% at 40 m: 0.18 x 5 bar.
      expect(issue.threshold, greaterThan(0.7));
      // The ascent leaving 40 m breathes what the warning says it does.
      final row = outcome.schedule.firstWhere(
        (row) => row.kind == PlanScheduleRowKind.ascent && row.depthMeters < 40,
      );
      expect(row.ppO2, closeTo(issue.threshold!, 1e-9));
    });

    test('stay quiet for stages held down to the last stop', () {
      final outcome = const PlanEngine().compute(
        _plan(stages: _stages).copyWith(lastStopDepth: 6),
      );
      expect(
        outcome.issues.map((i) => i.type),
        isNot(contains(PlanIssueType.setpointStageUnreachable)),
      );
    });

    test('note a stage the loop cannot hold at the last stop', () {
      // 1.5 bar from 6 m is held at 6 m, but the 3 m stop gives at most
      // 1.3 bar less water vapour.
      final outcome = const PlanEngine().compute(_plan(stages: _stages));
      final issue = outcome.issues.singleWhere(
        (i) => i.type == PlanIssueType.setpointStageUnreachable,
      );
      expect(issue.severity, PlanIssueSeverity.info);
      expect(issue.atDepth, 3);
      expect(issue.value, 1.5);
      expect(issue.threshold, closeTo(1.24, 0.01));
      expect(issue.atRuntime, _arrivalAt(outcome, 3));
    });

    test('note, not warn of, a stage held deeper on authored stops', () {
      // 1.3 bar from 12 m is held at 12, 9 and 6 m; only the 3 m stop gives
      // less. Typed in or computed, it is the same dive and the same note.
      const from12 = [SetpointStage(depthMeters: 12, setpointBar: 1.3)];
      PlanSegment stop(double depth, int order) => PlanSegment.hold(
        id: 'stop$order',
        depth: depth,
        durationMinutes: 10,
        tankId: 'dil',
        gasMix: _diluent,
        order: order,
      );
      PlanIssue noteOf(PlanOutcome outcome) => outcome.issues.singleWhere(
        (i) => i.type == PlanIssueType.setpointStageUnreachable,
      );
      final authored = const PlanEngine().compute(
        _plan(
          stages: from12,
          extraSegments: [
            up('to12', 50, 12, 2),
            stop(12, 3),
            up('to9', 12, 9, 4),
            stop(9, 5),
            up('to6', 9, 6, 6),
            stop(6, 7),
            up('to3', 6, 3, 8),
            stop(3, 9),
          ],
        ),
      );
      final note = noteOf(authored);
      expect(note.severity, PlanIssueSeverity.info);
      expect(note.atDepth, 3);
      expect(note.threshold, closeTo(1.24, 0.01));
      // The 3 m stop is the last authored line of ten.
      expect(note.atRuntime, authored.schedule[9].startRuntimeSeconds);

      final computed = noteOf(
        const PlanEngine().compute(_plan(stages: from12)),
      );
      expect(computed.severity, note.severity);
      expect(computed.atDepth, note.atDepth);
      expect(computed.threshold, note.threshold);
    });

    test('warn when a richer diluent breaks a stage held deeper', () {
      // 1.3 bar from 40 m is above the 18% alone there, but not above the
      // 40% breathed from 30 m (0.40 x about 4 bar).
      const rich = GasMix(o2: 40);
      final base = _plan(
        stages: const [SetpointStage(depthMeters: 40, setpointBar: 1.3)],
        extraSegments: [
          up('to30', 50, 30, 2),
          PlanSegment.travel(
            id: 'up-rich',
            fromDepth: 30,
            targetDepth: 9,
            tankId: 'rich',
            gasMix: rich,
            order: 3,
            ratePerMinute: 9,
          ),
        ],
      );
      final outcome = const PlanEngine().compute(
        base.copyWith(
          tanks: [...base.tanks, _tank('rich', rich, TankRole.diluent)],
        ),
      );
      final issue = outcome.issues.singleWhere(
        (i) => i.type == PlanIssueType.setpointStageUnreachable,
      );
      expect(issue.severity, PlanIssueSeverity.warning);
      expect(issue.atDepth, 30);
      expect(issue.threshold, closeTo(1.61, 0.03));
    });

    test('check a stage deeper than the dive where the ascent starts', () {
      // 0.5 bar from 90 m holds for the whole ascent from 50 m, where the
      // diluent alone gives 0.18 x 6 bar.
      final outcome = const PlanEngine().compute(
        _plan(stages: const [SetpointStage(depthMeters: 90, setpointBar: 0.5)]),
      );
      final issue = outcome.issues.singleWhere(
        (i) => i.type == PlanIssueType.setpointStageUnreachable,
      );
      expect(issue.atDepth, 50);
      expect(issue.value, 0.5);
      expect(issue.threshold, closeTo(1.08, 0.02));
      // As the diver leaves the bottom.
      expect(issue.atRuntime, outcome.schedule[1].runtimeSeconds);
    });

    test('check an authored leg with the diluent it breathes', () {
      // 30% diluent from 50 to 30 m, then back on the 18%: 1.3 bar from
      // 45 m is below the 30% alone there (0.30 x about 5.6 bar), which the
      // 18% the computed ascent breathes would not show.
      const rich = GasMix(o2: 30, he: 30);
      final base = _plan(
        stages: const [SetpointStage(depthMeters: 45, setpointBar: 1.3)],
        extraSegments: [
          PlanSegment.travel(
            id: 'up-rich',
            fromDepth: 50,
            targetDepth: 30,
            tankId: 'rich',
            gasMix: rich,
            order: 2,
            ratePerMinute: 9,
          ),
          PlanSegment.travel(
            id: 'up',
            fromDepth: 30,
            targetDepth: 21,
            tankId: 'dil',
            gasMix: _diluent,
            order: 3,
            ratePerMinute: 9,
          ),
        ],
      );
      final outcome = const PlanEngine().compute(
        base.copyWith(
          tanks: [...base.tanks, _tank('rich', rich, TankRole.diluent)],
        ),
      );
      final issue = outcome.issues.singleWhere(
        (i) => i.type == PlanIssueType.setpointStageUnreachable,
      );
      expect(issue.severity, PlanIssueSeverity.warning);
      expect(issue.atDepth, 45);
      expect(issue.value, 1.3);
      expect(issue.threshold, closeTo(1.66, 0.03));
      // 45 m is 5 of the leg's 20 m, a quarter of its time.
      final leg = outcome.schedule[2];
      expect(
        issue.atRuntime,
        closeTo(leg.startRuntimeSeconds + leg.durationSeconds / 4, 1),
      );
      // Which is over the deco limit, although the setpoint is not.
      final critical = outcome.issues.singleWhere(
        (i) => i.type == PlanIssueType.ppO2Critical,
      );
      expect(critical.segmentId, 'up-rich');
      expect(critical.atDepth, 45);
      expect(critical.value, closeTo(issue.threshold!, 1e-9));
    });

    PlanSegment stop6(int order, {double? sp}) => PlanSegment.hold(
      id: 'stop6',
      depth: 6,
      durationMinutes: 20,
      tankId: 'dil',
      gasMix: _diluent,
      order: order,
      setpointBar: sp,
    );
    const from6 = [SetpointStage(depthMeters: 6, setpointBar: 1.6)];

    test('warn at an authored stop held at the stage\'s own depth', () {
      // Only the stop breathes the stage: the way up from it holds 1.2 bar.
      final outcome = const PlanEngine().compute(
        _plan(
          stages: from6,
          extraSegments: [
            up('to6', 50, 6, 2),
            stop6(3),
            up('out', 6, 0, 4, sp: 1.2),
          ],
        ),
      );
      final issue = outcome.issues.singleWhere(
        (i) => i.type == PlanIssueType.setpointStageUnreachable,
      );
      expect(issue.severity, PlanIssueSeverity.warning);
      expect(issue.atDepth, 6);
      expect(issue.value, 1.6);
      expect(issue.threshold, closeTo(1.54, 0.02));
    });

    test('skip a leg that only ends at the stage', () {
      final outcome = const PlanEngine().compute(
        _plan(
          stages: from6,
          extraSegments: [
            up('to6', 50, 6, 2),
            stop6(3, sp: 1.2),
            up('out', 6, 0, 4, sp: 1.2),
          ],
        ),
      );
      expect(
        outcome.issues.map((i) => i.type),
        isNot(contains(PlanIssueType.setpointStageUnreachable)),
      );
    });

    test('skip an authored leg whose own setpoint wins over the stage', () {
      // 0.7 bar from 40 m is below the diluent there, but the leg through
      // 40 m holds its own 1.2 bar; from 21 m up the diluent gives less
      // than 0.7 bar.
      final outcome = const PlanEngine().compute(
        _plan(
          stages: const [SetpointStage(depthMeters: 40, setpointBar: 0.7)],
          extraSegments: [
            PlanSegment.travel(
              id: 'up',
              fromDepth: 50,
              targetDepth: 21,
              tankId: 'dil',
              gasMix: _diluent,
              order: 2,
              ratePerMinute: 9,
              setpointBar: 1.2,
            ),
          ],
        ),
      );
      expect(
        outcome.issues.map((i) => i.type),
        isNot(contains(PlanIssueType.setpointStageUnreachable)),
      );
    });

    test('ignore a stage a shallower one overrides on the whole ascent', () {
      final outcome = const PlanEngine().compute(
        _plan(
          stages: const [
            SetpointStage(depthMeters: 90, setpointBar: 0.5),
            SetpointStage(depthMeters: 60, setpointBar: 1.2),
          ],
        ),
      );
      expect(
        outcome.issues.map((i) => i.type),
        isNot(contains(PlanIssueType.setpointStageUnreachable)),
      );
    });
  });

  group('ppO2 limits', () {
    test('a staged setpoint above the deco limit is critical', () {
      final outcome = const PlanEngine(
        config: PlanEngineConfig(ppO2Deco: 1.45),
      ).compute(_plan(stages: _stages));
      final issue = outcome.issues.singleWhere(
        (i) => i.type == PlanIssueType.ppO2Critical,
      );
      expect(issue.severity, PlanIssueSeverity.critical);
      expect(issue.atDepth, 6);
      expect(issue.value, closeTo(1.5, 1e-9));
      expect(issue.threshold, 1.45);
      expect(issue.atRuntime, _arrivalAt(outcome, 6));
    });

    test('a stage a hair off the stop is timed from the stop\'s start', () {
      // Settings keep a depth to the millimeter, so a switch set at a stop
      // in feet can sit just above it and still applies there.
      final outcome = const PlanEngine(config: PlanEngineConfig(ppO2Deco: 1.45))
          .compute(
            _plan(
              stages: const [
                SetpointStage(depthMeters: 5.9996, setpointBar: 1.5),
              ],
            ),
          );
      final issue = outcome.issues.singleWhere(
        (i) => i.type == PlanIssueType.ppO2Critical,
      );
      expect(issue.atRuntime, _arrivalAt(outcome, 6));
    });

    test('a staged setpoint within the deco limit raises nothing', () {
      final outcome = const PlanEngine().compute(_plan(stages: _stages));
      expect(
        outcome.issues.map((i) => i.type),
        isNot(
          anyOf(
            contains(PlanIssueType.ppO2Critical),
            contains(PlanIssueType.ppO2High),
          ),
        ),
      );
    });

    test('an authored stop on a raised setpoint is held to the deco limit', () {
      final authored = _plan(
        stages: _stages,
        extraSegments: [
          PlanSegment.travel(
            id: 'up',
            fromDepth: 50,
            targetDepth: 6,
            tankId: 'dil',
            gasMix: _diluent,
            order: 2,
            ratePerMinute: 9,
          ),
          PlanSegment.hold(
            id: 'stop6',
            depth: 6,
            durationMinutes: 10,
            tankId: 'dil',
            gasMix: _diluent,
            order: 3,
          ),
        ],
      );
      // 1.5 bar is over the 1.4 bar working limit, within the 1.6 deco one.
      final outcome = const PlanEngine().compute(authored);
      expect(
        outcome.issues.map((i) => i.type),
        isNot(
          anyOf(
            contains(PlanIssueType.ppO2High),
            contains(PlanIssueType.ppO2Critical),
          ),
        ),
      );
    });

    test('a shallower level without stages keeps the working limit', () {
      // 30 m is still working depth, and 1.55 bar the leg's own setpoint.
      final levels = _plan(
        extraSegments: [
          PlanSegment.travel(
            id: 'up',
            fromDepth: 50,
            targetDepth: 30,
            tankId: 'dil',
            gasMix: _diluent,
            order: 2,
            ratePerMinute: 9,
          ),
          PlanSegment.hold(
            id: 'level30',
            depth: 30,
            durationMinutes: 20,
            tankId: 'dil',
            gasMix: _diluent,
            order: 3,
            setpointBar: 1.55,
          ),
        ],
      );
      for (final stages in [null, _stages]) {
        final outcome = const PlanEngine().compute(
          levels.copyWith(ascentSetpointStages: stages),
        );
        final issue = outcome.issues.singleWhere(
          (i) => i.type == PlanIssueType.ppO2High,
        );
        expect(issue.segmentId, 'level30');
        expect(issue.atDepth, 30);
        expect(issue.value, closeTo(1.55, 1e-9));
      }
    });

    test('a leg is held to the working limit up to its first stage', () {
      // The leg leaves 50 m on 1.5 bar, over the 1.4 bar working limit, and
      // only takes a stage from 21 m: the breach is named where it is.
      final outcome = const PlanEngine().compute(
        _plan(
          stages: const [SetpointStage(depthMeters: 21, setpointBar: 1.55)],
          extraSegments: [
            PlanSegment.travel(
              id: 'up',
              fromDepth: 50,
              targetDepth: 18,
              tankId: 'dil',
              gasMix: _diluent,
              order: 2,
              ratePerMinute: 9,
            ),
          ],
        ).copyWith(setpointLow: 1.5, setpointHigh: 1.5),
      );
      final issue = outcome.issues.singleWhere(
        (i) => i.type == PlanIssueType.ppO2High && i.segmentId == 'up',
      );
      expect(issue.atDepth, 50);
      expect(issue.value, closeTo(1.5, 1e-9));
    });

    test('a semi-closed loop keeps the working limit on its ascent', () {
      const rich = GasMix(o2: 50);
      PlanSegment hold(String id, double depth, int order) => PlanSegment.hold(
        id: id,
        depth: depth,
        durationMinutes: 10,
        tankId: 'dil',
        gasMix: rich,
        order: order,
      );
      final outcome = const PlanEngine().compute(
        _plan(stages: _stages).copyWith(
          mode: domain.PlanMode.pscr,
          segments: [
            PlanSegment.travel(
              id: 'descent',
              fromDepth: 0,
              targetDepth: 30,
              tankId: 'dil',
              gasMix: rich,
              order: 0,
              ratePerMinute: 18,
            ),
            hold('bottom', 30, 1),
            PlanSegment.travel(
              id: 'up',
              fromDepth: 30,
              targetDepth: 24,
              tankId: 'dil',
              gasMix: rich,
              order: 2,
              ratePerMinute: 9,
            ),
            hold('level24', 24, 3),
          ],
        ),
      );
      final level = outcome.segmentOutcomes.firstWhere(
        (s) => s.segmentId == 'level24',
      );
      // Over the 1.4 bar working limit, within the 1.6 bar deco one.
      expect(level.maxPpO2, inExclusiveRange(1.4, 1.6));
      expect([
        for (final issue in outcome.issues)
          if (issue.segmentId == 'level24') issue.type,
      ], contains(PlanIssueType.ppO2High));
    });

    test('an authored leg reports the breach when the stage starts it', () {
      // 1.6 bar from 21 m breaks the 1.45 bar limit there, and the loop
      // falls back under it near the surface: neither end of the 50 m to
      // 3 m leg is over the limit.
      final authored = _plan(
        stages: const [SetpointStage(depthMeters: 21, setpointBar: 1.6)],
        extraSegments: [
          PlanSegment.travel(
            id: 'up',
            fromDepth: 50,
            targetDepth: 3,
            tankId: 'dil',
            gasMix: _diluent,
            order: 2,
            ratePerMinute: 9,
          ),
        ],
      ).copyWith(ppO2Deco: 1.45);
      final outcome = const PlanEngine().compute(authored);
      final up = outcome.segmentOutcomes.firstWhere((s) => s.segmentId == 'up');
      final issue = outcome.issues.singleWhere(
        (i) => i.type == PlanIssueType.ppO2Critical && i.segmentId == 'up',
      );
      final leaves = up.startRuntime;
      final reaches21 =
          leaves + (up.endRuntime - up.startRuntime) * (50 - 21) / (50 - 3);
      expect(issue.atRuntime, closeTo(reaches21, 1));
    });

    test('a leg that ends on a stage is not charged its ppO2', () {
      // The leg is on 1.2 bar all the way to 6 m, and so is the stop there;
      // the 1.6 bar stage starts for nobody.
      final outcome = const PlanEngine().compute(
        _plan(
          stages: const [SetpointStage(depthMeters: 6, setpointBar: 1.6)],
          extraSegments: [
            PlanSegment.travel(
              id: 'up',
              fromDepth: 50,
              targetDepth: 6,
              tankId: 'dil',
              gasMix: _diluent,
              order: 2,
              ratePerMinute: 9,
            ),
            PlanSegment.hold(
              id: 'stop6',
              depth: 6,
              durationMinutes: 20,
              tankId: 'dil',
              gasMix: _diluent,
              order: 3,
              setpointBar: 1.2,
            ),
          ],
        ).copyWith(ppO2Deco: 1.5),
      );
      final up = outcome.segmentOutcomes.firstWhere((s) => s.segmentId == 'up');
      expect(up.maxPpO2, closeTo(1.2, 1e-9));
      expect([
        for (final issue in outcome.issues)
          if (issue.segmentId == 'up') issue.type,
      ], isNot(contains(PlanIssueType.ppO2Critical)));
    });

    test('an authored ascent leg names the depth its ppO2 peaks at', () {
      final authored = _plan(
        stages: _stages,
        extraSegments: [
          PlanSegment.travel(
            id: 'up',
            fromDepth: 50,
            targetDepth: 18,
            tankId: 'dil',
            gasMix: _diluent,
            order: 2,
            ratePerMinute: 9,
          ),
        ],
      ).copyWith(ppO2Deco: 1.35);
      final outcome = const PlanEngine().compute(authored);
      final issue = outcome.issues.singleWhere(
        (i) => i.type == PlanIssueType.ppO2Critical && i.segmentId == 'up',
      );
      expect(issue.atDepth, 21);
      expect(issue.value, closeTo(1.4, 1e-9));
    });
  });
}
