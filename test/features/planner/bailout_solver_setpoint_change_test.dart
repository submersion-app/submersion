import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/bailout_solver.dart';

const _air = GasMix();

/// A CCR dive that stops at 6 m on the low setpoint before going down past
/// the 10 m switch to the high one.
domain.DivePlan _plan() => domain.DivePlan(
  id: 'sp',
  name: 'setpoint change',
  mode: domain.PlanMode.ccr,
  problemSolvingMinutes: 0,
  setpointLow: 0.7,
  setpointHigh: 1.3,
  setpointSwitchDepth: 10,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
  tanks: const [
    DiveTank(
      id: 'dil',
      volume: 3,
      startPressure: 200,
      gasMix: _air,
      role: TankRole.diluent,
    ),
    DiveTank(
      id: 'bo',
      volume: 40,
      startPressure: 200,
      gasMix: _air,
      role: TankRole.bailout,
    ),
  ],
  segments: [
    PlanSegment.travel(
      id: 'down1',
      fromDepth: 0,
      targetDepth: 6,
      tankId: 'dil',
      gasMix: _air,
      order: 0,
      ratePerMinute: 18,
    ),
    PlanSegment.hold(
      id: 'check',
      depth: 6,
      durationMinutes: 2,
      tankId: 'dil',
      gasMix: _air,
      order: 1,
    ),
    PlanSegment.travel(
      id: 'down2',
      fromDepth: 6,
      targetDepth: 30,
      tankId: 'dil',
      gasMix: _air,
      order: 2,
      ratePerMinute: 18,
    ),
    PlanSegment.hold(
      id: 'bottom',
      depth: 30,
      durationMinutes: 20,
      tankId: 'dil',
      gasMix: _air,
      order: 3,
    ),
  ],
);

void main() {
  test('the replayed loop lines mark where the setpoint changes', () {
    final outcome = const BailoutSolver().solve(_plan())!;
    final changes = [
      for (final row in outcome.ccrRows)
        if (row.setpointChange) row.depthMeters,
    ];
    expect(changes, [30.0]);
  });

  test('a descent straight through the switch is marked too', () {
    final plan = _plan();
    final outcome = const BailoutSolver().solve(
      plan.copyWith(
        segments: [
          PlanSegment.travel(
            id: 'down',
            fromDepth: 0,
            targetDepth: 30,
            tankId: 'dil',
            gasMix: _air,
            order: 0,
            ratePerMinute: 18,
          ),
          plan.segments.last.copyWith(order: 1),
        ],
      ),
    )!;
    expect(
      [for (final row in outcome.ccrRows) (row.kind, row.setpointChange)],
      [(PlanScheduleRowKind.descent, true), (PlanScheduleRowKind.level, false)],
    );
    // A bailout has left the loop: nothing after the failure is marked.
    expect(
      outcome.worstCaseRows
          .skip(outcome.ccrRows.length)
          .any((row) => row.setpointChange),
      isFalse,
    );
  });
}
