import 'package:submersion/features/dive_planner/domain/entities/plan_result.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    show PlanMode;
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';

/// Where an overhead plan's generated returns sit in the profile (issue
/// #5534).
extension OverheadReturnsInProfile on DivePlanState {
  /// Whether the profile has the planner's returns from side passages
  /// between the diver's segments: then the chart's time no longer matches
  /// [segments], and its waypoints are edited in the segment list only. A
  /// "back to" after a segment the plan no longer has puts nothing there,
  /// and neither does one no junction before it leads to, which the route
  /// ignores.
  bool get overheadReturnsInProfile {
    final o = overhead;
    if (o == null || !o.enabled || mode != PlanMode.oc || mission != null) {
      return false;
    }
    final index = {for (final (i, s) in segments.indexed) s.id: i};
    // Where a marker lies along the way in: by its segment, then by its
    // place among the markers on that segment.
    (int, int)? place(RouteMarker m) => switch (index[m.afterSegmentId]) {
      final at? => (at, o.markers.indexOf(m)),
      null => null,
    };
    bool before((int, int) a, (int, int) b) =>
        a.$1 < b.$1 || (a.$1 == b.$1 && a.$2 < b.$2);
    return o.markers.any((m) {
      if (m.kind != RouteMarkerKind.turnBack) return false;
      final at = place(m);
      if (at == null) return false;
      return o.markers.any((j) {
        if (j.kind != RouteMarkerKind.junction || j.label != m.label) {
          return false;
        }
        final jAt = place(j);
        return jAt != null && before(jAt, at);
      });
    });
  }
}
