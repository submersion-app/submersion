import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_calculator.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart';

/// The team turn pressure and the worst-case check (issue #5534). A flat
/// route at 0 m keeps the arithmetic readable: ambient pressure is the
/// surface pressure, 1 bar.
const _air = GasMix(o2: 21);
const _env = DiveEnvironment(surfacePressureBar: 1, waterDensityKgM3: 1025);

PlanSegment _flat(String id, int seconds, int order, {double depth = 0}) =>
    PlanSegment(
      id: id,
      targetDepth: depth,
      durationSeconds: seconds,
      tankId: 'back',
      gasMix: _air,
      order: order,
    );

domain.DivePlan _plan(List<PlanSegment> segments) => domain.DivePlan(
  id: 'cave',
  name: 'Cave',
  mode: domain.PlanMode.oc,
  tanks: const [
    DiveTank(
      id: 'back',
      volume: 12,
      startPressure: 200,
      gasMix: _air,
      role: TankRole.backGas,
    ),
  ],
  segments: segments,
  createdAt: DateTime(2026, 12, 8),
  updatedAt: DateTime(2026, 12, 8),
);

OverheadRoute _route(
  List<PlanSegment> segments, {
  PassageInfo entrance = PassageInfo.empty,
}) => OverheadRoute.build(
  segments: segments,
  overhead: PlanOverhead(
    entrancePassage: entrance,
    teamPaceMetersPerMinute: 15,
  ),
  plan: _plan(segments),
  descentRate: 18,
  ascentRate: 9,
);

/// 12 L at 200 bar with a 50 bar reserve: 1,800 L usable.
OverheadDiver _diver(String name, double sac, {double stress = 1}) =>
    OverheadDiver(
      buddyId: name,
      name: name,
      volumeLiters: 12,
      startLiters: 2400,
      floorLiters: 600,
      sacLitersPerMinute: sac,
      stressedSacLitersPerMinute: sac * stress,
    );

OverheadOutcome _compute(
  OverheadRoute route,
  List<OverheadDiver> divers, {
  double? fraction = 1 / 3,
  double problemSolving = 0,
  double stress = 1,
}) => const OverheadCalculator().compute(
  route: route,
  divers: divers,
  environment: _env,
  fraction: fraction,
  problemSolvingMinutes: problemSolving,
  stressFactor: stress,
  reserveBar: 50,
);

void main() {
  // 60 min in at 0 m: at 20 L/min a diver would use 1,200 L.
  final long = _route([_flat('in', 3600, 0)]);

  test('the first diver to use their share turns the team', () {
    final outcome = _compute(long, [_diver('A', 20), _diver('B', 15)]);
    // Thirds of 1,800 L: 600 L, at 20 L/min after 30 min.
    expect(outcome.turnSeconds, 1800);
    expect(outcome.turnedByRule, isTrue);
    expect(outcome.pastTurn, isTrue);
    final a = outcome.divers.first;
    expect(a.shareLiters, closeTo(600, 1e-9));
    expect(a.turnByRuleBar, closeTo(150, 1e-9));
    expect(a.pressureAtTurnBar, closeTo(150, 0.1));
  });

  test('two equal divers on thirds without stress just make it', () {
    final outcome = _compute(long, [_diver('A', 20), _diver('B', 20)]);
    expect(outcome.shortfall, isNull);
    final a = outcome.divers.first;
    expect(a.needLiters, closeTo(a.haveLiters, 1));
  });

  test('with a stress factor of 2 thirds no longer cover the partner', () {
    final outcome = _compute(long, [
      _diver('A', 20, stress: 2),
      _diver('B', 20, stress: 2),
    ], stress: 2);
    final shortfall = outcome.shortfall!;
    expect(shortfall.atSeconds, 1800);
    // 1,200 L above the floor at the turn; 2 x 1,200 L needed.
    expect(shortfall.haveLiters, closeTo(1200, 1));
    expect(shortfall.needLiters, closeTo(2400, 1));
  });

  test('an unequal team fails the smaller donor, with numbers', () {
    // A: 12 L, 1,800 L usable, 15 L/min. B: 24 L, 3,600 L usable, 30 L/min.
    const b = OverheadDiver(
      buddyId: 'B',
      name: 'B',
      volumeLiters: 24,
      startLiters: 4800,
      floorLiters: 1200,
      sacLitersPerMinute: 30,
      stressedSacLitersPerMinute: 30,
    );
    final outcome = _compute(long, [_diver('A', 15), b]);
    final shortfall = outcome.shortfall!;
    expect(shortfall.donor.name, 'A');
    expect(shortfall.receiver!.name, 'B');
    expect(shortfall.haveLiters, closeTo(1200, 1));
    expect(shortfall.needLiters, closeTo(600 + 1200, 1));
  });

  test('without a rule the team turns at the end of the way in', () {
    final short = _route([_flat('in', 600, 0)]);
    final outcome = _compute(short, [_diver('A', 20)], fraction: null);
    expect(outcome.turnSeconds, 600);
    expect(outcome.turnedByRule, isFalse);
    expect(outcome.divers.single.turnByRuleBar, isNull);
  });

  test('problem-solving time is charged at the depth of the point', () {
    final short = _route([_flat('in', 60, 0)]);
    final outcome = _compute(short, [_diver('A', 20)], problemSolving: 2);
    final a = outcome.divers.single;
    // Worst at the end: 2 min x 20 L/min plus the 1 min way back.
    expect(a.needLiters, closeTo(40 + 20, 1e-6));
  });

  test('current against the exit adjusts the fraction by f / k', () {
    // Flowing away from the entrance at 5 m/min, pace 15: k = 2.
    final route = _route([
      _flat('in', 3600, 0),
    ], entrance: const PassageInfo(currentMetersPerMinute: -5));
    final outcome = _compute(route, [_diver('A', 20)]);
    expect(outcome.currentFactor, closeTo(2, 1e-9));
    expect(outcome.adjustedFraction, closeTo(1 / 6, 1e-9));
  });

  test('current with the exit leaves the fraction alone', () {
    final route = _route([
      _flat('in', 3600, 0),
    ], entrance: const PassageInfo(currentMetersPerMinute: 5));
    final outcome = _compute(route, [_diver('A', 20)]);
    expect(outcome.currentFactor, lessThan(1));
    expect(outcome.adjustedFraction, closeTo(1 / 3, 1e-9));
  });

  test('the active diver sums the plan back gas', () {
    final plan = _plan(const []).copyWith(
      tanks: const [
        DiveTank(
          id: 'left',
          volume: 11,
          startPressure: 200,
          gasMix: _air,
          role: TankRole.backGas,
        ),
        DiveTank(
          id: 'right',
          volume: 11,
          startPressure: 180,
          gasMix: _air,
          role: TankRole.backGas,
        ),
        DiveTank(
          id: 'deco',
          volume: 7,
          startPressure: 200,
          gasMix: GasMix(o2: 50),
          role: TankRole.deco,
        ),
      ],
    );
    final me = OverheadCalculator.activeDiver(
      plan: plan,
      name: 'Me',
      reserveBar: 50,
      sacLitersPerMinute: 15,
      stressFactor: 1,
    )!;
    expect(me.volumeLiters, 22);
    expect(me.startLiters, 11 * 200 + 11 * 180);
    expect(me.floorLiters, 22 * 50);
    expect(me.cylinders.keys, ['left', 'right']);
  });

  test('a back-gas cylinder with no size counts at the engine default', () {
    // The engine breathes an unsized cylinder as 11 L: the team check must
    // check the same gas, not leave the diver out.
    final plan = _plan(const []).copyWith(
      tanks: const [
        DiveTank(
          id: 'back',
          startPressure: 200,
          gasMix: _air,
          role: TankRole.backGas,
        ),
      ],
    );
    final me = OverheadCalculator.activeDiver(
      plan: plan,
      name: 'Me',
      reserveBar: 50,
      sacLitersPerMinute: 15,
      stressFactor: 1,
    );
    expect(me, isNotNull);
    expect(me!.volumeLiters, planDefaultCylinderLiters);
    expect(me.startLiters, planDefaultCylinderLiters * 200);
  });

  test('the rule fractions', () {
    expect(
      OverheadCalculator.ruleFraction(domain.TurnPressureRule.thirds, null),
      1 / 3,
    );
    expect(
      OverheadCalculator.ruleFraction(domain.TurnPressureRule.custom, 0.25),
      0.25,
    );
    expect(
      OverheadCalculator.ruleFraction(domain.TurnPressureRule.off, null),
      isNull,
    );
  });
}
