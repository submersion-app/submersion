import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/bailout_solver.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';

/// A diluent cylinder that is also the bailout (issue #5499): a shared
/// diluent/bailout cylinder or an offboard diluent. The solver counts it as
/// a bailout cylinder, net of the loop gas taken from it before the failure.
const _air = GasMix(o2: 21);
const _tx = GasMix(o2: 21, he: 35);

DiveTank _diluent({
  bool alsoBailout = true,
  double volume = 11.1,
  double pressure = 207,
  GasMix gas = _air,
}) => DiveTank(
  id: 'dil',
  volume: volume,
  startPressure: pressure,
  gasMix: gas,
  role: TankRole.diluent,
  diluentAlsoBailout: alsoBailout,
);

const _separateBailout = DiveTank(
  id: 'bo',
  volume: 11.1,
  startPressure: 207,
  gasMix: _air,
  role: TankRole.bailout,
);

domain.DivePlan _plan(
  List<DiveTank> tanks, {
  double depth = 30,
  int minutes = 20,
  GasMix gas = _air,
}) => domain.DivePlan(
  id: 'plan-1',
  name: 'dilout',
  mode: domain.PlanMode.ccr,
  gfLow: 50,
  gfHigh: 80,
  problemSolvingMinutes: 0,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
  tanks: tanks,
  segments: [
    PlanSegment.travel(
      id: 'descent',
      fromDepth: 0,
      targetDepth: depth,
      tankId: 'dil',
      gasMix: gas,
      order: 0,
      ratePerMinute: 18,
    ),
    PlanSegment.hold(
      id: 'bottom',
      depth: depth,
      durationMinutes: minutes,
      tankId: 'dil',
      gasMix: gas,
      order: 1,
    ),
  ],
);

void main() {
  const solver = BailoutSolver();

  test('a diluent alone, unflagged, carries no bailout', () {
    final plan = _plan([_diluent(alsoBailout: false)]);
    expect(planMayHaveBailout(plan), isFalse);
    expect(solver.solve(plan), isNull);
  });

  test('a flagged diluent alone is the bailout', () {
    final plan = _plan([_diluent()]);
    expect(planMayHaveBailout(plan), isTrue);
    final outcome = solver.solve(plan)!;
    expect(outcome.bailoutTanks.map((t) => t.id), ['dil']);
    expect(outcome.bailoutTankUsages.single.tankId, 'dil');
  });

  test('the loop fill taken on the descent is gone at the failure', () {
    // Same cylinder size either way: once as a separate bailout, once as the
    // flagged diluent that also filled the loop on the way down.
    final separate = solver.solve(
      _plan([_diluent(alsoBailout: false), _separateBailout]),
    )!;
    final shared = solver.solve(_plan([_diluent()]))!;

    final plan = _plan([_diluent()]);
    final environment = PlanEngine.environmentFor(plan);
    final fill =
        const PlanEngineConfig().loopVolumeLiters *
        (environment.pressureAtDepth(30) - environment.pressureAtDepth(0));

    expect(fill, greaterThan(0));
    expect(
      shared.availableLiters,
      closeTo(separate.availableLiters - fill, 1e-6),
    );
  });

  test('the shared cylinder row counts the loop fill as used', () {
    final plan = _plan([_diluent()]);
    final outcome = solver.solve(plan)!;
    final environment = PlanEngine.environmentFor(plan);
    final fill =
        const PlanEngineConfig().loopVolumeLiters *
        (environment.pressureAtDepth(30) - environment.pressureAtDepth(0));
    final PlanTankUsage row = outcome.bailoutTankUsages.single;
    expect(
      row.litersUsed,
      closeTo(outcome.worstCase.litersRequired + fill, 1e-6),
    );
  });

  test('a flagged diluent beside a bailout cylinder counts both', () {
    final outcome = solver.solve(_plan([_diluent(), _separateBailout]))!;
    expect(outcome.bailoutTanks.map((t) => t.id).toSet(), {'dil', 'bo'});
  });

  test('the flag on a cylinder that is not the diluent changes nothing', () {
    const flaggedBailout = DiveTank(
      id: 'bo',
      volume: 11.1,
      startPressure: 207,
      gasMix: _air,
      role: TankRole.bailout,
      diluentAlsoBailout: true,
    );
    final plain = solver.solve(
      _plan([_diluent(alsoBailout: false), _separateBailout]),
    )!;
    final flagged = solver.solve(
      _plan([_diluent(alsoBailout: false), flaggedBailout]),
    )!;
    expect(flagged.bailoutTanks.map((t) => t.id), ['bo']);
    expect(flagged.availableLiters, closeTo(plain.availableLiters, 1e-6));
  });

  test('a hypoxic shared diluent is checked like any bailout gas', () {
    const hypoxic = GasMix(o2: 10, he: 70);
    final plan = _plan(
      [_diluent(gas: hypoxic)],
      depth: 60,
      minutes: 10,
      gas: hypoxic,
    );
    // Not breathable near the surface: the engine's bailout gas check warns
    // about it as it would about a hypoxic bailout cylinder.
    final issues = const PlanEngine().compute(plan).issues;
    expect(
      issues.where((i) => i.type == PlanIssueType.bailoutGasHypoxic),
      isNotEmpty,
    );
    // Unflagged, the same diluent is no bailout gas to judge.
    final unflagged = const PlanEngine()
        .compute(
          _plan(
            [_diluent(gas: hypoxic, alsoBailout: false)],
            depth: 60,
            minutes: 10,
            gas: hypoxic,
          ),
        )
        .issues;
    expect(
      unflagged.where((i) => i.type == PlanIssueType.bailoutGasHypoxic),
      isEmpty,
    );
  });

  test('on a semi-closed loop the flag is ignored: the diluent is the '
      'supply, drawn down for the whole dive', () {
    for (final mode in [domain.PlanMode.scr, domain.PlanMode.pscr]) {
      final plan = _plan([_diluent()]).copyWith(mode: mode);
      expect(planMayHaveBailout(plan), isFalse, reason: mode.name);
      expect(solver.solve(plan), isNull, reason: mode.name);
    }
  });

  test('a trimix shared diluent sizes a deco bailout', () {
    final plan = _plan([_diluent(gas: _tx)], depth: 45, gas: _tx);
    final outcome = solver.solve(plan)!;
    expect(outcome.worstCase.litersRequired, greaterThan(0));
  });
}
