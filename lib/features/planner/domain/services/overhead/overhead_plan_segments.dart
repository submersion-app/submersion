import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart';

/// The descent rate the planner flies a rate-split segment with when the
/// plan sets none, metres per minute.
const _defaultDescentRate = 18.0;

/// The ascent rate the planner flies a rate-split segment with when the
/// plan sets none, metres per minute.
const _defaultAscentRate = 9.0;

/// Whether [plan] is planned as an overhead dive (issue #5534): settings
/// switched on, open circuit (D13) and no DPV mission (D14).
bool overheadApplies(domain.DivePlan plan) {
  final overhead = plan.overhead;
  return overhead != null &&
      overhead.enabled &&
      plan.mode == domain.PlanMode.oc &&
      plan.mission == null;
}

/// The route of [plan] when it is an overhead plan, else null.
OverheadRoute? overheadRouteFor(domain.DivePlan plan) {
  if (!overheadApplies(plan)) return null;
  return OverheadRoute.build(
    segments: plan.segments,
    overhead: plan.overhead!,
    plan: plan,
    descentRate: plan.descentRate ?? _defaultDescentRate,
    ascentRate: plan.ascentRate ?? _defaultAscentRate,
  );
}

/// [plan] with the segments the planner generates for an overhead plan: the
/// returns from side passages and the exit, after the diver's own. Any
/// generated segments already in [plan] are replaced; a plan that is not an
/// overhead plan loses them. The exit's final climb follows its passage up
/// to [climbFloorMeters] (see [OverheadRoute.segmentsClimbingTo]).
domain.DivePlan withOverheadSegments(
  domain.DivePlan plan, {
  double climbFloorMeters = 0,
}) {
  final route = overheadRouteFor(plan);
  if (route != null) {
    return plan.copyWith(segments: route.segmentsClimbingTo(climbFloorMeters));
  }
  if (!plan.segments.any(isOverheadGeneratedSegment)) return plan;
  return plan.copyWith(segments: withoutOverheadSegments(plan.segments));
}

/// [segments] sorted by order, without the ones the planner generated. When
/// any were dropped, the rest are renumbered in order; otherwise their
/// order values are kept as they are.
List<PlanSegment> withoutOverheadSegments(List<PlanSegment> segments) {
  final own = [
    for (final s in segments)
      if (!isOverheadGeneratedSegment(s)) s,
  ]..sort((a, b) => a.order.compareTo(b.order));
  if (own.length == segments.length) return own;
  return [for (var i = 0; i < own.length; i++) own[i].copyWith(order: i)];
}
