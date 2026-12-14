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

/// The route of [plan] when it is an overhead plan, else null. The engine
/// passes the [descentRate] and [ascentRate] it flies with, the diver's
/// settings filling what the plan leaves open; without them the plan's own
/// or the planner's defaults apply.
OverheadRoute? overheadRouteFor(
  domain.DivePlan plan, {
  double? descentRate,
  double? ascentRate,
}) {
  if (!overheadApplies(plan)) return null;
  return OverheadRoute.build(
    segments: plan.segments,
    overhead: plan.overhead!,
    plan: plan,
    descentRate: descentRate ?? plan.descentRate ?? _defaultDescentRate,
    ascentRate: ascentRate ?? plan.ascentRate ?? _defaultAscentRate,
  );
}

/// [plan] with the segments the planner generates for an overhead plan: the
/// returns from side passages and the exit, after the diver's own. Any
/// generated segments already in [plan] are replaced; a plan that is not an
/// overhead plan loses them. The exit's final climb follows its passage up
/// to [climbFloorMeters] (see [OverheadRoute.segmentsClimbingTo]). By
/// default the stored exit ends at the foot of that climb, as the dive
/// leaves it before the engine knows whether a stop is owed: only the
/// engine follows the climb, up to the first stop or to the surface, so a
/// stored plan never shows an ascent through a ceiling. The stored segments
/// are a cache: the engine rebuilds them on every computation at the rates
/// it flies with, which the diver's settings can change. A caller that knows
/// those rates passes [descentRate] and [ascentRate], so the segments match
/// what the engine flies; without them the plan's own or the planner's
/// defaults apply (see [overheadRouteFor]).
domain.DivePlan withOverheadSegments(
  domain.DivePlan plan, {
  double climbFloorMeters = double.infinity,
  double? descentRate,
  double? ascentRate,
}) {
  final route = overheadRouteFor(
    plan,
    descentRate: descentRate,
    ascentRate: ascentRate,
  );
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

/// The generated segment id [id] renamed for the plan [planId]: the same
/// piece of the exit (`-exit-n`) or of a return (`-back-<marker id>-n`)
/// under this plan's own prefix, so it stays generated and a return keeps
/// its marker; null when [id] names no such piece. A plan id is a UUID, so
/// the first `-exit-` or `-back-` after the prefix starts the piece.
String? overheadSegmentIdFor(String id, String planId) {
  if (!id.startsWith(overheadSegmentIdPrefix)) return null;
  final rest = id.substring(overheadSegmentIdPrefix.length);
  final starts = [
    for (final piece in const ['-exit-', '-back-'])
      if (rest.indexOf(piece) case final at when at > 0) at,
  ];
  if (starts.isEmpty) return null;
  final at = starts.reduce((a, b) => a < b ? a : b);
  return '$overheadSegmentIdPrefix$planId${rest.substring(at)}';
}
