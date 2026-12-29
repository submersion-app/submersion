import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/services/contingency_service.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_plan_segments.dart';
import 'package:submersion/features/planner/domain/services/range_table_service.dart';

const _air = GasMix(o2: 21);

PlanSegment _seg(String id, int order, double depth, int seconds) =>
    PlanSegment(
      id: id,
      targetDepth: depth,
      durationSeconds: seconds,
      tankId: 't',
      gasMix: _air,
      order: order,
    );

/// An overhead plan with its generated exit in place, as the editor builds
/// it for the range table and the contingencies (issue #5534).
domain.DivePlan _cave(
  List<PlanSegment> segments, {
  PassageInfo entrance = PassageInfo.empty,
}) => withOverheadSegments(
  domain.DivePlan(
    id: 'p',
    name: 'Cave',
    mode: domain.PlanMode.oc,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
    tanks: const [
      DiveTank(
        id: 't',
        volume: 24,
        startPressure: 220,
        gasMix: _air,
        role: TankRole.backGas,
      ),
    ],
    segments: segments,
    overhead: PlanOverhead(entrancePassage: entrance),
  ),
);

void main() {
  test('the bottom a contingency lengthens is on the way in', () {
    // The way in ends on a flat leg shallower than its deepest point: on
    // its own that is no bottom, so no '+time' variant can lengthen it. The
    // exit, which goes back down, must not make it one.
    final plan = _cave([
      _seg('down', 0, 30, 180),
      _seg('up', 1, 20, 120),
      _seg('along', 2, 20, 600),
    ]);

    expect(const ContingencyService().canLengthen(plan), isFalse);
  });

  test('the range table measures the bottom on the way in', () {
    // A 6 min bottom with a current flowing in: the exit swims it back in
    // 12 min. A cell taking 10 min off would leave the way in's bottom
    // below zero.
    final plan = _cave([
      _seg('down', 0, 30, 180),
      _seg('bottom', 1, 30, 360),
    ], entrance: const PassageInfo(currentMetersPerMinute: -5));
    expect(
      plan.segments.map((s) => s.durationSeconds),
      containsAll([360, 720]),
    );

    final table = const RangeTableService().compute(
      plan,
      depthDeltas: const [0],
      timeDeltas: const [-10, -5, 0],
    );

    expect(table.cells.single[0], isNull);
    expect(table.cells.single[1], isNotNull);
  });
}
