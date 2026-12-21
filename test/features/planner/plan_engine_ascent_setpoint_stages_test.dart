import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/deco/entities/setpoint_stage.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';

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
          if (row.setpointChange) row.depthMeters,
      ];
      // The first line on 1.4 bar is the travel from 21 m, which arrives
      // at the 18 m stop.
      expect(changes, [18.0, 6.0]);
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
      final outcome = const PlanEngine().compute(
        _plan(
          stages: const [
            ..._stages,
            SetpointStage(depthMeters: 2, setpointBar: 1.0),
          ],
        ),
      );
      expect(outcome.stops.last.depthMeters, 3);
      final surfacing = outcome.schedule.reversed
          .takeWhile((row) => row.kind == PlanScheduleRowKind.ascent)
          .toList()
          .reversed
          .toList();
      expect([for (final row in surfacing) row.depthMeters], [2.0, 0.0]);
      expect(surfacing.last.setpointChange, isTrue);
      expect(surfacing.last.ppO2, closeTo(1.0, 1e-9));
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
