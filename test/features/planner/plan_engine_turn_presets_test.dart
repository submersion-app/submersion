import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/turn_rule_choice.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';

const _air = GasMix(o2: 21);

domain.DivePlan _plan(TurnRuleChoice choice) => domain.DivePlan(
  id: 'plan',
  name: 'Turn presets',
  mode: domain.PlanMode.oc,
  turnPressureRule: choice.rule,
  turnPressureFraction: choice.presetFraction,
  tanks: const [
    DiveTank(
      id: 'back',
      volume: 24,
      startPressure: 220,
      gasMix: _air,
      role: TankRole.backGas,
    ),
  ],
  segments: [
    PlanSegment.travel(
      id: 'down',
      fromDepth: 0,
      targetDepth: 15,
      tankId: 'back',
      gasMix: _air,
      order: 0,
      ratePerMinute: 18,
    ),
    PlanSegment.hold(
      id: 'bottom',
      depth: 15,
      durationMinutes: 10,
      tankId: 'back',
      gasMix: _air,
      order: 1,
    ),
  ],
  createdAt: DateTime(2026, 12, 7),
  updatedAt: DateTime(2026, 12, 7),
);

/// Quarters and sixths (issue #5498) are presets of Custom: the engine turns
/// at start minus a quarter or a sixth of the usable gas, between thirds and
/// all usable, and each is more conservative than the last.
void main() {
  const engine = PlanEngine();

  double turnFor(TurnRuleChoice choice) => engine
      .compute(_plan(choice))
      .tankUsages
      .firstWhere((u) => u.tankId == 'back')
      .turnPressureBar!;

  test('the turn moves closer to the fill as the fraction shrinks', () {
    final thirds = turnFor(TurnRuleChoice.thirds);
    final quarters = turnFor(TurnRuleChoice.quarters);
    final sixths = turnFor(TurnRuleChoice.sixths);
    expect(quarters, greaterThan(thirds));
    expect(sixths, greaterThan(quarters));
    expect(sixths, lessThan(220));
  });

  test('a quarter spends a quarter of what a whole would', () {
    final all = turnFor(TurnRuleChoice.allUsable);
    final quarters = turnFor(TurnRuleChoice.quarters);
    final sixths = turnFor(TurnRuleChoice.sixths);
    final usable = 220 - all;
    expect(220 - quarters, closeTo(usable / 4, 1e-6));
    expect(220 - sixths, closeTo(usable / 6, 1e-6));
  });
}
