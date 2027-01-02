import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/services/bailout_solver.dart';

import '../../helpers/planner_results.dart';

void main() {
  test('bailout tissues cover time spent at the surface', () {
    final dive = ccrWithBailoutPlan();
    final diluent = dive.tanks.first;
    const waitSeconds = 10 * 60;
    final plan = dive.copyWith(
      segments: [
        PlanSegment.hold(
          id: 'wait',
          depth: 0,
          durationMinutes: waitSeconds ~/ 60,
          tankId: diluent.id,
          gasMix: diluent.gasMix,
          order: 0,
        ),
        for (final segment in dive.segments)
          segment.copyWith(order: segment.order + 1),
      ],
    );

    final outcome = const BailoutSolver().solve(plan)!;
    final profile = outcome.tissueProfile!;
    final waiting = profile.samples
        .where((s) => s.seconds > 0 && s.seconds <= waitSeconds)
        .toList();
    expect(waiting.length, greaterThan(1));
    expect(waiting.map((s) => s.depth), everyElement(0));
    expect(waiting.last.seconds, waitSeconds);
    expect(
      waiting.last.state.compartments,
      isNot(waiting.first.state.compartments),
    );
    expect(profile.at(waitSeconds - 1).depth, 0);

    // Surface time is never a failure point: the loop fails as before.
    expect(outcome.points.first.runtimeSeconds, greaterThan(waitSeconds));
    expect(profile.bottom.seconds, outcome.worstCase.runtimeSeconds);
    expect(profile.bottom.depth, outcome.worstCase.depthMeters);
    final times = [for (final s in profile.samples) s.seconds];
    expect(times, [...times.toSet()]..sort());
  });

  test("bailout tissues name the bailout's own gradient factors (#5924)", () {
    final plan = ccrWithBailoutPlan().copyWith(
      bailoutGfLow: 90,
      bailoutGfHigh: 95,
    );
    final profile = const BailoutSolver().solve(plan)!.tissueProfile!;
    expect((profile.gfLow, profile.gfHigh), (0.9, 0.95));
  });
}
