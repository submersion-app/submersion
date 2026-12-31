import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/services/bailout_solver.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/domain/services/schedule_minutes.dart';
import 'package:submersion/features/planner/presentation/chart/plan_stop_tags.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';

const _air = GasMix(o2: 21);

/// 40 m for 25 min on air in [mode], with [extra] cylinders.
domain.DivePlan _plan(domain.PlanMode mode, List<DiveTank> extra) =>
    domain.DivePlan(
      id: 'minutes',
      name: 'minutes',
      mode: mode,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
      tanks: [
        DiveTank(
          id: 'main',
          volume: 11.1,
          startPressure: 200,
          gasMix: _air,
          role: mode == domain.PlanMode.ccr
              ? TankRole.diluent
              : TankRole.backGas,
        ),
        ...extra,
      ],
      segments: [
        PlanSegment.travel(
          id: 'down',
          fromDepth: 0,
          targetDepth: 40,
          ratePerMinute: 18,
          tankId: 'main',
          gasMix: _air,
          order: 0,
        ),
        PlanSegment.hold(
          id: 'bottom',
          depth: 40,
          durationMinutes: 25,
          tankId: 'main',
          gasMix: _air,
          order: 1,
        ),
      ],
    );

String _metres(double m) => '${m.round()}m';

void main() {
  test('a stop tag shows the runtime table minutes', () {
    final plan = _plan(domain.PlanMode.oc, const [
      DiveTank(
        id: 'ean50',
        volume: 7,
        startPressure: 200,
        gasMix: GasMix(o2: 50),
        role: TankRole.deco,
      ),
    ]);
    final outcome = const PlanEngine().compute(plan);
    final series = buildCanvasSeries(
      plan: plan,
      outcome: outcome,
      config: const PlanEngineConfig(),
    );

    final tags = planStopTags(series: series, formatDepth: _metres);

    expect(tags.map((t) => t.label), ['12m 2′', '9m 2′', '6m 5′', '3m 9′']);
    expect(
      tags.fold(0, (sum, tag) => sum + tag.marker.minutes),
      planScheduleMinutes(outcome).deco,
    );
  });

  test("the bailout's tags add up to its Deco", () {
    final plan = _plan(domain.PlanMode.ccr, const [
      DiveTank(
        id: 'bo',
        volume: 11.1,
        startPressure: 200,
        gasMix: _air,
        role: TankRole.bailout,
      ),
    ]);
    final bailout = const BailoutSolver().solve(plan)!;
    final series = buildBailoutCanvasSeries(bailout);

    final tags = planStopTags(series: series, formatDepth: _metres);

    // The default problem-solving hold (#5628) loads the tissues before
    // the ascent; it is no stop and carries no tag.
    expect(tags.map((t) => t.label), ['12m 3′', '9m 3′', '6m 7′', '3m 16′']);
    expect(
      tags.fold(0, (sum, tag) => sum + tag.marker.minutes),
      bailoutScheduleMinutes(bailout).deco,
    );
  });
}
