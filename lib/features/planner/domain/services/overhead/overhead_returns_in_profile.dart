import 'package:submersion/features/dive_planner/domain/entities/plan_result.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    show PlanMode;
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/entities/overhead/route_entry.dart';
import 'package:submersion/features/planner/domain/services/overhead/route_entry_resolver.dart';

/// Where an overhead plan's generated returns sit in the profile (issue
/// #5534).
extension OverheadReturnsInProfile on DivePlanState {
  /// Whether the profile has the planner's returns from side passages
  /// between the diver's segments: then the chart's time no longer matches
  /// [segments], and its waypoints are edited in the segment list only. A
  /// segment that starts at a T not reached before it has no return, nor has
  /// one that starts where the team already is, as the first segment always
  /// does.
  bool get overheadReturnsInProfile {
    final o = overhead;
    if (o == null || !o.enabled || mode != PlanMode.oc || mission != null) {
      return false;
    }
    final order = [for (final s in segments) s.id];
    final reached = <String>{};
    for (final m in compileRouteEntry(o.route, order).markers) {
      switch (m.kind) {
        case RouteMarkerKind.junction:
          reached.add(m.label);
        case RouteMarkerKind.turnBack:
          if (m.afterSegmentId != RouteJunction.atStart &&
              reached.contains(m.label)) {
            return true;
          }
        case RouteMarkerKind.bend:
      }
    }
    return false;
  }
}
