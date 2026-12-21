import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/domain/services/plan_setpoint_changes.dart';

const _diluent = GasMix(o2: 18, he: 45);

DiveTank _tank(String id, GasMix gas, TankRole role) =>
    DiveTank(id: id, volume: 12, startPressure: 200, gasMix: gas, role: role);

/// A 40 m CCR dive on 0.7 / 1.3 bar with the switch at 10 m.
domain.DivePlan _plan({
  domain.PlanMode mode = domain.PlanMode.ccr,
  bool switchOff = false,
  double? bottomSetpoint,
}) => domain.DivePlan(
  id: 'sp',
  name: 'Setpoints',
  mode: mode,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
  problemSolvingMinutes: 0,
  setpointLow: 0.7,
  setpointHigh: 1.3,
  setpointSwitchDepth: 10,
  setpointSwitchOff: switchOff,
  tanks: [
    _tank('dil', _diluent, TankRole.diluent),
    _tank('o2', const GasMix(o2: 100), TankRole.oxygenSupply),
  ],
  segments: [
    PlanSegment.travel(
      id: 'descent',
      fromDepth: 0,
      targetDepth: 40,
      tankId: 'dil',
      gasMix: _diluent,
      order: 0,
      ratePerMinute: 20,
    ),
    PlanSegment.hold(
      id: 'bottom',
      depth: 40,
      durationMinutes: 20,
      tankId: 'dil',
      gasMix: _diluent,
      order: 1,
    ).copyWith(setpointBar: bottomSetpoint),
  ],
);

void main() {
  const engine = PlanEngine();

  test('the switch depth changes the setpoint going down and coming up', () {
    final outcome = engine.compute(_plan());
    final changes = outcome.setpointChanges;
    expect(changes.map((c) => (c.depthMeters, c.setpointBar)), [
      (10.0, 1.3),
      (10.0, 0.7),
    ]);
    // 10 m down at 20 m/min.
    expect(changes.first.seconds, closeTo(30, 1e-6));
    expect(changes.last.seconds, greaterThan(25 * 60));
    expect(changes.last.seconds, lessThan(outcome.runtimeSeconds));
  });

  test('the table marks the line each change falls in', () {
    final outcome = engine.compute(_plan());
    final marked = setpointChangesByRow(
      outcome.schedule,
      outcome.setpointChanges,
    );
    expect(marked[0], 1.3);
    final up = marked.entries.singleWhere((e) => e.key > 0);
    expect(up.value, 0.7);
    expect(outcome.schedule[up.key].depthMeters, lessThanOrEqualTo(10));
  });

  test('a leg on its own setpoint changes it there', () {
    final outcome = engine.compute(_plan(bottomSetpoint: 1.1));
    expect(outcome.setpointChanges.map((c) => (c.depthMeters, c.setpointBar)), [
      (10.0, 1.3),
      (40.0, 1.1),
      (40.0, 1.3),
      (10.0, 0.7),
    ]);
  });

  test('with the switch off the setpoint never changes', () {
    expect(engine.compute(_plan(switchOff: true)).setpointChanges, isEmpty);
  });

  test('open circuit has no setpoint', () {
    expect(
      engine.compute(_plan(mode: domain.PlanMode.oc)).setpointChanges,
      isEmpty,
    );
  });
}
