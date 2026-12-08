import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';

/// A deco plan whose only open-circuit gas is a diluent that is also the
/// bailout (issue #5499) carries bailout gas.
const _tx = GasMix(o2: 21, he: 35);

domain.DivePlan _plan({required bool alsoBailout}) => domain.DivePlan(
  id: 'plan',
  name: 'Shared diluent',
  mode: domain.PlanMode.ccr,
  tanks: [
    DiveTank(
      id: 'dil',
      volume: 11.1,
      startPressure: 207,
      gasMix: _tx,
      role: TankRole.diluent,
      diluentAlsoBailout: alsoBailout,
    ),
    const DiveTank(
      id: 'o2',
      volume: 3,
      startPressure: 200,
      gasMix: GasMix(o2: 100),
      role: TankRole.oxygenSupply,
    ),
  ],
  segments: [
    PlanSegment.travel(
      id: 'down',
      fromDepth: 0,
      targetDepth: 45,
      tankId: 'dil',
      gasMix: _tx,
      order: 0,
      ratePerMinute: 18,
    ),
    PlanSegment.hold(
      id: 'bottom',
      depth: 45,
      durationMinutes: 30,
      tankId: 'dil',
      gasMix: _tx,
      order: 1,
    ),
  ],
  createdAt: DateTime(2026, 12, 7),
  updatedAt: DateTime(2026, 12, 7),
);

void main() {
  const engine = PlanEngine();

  bool noBailout(PlanOutcome outcome) =>
      outcome.issues.any((i) => i.type == PlanIssueType.noBailoutCarried);

  test('an unflagged diluent alone leaves a deco plan without bailout', () {
    expect(noBailout(engine.compute(_plan(alsoBailout: false))), isTrue);
  });

  test('a diluent that is also the bailout is bailout gas', () {
    expect(noBailout(engine.compute(_plan(alsoBailout: true))), isFalse);
  });

  test('a flagged diluent joins the bailout ascent at a bailout MOD', () {
    // A nitrox richer than air is held to the deco limit as bailout, but to
    // the bottom limit as a diluent: the ascent must judge it as bailout.
    const ean36 = GasMix(o2: 36);
    const config = PlanEngineConfig();
    const environment = DiveEnvironment();
    final asBailout = config.bailoutAscentGas([
      const DiveTank(id: 'b', gasMix: ean36, role: TankRole.bailout),
    ], environment);
    final asDiluent = config.bailoutAscentGas([
      const DiveTank(
        id: 'd',
        gasMix: ean36,
        role: TankRole.diluent,
        diluentAlsoBailout: true,
      ),
    ], environment);
    expect(asDiluent.deepestMod, closeTo(asBailout.deepestMod, 1e-9));
  });
}
