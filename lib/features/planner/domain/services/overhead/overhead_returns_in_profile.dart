import 'package:submersion/features/dive_planner/domain/entities/plan_result.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    show PlanMode;
import 'package:submersion/features/planner/domain/services/dive_plan_state_mapper.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart'
    show isOverheadGeneratedSegment;

/// Where an overhead plan's generated returns sit in the profile (issue
/// #5534).
extension OverheadReturnsInProfile on DivePlanState {
  /// Whether the profile has the planner's returns from side passages
  /// between the diver's segments: then the chart's time no longer matches
  /// [segments], and its waypoints are edited in the segment list only. A
  /// segment that starts at a T not reached before it has no return, nor has
  /// one that starts where the team already is, as the first segment always
  /// does, or one whose way back a current bars.
  bool get overheadReturnsInProfile {
    final o = overhead;
    if (o == null || !o.enabled || mode != PlanMode.oc || mission != null) {
      return false;
    }
    // The chart asks on every pointer move, and most routes have no such
    // start: only the others need the route built to tell.
    if (o.route.segments.values.every((s) => s.startsAt == null)) return false;
    var returned = false;
    for (final segment in divePlanFromState(this).segments) {
      if (!isOverheadGeneratedSegment(segment)) {
        if (returned) return true;
      } else if (segment.durationSeconds > 0) {
        returned = true;
      }
    }
    return false;
  }
}
