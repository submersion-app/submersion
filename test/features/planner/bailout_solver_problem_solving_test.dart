import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/deco/ascent/ascent_gas_plan.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/bailout_solver.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';

const _diluent = GasMix(o2: 18, he: 45);
const _bottomBailout = GasMix(o2: 18, he: 35);
const _stressed = 30.0;

/// A CCR plan to 60 m whose bailout owes deco, on a bottom bailout gas and
/// oxygen. Problem-solving time, hypercapnia and the deco RMV are set per
/// test.
domain.DivePlan _plan({
  int problemSolvingMinutes = 0,
  double sacDeco = _stressed,
  double? hypercapniaAmv,
  int? hypercapniaMinutes,
}) => domain.DivePlan(
  id: 'plan-1',
  name: 'Problem solving',
  mode: domain.PlanMode.ccr,
  gfLow: 50,
  gfHigh: 80,
  sacStressed: _stressed,
  sacDeco: sacDeco,
  problemSolvingMinutes: problemSolvingMinutes,
  hypercapniaAmv: hypercapniaAmv,
  hypercapniaMinutes: hypercapniaMinutes,
  hypercapniaExplicitlyOff: hypercapniaMinutes == null,
  tanks: const [
    DiveTank(
      id: 'dil',
      volume: 3,
      startPressure: 200,
      gasMix: _diluent,
      role: TankRole.diluent,
    ),
    DiveTank(
      id: 'bo',
      volume: 11.1,
      startPressure: 207,
      gasMix: _bottomBailout,
      role: TankRole.bailout,
    ),
    DiveTank(
      id: 'o2',
      volume: 7,
      startPressure: 200,
      gasMix: GasMix(o2: 100),
      role: TankRole.bailout,
    ),
  ],
  segments: [
    PlanSegment.travel(
      id: 'down',
      fromDepth: 0,
      targetDepth: 60,
      tankId: 'dil',
      gasMix: _diluent,
      order: 0,
      ratePerMinute: 18,
    ),
    PlanSegment.hold(
      id: 'bottom',
      depth: 60,
      durationMinutes: 25,
      tankId: 'dil',
      gasMix: _diluent,
      order: 1,
    ),
  ],
  createdAt: DateTime(2026, 12, 12),
  updatedAt: DateTime(2026, 12, 12),
);

BailoutOutcome _solve(domain.DivePlan plan) =>
    const BailoutSolver().solve(plan)!;

void main() {
  group('problem-solving time in the CCR bailout (#5628)', () {
    test('holds the worst case at its depth before the ascent', () {
      final outcome = _solve(_plan(problemSolvingMinutes: 2));
      final worst = outcome.worstCase;
      expect(worst.holdSeconds, 120);
      expect(worst.ascentStartRuntimeSeconds, worst.runtimeSeconds + 120);
      expect(
        outcome.ocStops.first.arrivalRuntimeSeconds,
        greaterThan(worst.ascentStartRuntimeSeconds),
      );
    });

    test('adds the hold to the bailout TTS and loads the tissues', () {
      final without = _solve(_plan()).worstCase;
      final with2 = _solve(_plan(problemSolvingMinutes: 2)).worstCase;
      // The hold itself, plus at least as much deco as without it.
      expect(with2.ttsSeconds, greaterThanOrEqualTo(without.ttsSeconds + 120));
      expect(
        with2.schedule.ttsSeconds,
        greaterThanOrEqualTo(without.schedule.ttsSeconds),
      );
    });

    test('charges the hold at the stressed RMV at the failure depth', () {
      final without = _solve(_plan()).worstCase;
      final with2 = _solve(_plan(problemSolvingMinutes: 2));
      final ambient = PlanEngine.environmentFor(
        _plan(),
      ).pressureAtDepth(with2.worstCase.depthMeters);
      expect(
        with2.worstCase.litersRequired - without.litersRequired,
        greaterThanOrEqualTo(_stressed * 2 * ambient - 1e-6),
      );
    });

    test('charges the hold at the hypercapnia RMV while that phase lasts', () {
      final without = _solve(
        _plan(hypercapniaAmv: 60, hypercapniaMinutes: 4),
      ).worstCase;
      final with1 = _solve(
        _plan(
          problemSolvingMinutes: 1,
          hypercapniaAmv: 60,
          hypercapniaMinutes: 4,
        ),
      ).worstCase;
      final ambient = PlanEngine.environmentFor(
        _plan(),
      ).pressureAtDepth(with1.depthMeters);
      // The hold minute at 60 L/min. The hypercapnia minute it uses up is
      // then breathed at the stressed rate on the ascent instead, so the
      // ascent itself costs less, never more.
      expect(
        with1.litersRequired - without.litersRequired,
        greaterThanOrEqualTo((60 - _stressed) * 1 * ambient * 0.5),
      );
      expect(with1.rmvPhases!.hypercapniaSeconds, 240);
    });

    test('prints the hold as a level line on the bailout gas', () {
      final outcome = _solve(_plan(problemSolvingMinutes: 2));
      final hold = outcome.worstCaseRows[outcome.ccrRows.length];
      expect(hold.kind, PlanScheduleRowKind.level);
      expect(hold.depthMeters, outcome.worstCase.depthMeters);
      expect(hold.durationSeconds, 120);
      expect(hold.tankId, 'bo');
      expect(hold.gasSwitch, isTrue);
    });

    test('per-cylinder use still adds up to the worst case total', () {
      final outcome = _solve(_plan(problemSolvingMinutes: 2));
      final total = outcome.bailoutTankUsages.fold<double>(
        0,
        (sum, usage) => sum + usage.litersUsed,
      );
      expect(total, closeTo(outcome.worstCase.litersRequired, 0.5));
    });

    test('the chart holds flat at the failure depth until the ascent', () {
      final outcome = _solve(_plan(problemSolvingMinutes: 2));
      final worst = outcome.worstCase;
      final series = buildBailoutCanvasSeries(outcome);
      expect(
        series.profile.any(
          (p) =>
              p.timeSeconds == worst.ascentStartRuntimeSeconds.toDouble() &&
              p.depth == worst.depthMeters,
        ),
        isTrue,
      );
      expect(
        series.profile.last.timeSeconds,
        (worst.runtimeSeconds + worst.ttsSeconds).toDouble(),
      );
      // The ceiling trace runs through the hold too.
      expect(
        outcome.ceilingTrace.any(
          (sample) => sample.$1 == worst.ascentStartRuntimeSeconds,
        ),
        isTrue,
      );
    });

    test('charges the hold to the CNS at the end of the worst case', () {
      final without = _solve(_plan());
      final with2 = _solve(_plan(problemSolvingMinutes: 2));
      expect(with2.worstCaseCnsEnd, greaterThan(without.worstCaseCnsEnd));
    });

    test('switches onto the bailout gas where the loop fails, not where the '
        'ascent starts', () {
      final outcome = _solve(_plan(problemSolvingMinutes: 2));
      final worst = outcome.worstCase;
      final first = outcome.ocTravel.first;
      expect(first.startSeconds, worst.runtimeSeconds);
      expect(first.startDepthMeters, worst.depthMeters);
      expect(first.tankId, 'bo');
      // The ascent's own travel follows the hold.
      expect(outcome.ocTravel[1].startSeconds, worst.ascentStartRuntimeSeconds);
    });

    test('no hold leaves the ascent starting at the failure', () {
      final worst = _solve(_plan()).worstCase;
      expect(worst.holdSeconds, 0);
      expect(worst.ascentStartRuntimeSeconds, worst.runtimeSeconds);
    });
  });

  group('deco RMV after the first deco stop (#5628)', () {
    test('a lower deco RMV lowers the bailout requirement', () {
      final stressedThroughout = _solve(_plan()).worstCase;
      final calmer = _solve(_plan(sacDeco: 15)).worstCase;
      expect(
        calmer.litersRequired,
        lessThan(stressedThroughout.litersRequired),
      );
    });

    test('the stressed RMV runs to the end of the first deco stop', () {
      final outcome = _solve(_plan(problemSolvingMinutes: 1, sacDeco: 15));
      final worst = outcome.worstCase;
      final firstDeco = outcome.ocStops.firstWhere(
        (stop) => !stop.isGasSwitchOnly,
      );
      expect(
        worst.rmvPhases!.stressedUntilSeconds,
        firstDeco.arrivalRuntimeSeconds +
            firstDeco.durationSeconds -
            worst.runtimeSeconds,
      );
      expect(worst.rmvPhases!.decoAmv, 15);
      expect(worst.rmvPhases!.stressedAmv, _stressed);
    });
  });

  group('the hold gas stays within the working ppO2 (#5628)', () {
    // A CCR plan held at 21 m, carrying air and EAN50 as bailout. EAN50 is
    // allowed there at the deco limit (about 1.55 bar), but not at the
    // working limit the stressed diver solving a problem is held to.
    domain.DivePlan shallowPlan() => domain.DivePlan(
      id: 'plan-shallow',
      name: 'Shallow hold',
      mode: domain.PlanMode.ccr,
      gfLow: 50,
      gfHigh: 80,
      sacStressed: _stressed,
      sacDeco: _stressed,
      problemSolvingMinutes: 2,
      hypercapniaExplicitlyOff: true,
      tanks: const [
        DiveTank(
          id: 'dil',
          volume: 3,
          startPressure: 200,
          gasMix: GasMix(o2: 21),
          role: TankRole.diluent,
        ),
        DiveTank(
          id: 'air',
          volume: 11.1,
          startPressure: 207,
          gasMix: GasMix(o2: 21),
          role: TankRole.bailout,
        ),
        DiveTank(
          id: 'ean50',
          volume: 7,
          startPressure: 200,
          gasMix: GasMix(o2: 50),
          role: TankRole.bailout,
        ),
      ],
      segments: [
        PlanSegment.travel(
          id: 'down',
          fromDepth: 0,
          targetDepth: 21,
          tankId: 'dil',
          gasMix: const GasMix(o2: 21),
          order: 0,
          ratePerMinute: 18,
        ),
        PlanSegment.hold(
          id: 'bottom',
          depth: 21,
          durationMinutes: 60,
          tankId: 'dil',
          gasMix: const GasMix(o2: 21),
          order: 1,
        ),
      ],
      createdAt: DateTime(2026, 12, 18),
      updatedAt: DateTime(2026, 12, 18),
    );

    test('holds on air where EAN50 would pass the working limit', () {
      final outcome = _solve(shallowPlan());
      final worst = outcome.worstCase;
      expect(worst.depthMeters, 21);
      final hold = outcome.worstCaseRows[outcome.ccrRows.length];
      expect(hold.kind, PlanScheduleRowKind.level);
      expect(hold.tankId, 'air');
      expect(outcome.ocTravel.first.tankId, 'air');
      // The ascent itself still takes EAN50 from the failure depth.
      expect(outcome.ocTravel[1].tankId, 'ean50');
    });

    test('bailoutHoldGas picks the richest gas within the limit', () {
      const environment = DiveEnvironment.standard;
      final gases = OptimalOcAscentGas(
        maxPpO2: 1.6,
        gases: const [
          AvailableGas(fN2: 0.79, fHe: 0, maxPpO2Mod: 56),
          AvailableGas(fN2: 0.5, fHe: 0, maxPpO2Mod: 22),
        ],
      );
      final at21 = bailoutHoldGas(
        gases,
        21,
        maxPpO2: 1.4,
        environment: environment,
      );
      expect(at21.fO2, closeTo(0.21, 1e-9));
      final at15 = bailoutHoldGas(
        gases,
        15,
        maxPpO2: 1.4,
        environment: environment,
      );
      expect(at15.fO2, closeTo(0.5, 1e-9));
    });

    test('falls back to the ascent gas where nothing is within the limit', () {
      final gases = OptimalOcAscentGas(
        maxPpO2: 1.6,
        gases: const [AvailableGas(fN2: 0.5, fHe: 0, maxPpO2Mod: 22)],
      );
      final gas = bailoutHoldGas(
        gases,
        21,
        maxPpO2: 1.4,
        environment: DiveEnvironment.standard,
      );
      expect(gas.fO2, closeTo(0.5, 1e-9));
    });
  });
}
