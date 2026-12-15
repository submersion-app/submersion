import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/services/dive_plan_state_mapper.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_marker_chips.dart';

/// The junction names the marker editor offers (issue #5534): those the
/// route has reached by the marker, which reads one segment's markers in
/// list order.
const _air = GasMix(o2: 21);

PlanSegment _seg(String id, int order) => PlanSegment(
  id: id,
  targetDepth: 15,
  durationSeconds: 300,
  tankId: 'back',
  gasMix: _air,
  order: order,
);

RouteMarker _marker(String id, String after, RouteMarkerKind kind, String l) =>
    RouteMarker(id: id, afterSegmentId: after, kind: kind, label: l);

void main() {
  final state = stateFromDivePlan(
    domain.DivePlan(
      id: 'cave',
      name: 'Cave',
      tanks: const [DiveTank(id: 'back', volume: 24, gasMix: _air)],
      segments: [_seg('s1', 0), _seg('s2', 1), _seg('s3', 2)],
      overhead: PlanOverhead(
        markers: [
          _marker('t1', 's1', RouteMarkerKind.junction, 'T1'),
          _marker('back', 's2', RouteMarkerKind.turnBack, 'T1'),
          _marker('t2', 's2', RouteMarkerKind.junction, 'T2'),
          _marker('t3', 's3', RouteMarkerKind.junction, 'T3'),
        ],
      ),
      createdAt: DateTime.utc(2026, 12, 14),
      updatedAt: DateTime.utc(2026, 12, 14),
    ),
  );

  test('a marker being edited is offered only the junctions before it', () {
    // T2 is listed after the "back to" on the same segment: the route has
    // not reached it there.
    expect(knownJunctionLabels(state, 's2', except: 'back'), ['T1']);
  });

  test('a new marker goes last on its segment, so it is offered them all', () {
    expect(knownJunctionLabels(state, 's2'), ['T1', 'T2']);
  });

  test('a junction after the segment is never offered', () {
    expect(knownJunctionLabels(state, 's1'), ['T1']);
  });
}
