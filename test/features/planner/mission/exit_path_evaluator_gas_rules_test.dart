import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/mission/exit_leg.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/mission/exit_path_evaluator.dart';
import 'package:submersion/features/planner/domain/services/mission/member_gas_service.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';

const _air = GasMix(o2: 21);

const _back = DiveTank(
  id: 'back',
  volume: 40,
  startPressure: 230,
  gasMix: _air,
  role: TankRole.backGas,
);

domain.DivePlan _plan({List<DiveTank> tanks = const [_back]}) =>
    domain.DivePlan(
      id: 'plan-1',
      name: 'Gas rules',
      gfLow: 40,
      gfHigh: 80,
      descentRate: 18,
      ascentRate: 9,
      sacBottom: 15,
      reservePressure: 50,
      salinityPpt: DiveEnvironment.salinityPptFromDensity(
        DiveEnvironment.en13319Density,
      ),
      tanks: tanks,
      createdAt: DateTime(2026, 9, 25),
      updatedAt: DateTime(2026, 9, 25),
    );

/// Descend to 20 m (67 s) and hold 600 s: failure at 667 s, well inside
/// the no-decompression limit, so the ascent is one row straight up.
final _outbound = [
  PlanSegment.travel(
    id: 'down',
    fromDepth: 0,
    targetDepth: 20,
    tankId: 'back',
    gasMix: _air,
    ratePerMinute: 18,
  ),
  const PlanSegment(
    id: 'hold',
    targetDepth: 20,
    durationSeconds: 600,
    tankId: 'back',
    gasMix: _air,
    order: 1,
  ),
];

ExitPathResult _run({
  required domain.DivePlan plan,
  required List<ExitDiver> divers,
  List<ExitLeg> legs = const [],
}) => const ExitPathEvaluator().evaluate(
  plan: plan,
  outboundSegments: _outbound,
  failureRuntimeSeconds: 667,
  exitLegs: legs,
  exitSpeedMps: 0.2,
  divers: divers,
);

void main() {
  group('reserve check', () {
    test('a cylinder the exit never breathes is not a shortfall', () {
      // A hypoxic trimix spare at 40 bar sits below the 50 bar reserve. It
      // is unbreathable near the surface, so the plan engine never switches
      // to it on the ascent (an air pony, by contrast, is breathed there).
      final result = _run(
        plan: _plan(
          tanks: const [
            _back,
            DiveTank(
              id: 'spare',
              volume: 3,
              startPressure: 40,
              gasMix: GasMix(o2: 10, he: 50),
              role: TankRole.stage,
            ),
          ],
        ),
        divers: const [ExitDiver(id: 'a', sacBottom: 15)],
      );
      expect(result.gasShortfallMemberIds, isEmpty);
    });

    test('a stale bailout role does not exempt a breathed cylinder', () {
      // Open circuit derives every role, so this air cylinder is a stage the
      // exit's ascent breathes, and 30 bar is already below the reserve.
      final result = _run(
        plan: _plan(
          tanks: const [
            _back,
            DiveTank(
              id: 'bail',
              volume: 7,
              startPressure: 30,
              gasMix: _air,
              role: TankRole.bailout,
            ),
          ],
        ),
        divers: const [ExitDiver(id: 'a', sacBottom: 15)],
      );
      expect(result.gasShortfallMemberIds, {'a'});
    });
  });

  test('exit gas starts counting at the failure depth', () {
    // SAC 15 everywhere (the plan's deco SAC is 15 too), so the exit is the
    // whole dive's gas minus the outbound's, row for row.
    final plan = _plan().copyWith(problemSolvingMinutes: 0);
    final result = _run(
      plan: plan,
      divers: const [ExitDiver(id: 'a', sacBottom: 15)],
    );
    final schedule = const PlanEngine()
        .compute(plan.copyWith(segments: _outbound))
        .schedule;
    final environment = PlanEngine.environmentFor(plan);
    const gas = MemberGasService();
    final whole = gas.litersByTank(
      rows: schedule,
      environment: environment,
      sacFor: (_) => 15,
    )['back']!;
    final outbound = gas.litersByTank(
      rows: [
        for (final row in schedule)
          if (row.runtimeSeconds <= 667) row,
      ],
      environment: environment,
      sacFor: (_) => 15,
    )['back']!;
    expect(result.exitLitersByMember['a'], closeTo(whole - outbound, 1e-6));
  });

  test('the ascent before the first stop is breathed at the working SAC', () {
    // No exit legs and no stop: the only exit row is the ascent from 20 m.
    // A stressed diver breathes more on it than a calm one with the same SAC.
    final result = _run(
      plan: _plan(),
      divers: const [
        ExitDiver(id: 'calm', sacBottom: 15),
        ExitDiver(id: 'stressed', sacBottom: 15, stressed: true),
      ],
    );
    expect(
      result.exitLitersByMember['stressed']!,
      greaterThan(result.exitLitersByMember['calm']!),
    );
  });

  test('travel between stops is breathed at the deco SAC when stressed', () {
    final plan = _plan().copyWith(
      sacDeco: 15,
      sacStressed: 30,
      problemSolvingMinutes: 0,
    );
    final deep = [
      PlanSegment.travel(
        id: 'down',
        fromDepth: 0,
        targetDepth: 45,
        tankId: 'back',
        gasMix: _air,
        ratePerMinute: 18,
      ),
      const PlanSegment(
        id: 'hold',
        targetDepth: 45,
        durationSeconds: 1500,
        tankId: 'back',
        gasMix: _air,
        order: 1,
      ),
    ];
    const failure = 1650;
    final rows = const PlanEngine()
        .compute(plan.copyWith(segments: deep))
        .schedule;
    expect(rows.expand((r) => r.foldedTravel), isNotEmpty);

    final result = const ExitPathEvaluator().evaluate(
      plan: plan,
      outboundSegments: deep,
      failureRuntimeSeconds: failure,
      exitLegs: const [],
      exitSpeedMps: 0.2,
      divers: const [
        ExitDiver(id: 'calm', sacBottom: 15),
        ExitDiver(id: 'stressed', sacBottom: 15, stressed: true),
      ],
    );

    // Double the rate up to the first stop and the same rate from there on,
    // so being stressed costs exactly what that first stretch costs calm.
    final firstStop = rows.firstWhere(
      (r) => r.kind == PlanScheduleRowKind.stop,
    );
    final toFirstStop = const MemberGasService().litersByTank(
      rows: rows
          .where(
            (r) =>
                r.runtimeSeconds > failure &&
                r.runtimeSeconds <= firstStop.startRuntimeSeconds,
          )
          .toList(),
      environment: PlanEngine.environmentFor(plan),
      startDepth: 45,
      sacFor: (_) => 15,
    );
    final byMember = result.exitLitersByMember;
    expect(
      byMember['stressed']! - byMember['calm']!,
      closeTo(toFirstStop['back']!, 1e-6),
    );
  });

  group('problem-solving time (#4059)', () {
    const diver = ExitDiver(id: 'diver', sacBottom: 15);
    final atFailure = PlanEngine.environmentFor(_plan()).pressureAtDepth(20);

    double exitLiters(domain.DivePlan plan, {ExitDiver who = diver}) =>
        _run(plan: plan, divers: [who]).exitLitersByMember[who.id]!;

    test('is charged at the failure depth on the exit', () {
      final none = exitLiters(_plan().copyWith(problemSolvingMinutes: 0));
      final some = exitLiters(_plan().copyWith(problemSolvingMinutes: 3));
      expect(some - none, closeTo(3 * 15 * atFailure, 1e-6));
    });

    test('a stressed diver pays their stressed rate', () {
      final plan = _plan().copyWith(sacStressed: 30);
      const stressed = ExitDiver(id: 'diver', sacBottom: 15, stressed: true);
      final none = exitLiters(
        plan.copyWith(problemSolvingMinutes: 0),
        who: stressed,
      );
      final some = exitLiters(
        plan.copyWith(problemSolvingMinutes: 3),
        who: stressed,
      );
      expect(some - none, closeTo(3 * 30 * atFailure, 1e-6));
    });

    test('a plan with no setting of its own uses the diver Settings', () {
      double litersWith(int minutes) =>
          ExitPathEvaluator(
                engine: PlanEngine(
                  config: PlanEngineConfig(problemSolvingMinutes: minutes),
                ),
              )
              .evaluate(
                plan: _plan(),
                outboundSegments: _outbound,
                failureRuntimeSeconds: 667,
                exitLegs: const [],
                exitSpeedMps: 0.2,
                divers: const [diver],
              )
              .exitLitersByMember['diver']!;

      expect(litersWith(4) - litersWith(0), closeTo(4 * 15 * atFailure, 1e-6));
    });

    test('is priced at the failure, not the deepest point of the dive', () {
      final deepThenShallow = [
        PlanSegment.travel(
          id: 'down',
          fromDepth: 0,
          targetDepth: 30,
          tankId: 'back',
          gasMix: _air,
          ratePerMinute: 18,
        ),
        PlanSegment.travel(
          id: 'up',
          fromDepth: 30,
          targetDepth: 15,
          tankId: 'back',
          gasMix: _air,
          ratePerMinute: 9,
          order: 1,
        ),
        const PlanSegment(
          id: 'hold',
          targetDepth: 15,
          durationSeconds: 300,
          tankId: 'back',
          gasMix: _air,
          order: 2,
        ),
      ];
      double litersWith(int minutes) {
        final plan = _plan().copyWith(problemSolvingMinutes: minutes);
        return const ExitPathEvaluator()
            .evaluate(
              plan: plan,
              outboundSegments: deepThenShallow,
              failureRuntimeSeconds: deepThenShallow.fold(
                0,
                (sum, s) => sum + s.durationSeconds,
              ),
              exitLegs: const [],
              exitSpeedMps: 0.2,
              divers: const [diver],
            )
            .exitLitersByMember['diver']!;
      }

      final at15m = PlanEngine.environmentFor(_plan()).pressureAtDepth(15);
      expect(litersWith(3) - litersWith(0), closeTo(3 * 15 * at15m, 1e-6));
    });

    test('the cylinder in use at the failure pays, not the first one', () {
      const stageGas = GasMix(o2: 32);
      final onStage = [
        PlanSegment.travel(
          id: 'down',
          fromDepth: 0,
          targetDepth: 20,
          tankId: 'stage',
          gasMix: stageGas,
          ratePerMinute: 18,
        ),
        const PlanSegment(
          id: 'hold',
          targetDepth: 20,
          durationSeconds: 600,
          tankId: 'stage',
          gasMix: stageGas,
          order: 1,
        ),
      ];
      final tanks = [
        _back,
        const DiveTank(
          id: 'stage',
          volume: 40,
          startPressure: 230,
          gasMix: stageGas,
          role: TankRole.stage,
        ),
      ];
      final ended = const PlanEngine()
          .compute(
            _plan(
              tanks: tanks,
            ).copyWith(segments: onStage, problemSolvingMinutes: 0),
          )
          .tankUsages
          .firstWhere((usage) => usage.tankId == 'stage')
          .remainingPressure!;
      final plan = _plan(
        tanks: tanks,
      ).copyWith(reservePressure: ended - 1, problemSolvingMinutes: 5);

      final result = const ExitPathEvaluator().evaluate(
        plan: plan,
        outboundSegments: onStage,
        failureRuntimeSeconds: 667,
        exitLegs: const [],
        exitSpeedMps: 0.2,
        divers: const [diver],
      );

      expect(result.gasShortfallMemberIds, {'diver'});
    });

    test('a calm diver failing at the deepest point matches the plan', () {
      // The plan's SAC factor counts the divers sharing one supply. A mission
      // budgets each diver separately, so one diver matches a factor of 1.
      // The plan charges problem solving at the stressed SAC (#5628); a calm
      // diver's stressed SAC is the bottom SAC the mission charges.
      final plan = _plan().copyWith(
        problemSolvingMinutes: 3,
        sacFactor: 1,
        sacStressed: 15,
      );
      // The plan holds its problem-solving gas apart from what it uses
      // (#4475); a diver failing at the bottom spends both.
      final engineUsage = const PlanEngine()
          .compute(plan.copyWith(segments: _outbound))
          .tankUsages
          .single;
      final engineUsed =
          engineUsage.litersUsed + engineUsage.problemSolvingLiters;
      final schedule = const PlanEngine()
          .compute(plan.copyWith(segments: _outbound))
          .schedule;
      final outbound = const MemberGasService().litersByTank(
        rows: [
          for (final row in schedule)
            if (row.runtimeSeconds <= 667) row,
        ],
        environment: PlanEngine.environmentFor(plan),
        sacFor: (_) => 15,
      )['back']!;

      expect(outbound + exitLiters(plan), closeTo(engineUsed, 1e-6));
    });

    test('it can take an exit below the reserve', () {
      // A reserve 1 bar under where the dive ends, and five more minutes at
      // 3 bar costs about 6 bar from this 40 L cylinder.
      final ended = const PlanEngine()
          .compute(
            _plan().copyWith(segments: _outbound, problemSolvingMinutes: 0),
          )
          .tankUsages
          .single
          .remainingPressure!;
      final plan = _plan().copyWith(reservePressure: ended - 1);
      Set<String> shortOf(int minutes) => _run(
        plan: plan.copyWith(problemSolvingMinutes: minutes),
        divers: const [diver],
      ).gasShortfallMemberIds;

      expect(shortOf(0), isEmpty);
      expect(shortOf(5), {'diver'});
    });
  });

  test('an exit the plan engine calls not diveable is flagged', () {
    // EAN36 is fine at the 20 m failure depth (1.08 bar) but an exit leg at
    // 40 m breathes it at 1.8 bar, over the 1.6 bar critical limit.
    const ean36 = GasMix(o2: 36);
    final outbound = [
      PlanSegment.travel(
        id: 'down',
        fromDepth: 0,
        targetDepth: 20,
        tankId: 'back',
        gasMix: ean36,
        ratePerMinute: 18,
      ),
      const PlanSegment(
        id: 'hold',
        targetDepth: 20,
        durationSeconds: 600,
        tankId: 'back',
        gasMix: ean36,
        order: 1,
      ),
    ];
    ExitPathResult run(double exitDepth) => const ExitPathEvaluator().evaluate(
      plan: _plan(
        tanks: const [
          DiveTank(
            id: 'back',
            volume: 40,
            startPressure: 230,
            gasMix: ean36,
            role: TankRole.backGas,
          ),
        ],
      ),
      outboundSegments: outbound,
      failureRuntimeSeconds: 667,
      exitLegs: [
        ExitLeg(id: 'x', distanceM: 100, depthM: exitDepth, headingDeg: 0),
      ],
      exitSpeedMps: 0.2,
      divers: const [ExitDiver(id: 'a', sacBottom: 15)],
    );
    expect(run(40).notDiveable, isTrue);
    expect(run(20).notDiveable, isFalse);
  });

  group('stressed SAC is a multiple of the diver own SAC', () {
    test('the plan stressed-to-bottom ratio scales each diver', () {
      // Plan 15 L/min bottom, 37.5 stressed: a factor of 2.5.
      final plan = _plan();
      expect(ExitPathEvaluator.stressedSacFor(plan, 30), closeTo(75, 1e-9));
      expect(ExitPathEvaluator.stressedSacFor(plan, 12), closeTo(30, 1e-9));
    });

    test('stressed never means breathing less than normal', () {
      final plan = _plan().copyWith(sacStressed: 10);
      expect(ExitPathEvaluator.stressedSacFor(plan, 15), 15);
    });

    test('a plan with no bottom SAC falls back to the diver own SAC', () {
      final plan = _plan().copyWith(sacBottom: 0, sacStressed: 0);
      expect(ExitPathEvaluator.stressedSacFor(plan, 18), 18);
    });

    test('a stressed heavy breather is charged the scaled rate', () {
      // Stressed at 30 L/min own SAC means 75 L/min, exactly what a calm
      // diver whose own SAC is 75 breathes.
      final result = _run(
        plan: _plan(),
        divers: const [
          ExitDiver(id: 'heavy', sacBottom: 30, stressed: true),
          ExitDiver(id: 'reference', sacBottom: 75),
        ],
        legs: const [
          ExitLeg(id: 'x', distanceM: 100, depthM: 20, headingDeg: 180),
        ],
      );
      expect(
        result.exitLitersByMember['heavy'],
        closeTo(result.exitLitersByMember['reference']!, 1e-6),
      );
    });
  });
}
