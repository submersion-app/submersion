import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/core/utils/gas_compressibility.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/bailout_reserve.dart';
import 'package:submersion/features/planner/domain/services/bailout_solver.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';

// The worst-case bailout keeps the plan's reserve in every bailout cylinder
// it breathes, as the main plan does (issue #5425).

const _diluent = GasMix(o2: 18, he: 45);
const _diluentTank = DiveTank(
  id: 'dil',
  volume: 3.0,
  startPressure: 200,
  gasMix: _diluent,
  role: TankRole.diluent,
);
const _bailoutGas = GasMix(o2: 18, he: 35);
const _bailoutTank = DiveTank(
  id: 'bo',
  // Twin 12 L worth of gas: the worst case at 60 m must leave some.
  volume: 24.0,
  startPressure: 230,
  gasMix: _bailoutGas,
  role: TankRole.bailout,
);

domain.DivePlan _plan({double? reservePressure}) => domain.DivePlan(
  id: 'plan-1',
  name: 'Bailout reserve',
  mode: domain.PlanMode.ccr,
  gfLow: 50,
  gfHigh: 80,
  reservePressure: reservePressure,
  tanks: const [_diluentTank, _bailoutTank],
  segments: [
    PlanSegment.travel(
      id: 'seg-1',
      fromDepth: 0,
      targetDepth: 60.0,
      tankId: 'dil',
      gasMix: _diluent,
      order: 0,
      ratePerMinute: 18.0,
    ),
    PlanSegment.hold(
      id: 'seg-2',
      depth: 60.0,
      durationMinutes: 10,
      tankId: 'dil',
      gasMix: _diluent,
      order: 1,
    ),
  ],
  createdAt: DateTime(2026, 7, 5),
  updatedAt: DateTime(2026, 7, 5),
);

BailoutOutcome _solve(double reserve) => BailoutSolver(
  config: PlanEngineConfig(reservePressure: reserve),
).solve(_plan(reservePressure: reserve))!;

BailoutOutcome _solveWithBailoutPolicy({
  required double bailoutResidual,
  double? demandMargin,
}) => BailoutSolver(
  config: PlanEngineConfig(
    reservePressure: 50,
    bailoutResidualPressure: bailoutResidual,
    bailoutDemandMarginPercent: demandMargin,
  ),
).solve(_plan(reservePressure: 50))!;

void main() {
  // What the worst case leaves in the bailout cylinder with no reserve at
  // all; every test below sets the reserve around it.
  late double left;

  setUpAll(() {
    left = _solve(0).bailoutTankUsages.single.remainingPressure!;
    // The fixture must leave gas in the cylinder, or it cannot tell a
    // reserve shortfall from running dry.
    expect(left, greaterThan(20));
  });

  group('per-cylinder reserve', () {
    test('uses bailout residual independently from the normal reserve', () {
      final outcome = _solveWithBailoutPolicy(bailoutResidual: left - 10);

      expect(outcome.reservePressure, closeTo(left - 10, 1e-6));
      expect(outcome.bailoutTankUsages.single.reserveViolation, isFalse);
      // The normal plan reserve remains 50 bar in the resolved config; this
      // fixture only changes the bailout policy.
      expect(
        const PlanEngineConfig(
          reservePressure: 50,
          bailoutResidualPressure: 30,
        ).reservePressure,
        50,
      );
    });

    test('a cylinder ending below the reserve is flagged', () {
      final outcome = _solve(left + 10);
      final usage = outcome.bailoutTankUsages.single;
      expect(usage.remainingPressure, greaterThan(0));
      expect(usage.reserveViolation, isTrue);
    });

    test('a cylinder ending above the reserve is not flagged', () {
      final outcome = _solve(left - 10);
      expect(outcome.bailoutTankUsages.single.reserveViolation, isFalse);
    });

    test('the bailout is not sufficient when a cylinder breaks the reserve, '
        'even though the total fits', () {
      final outcome = _solve(left + 10);
      expect(
        outcome.worstCase.litersRequired,
        lessThanOrEqualTo(outcome.availableLiters),
      );
      expect(outcome.sufficient, isFalse);
    });

    test('the bailout is sufficient when every cylinder keeps it', () {
      expect(_solve(left - 10).sufficient, isTrue);
    });
  });

  group('usable liters', () {
    test('are the available liters less the gas the reserve holds', () {
      final none = _solve(0);
      final some = _solve(50);
      expect(none.usableLiters, closeTo(none.availableLiters, 1e-6));
      expect(some.usableLiters, lessThan(some.availableLiters));
      // 50 bar in a 24 L cylinder is over a thousand surface liters.
      expect(
        some.availableLiters - some.usableLiters,
        inInclusiveRange(1000, 1300),
      );
    });

    test('never go below zero', () {
      expect(_solve(500).usableLiters, 0);
    });

    test('a cylinder already breathed below the reserve takes nothing '
        'from the others', () {
      const a = DiveTank(
        id: 'a',
        volume: 10,
        startPressure: 200,
        gasMix: GasMix(o2: 21, he: 0),
        role: TankRole.bailout,
      );
      const b = DiveTank(
        id: 'b',
        volume: 10,
        startPressure: 200,
        gasMix: GasMix(o2: 21, he: 0),
        role: TankRole.bailout,
      );
      double liters(double bar) => gasVolume(
        tankSizeLiters: 10,
        pressureBar: bar,
        o2Percent: 21,
        hePercent: 0,
        model: GasModel.ideal,
      );
      // A is down to 30 bar before the worst case; B is full.
      final usable = bailoutUsableLiters(
        tanks: const [a, b],
        spentByTank: {'a': liters(200) - liters(30)},
        reservePressure: 50,
        model: GasModel.ideal,
      );
      expect(usable, closeTo(liters(200) - liters(50), 1e-6));
    });
  });

  test('applies an additional margin to each allocated bailout demand', () {
    final base = _solveWithBailoutPolicy(bailoutResidual: 0);
    final margin = _solveWithBailoutPolicy(
      bailoutResidual: 0,
      demandMargin: 20,
    );

    expect(margin.requiredLiters, closeTo(base.requiredLiters * 1.2, 1e-6));
    expect(
      margin.bailoutTankUsages.single.litersUsed,
      closeTo(base.bailoutTankUsages.single.litersUsed * 1.2, 1e-6),
    );
    expect(margin.demandMarginPercent, 20);
  });

  test('zero residual is theoretical capacity, not a sufficient result', () {
    expect(_solveWithBailoutPolicy(bailoutResidual: 0).sufficient, isFalse);
  });

  group('issues', () {
    test('a cylinder under the reserve raises a bailout reserve alert', () {
      final outcome = _solve(left + 10);
      final issue = outcome.issues.single;
      expect(issue.type, PlanIssueType.bailoutReserveViolation);
      expect(issue.severity, PlanIssueSeverity.alert);
      expect(issue.tankId, 'bo');
      expect(issue.value, closeTo(left, 1e-6));
      expect(issue.threshold, left + 10);
      expect(issue.atRuntime, outcome.worstCase.runtimeSeconds);
    });

    test('a cylinder that runs dry raises a critical bailout gas-out', () {
      final outcome =
          const BailoutSolver(
            config: PlanEngineConfig(reservePressure: 0),
          ).solve(
            _plan(reservePressure: 0).copyWith(
              tanks: [
                _diluentTank,
                _bailoutTank.copyWith(volume: 3.0, startPressure: 100),
              ],
            ),
          )!;
      final issue = outcome.issues.single;
      expect(issue.type, PlanIssueType.bailoutGasOut);
      expect(issue.severity, PlanIssueSeverity.critical);
      expect(issue.value, lessThan(0));
    });

    test('no issue when every cylinder keeps the reserve', () {
      expect(_solve(left - 10).issues, isEmpty);
    });

    group('a cylinder breathed down to exactly 0 bar with no reserve', () {
      const usage = PlanTankUsage(
        tankId: 'bo',
        litersUsed: 1000,
        totalLiters: 1000,
        remainingPressure: 0,
        percentUsed: 100,
        reserveViolation: true,
      );

      test('breaks the reserve, as the main plan calls 0 bar empty', () {
        expect(
          bailoutBreaksReserve(
            litersUsed: 1000,
            totalLiters: 1000,
            remainingPressure: 0,
            reservePressure: 0,
          ),
          isTrue,
        );
      });

      test('raises the critical gas-out, not the reserve alert', () {
        final issue = bailoutGasIssues(
          usages: const [usage],
          reservePressure: 0,
          worstCaseRuntimeSeconds: 600,
        ).single;
        expect(issue.type, PlanIssueType.bailoutGasOut);
        expect(issue.severity, PlanIssueSeverity.critical);
      });
    });

    test('an unbreathed cylinder at 0 bar breaks nothing', () {
      expect(
        bailoutBreaksReserve(
          litersUsed: 0,
          totalLiters: 0,
          remainingPressure: 0,
          reservePressure: 0,
        ),
        isFalse,
      );
    });

    test('lower values are the worse ones for both types', () {
      expect(PlanIssueType.bailoutReserveViolation.lowerValueIsWorse, isTrue);
      expect(PlanIssueType.bailoutGasOut.lowerValueIsWorse, isTrue);
    });
  });
}
