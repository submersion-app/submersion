import 'package:uuid/uuid.dart';

import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart';

/// The descent rate the planner flies a rate-split segment with when the
/// plan sets none, metres per minute.
const overheadDefaultDescentRate = 18.0;

/// The ascent rate the planner flies a rate-split segment with when the
/// plan sets none, metres per minute.
const overheadDefaultAscentRate = 9.0;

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
    descentRate: descentRate ?? plan.descentRate ?? overheadDefaultDescentRate,
    ascentRate: ascentRate ?? plan.ascentRate ?? overheadDefaultAscentRate,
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

/// The generated segments of [plan] named for another plan, as a copy made
/// outside duplicating carries them, whether or not that plan still holds
/// their ids: they are [plan]'s cache.
Set<String> foreignOverheadSegmentIds(domain.DivePlan plan) {
  final own = '$overheadSegmentIdPrefix${plan.id}-';
  return {
    for (final s in plan.segments)
      if (isOverheadGeneratedSegment(s) && !s.id.startsWith(own)) s.id,
  };
}

/// New ids for the segments of [plan] whose id another plan holds
/// ([taken]) or that are named for another plan ([foreign]), by old id.
///
/// A generated segment is never given a plain new id, which would make it
/// the diver's own: it is renamed under [plan]'s id, as built, at the rates
/// its caller resolved, a return keeping its marker. Its own id when
/// another plan holds that, or one naming no piece of the route, gives way
/// to a fresh generated id, still kept as built: rebuilding the cache would
/// use the planner's default rates. A renamed id that [heldElsewhere]
/// reports another plan holds, or that [plan] already carries, gets a fresh
/// one too.
Future<Map<String, String>> segmentIdRenames(
  domain.DivePlan plan, {
  required Set<String> taken,
  required Set<String> foreign,
  required String Function() newId,
  required Future<Set<String>> Function(List<String> ids) heldElsewhere,
}) async {
  final ownGenerated = '$overheadSegmentIdPrefix${plan.id}-';
  String freshGenerated() => '$ownGenerated${newId()}';
  final renames = <String, String>{};
  for (final s in plan.segments) {
    if (!taken.contains(s.id) && !foreign.contains(s.id)) continue;
    if (!isOverheadGeneratedSegment(s)) {
      renames[s.id] = newId();
      continue;
    }
    final renamed = overheadSegmentIdFor(s.id, plan.id);
    renames[s.id] = renamed == null || renamed == s.id
        ? freshGenerated()
        : renamed;
  }
  final renamedIds = [
    for (final MapEntry(:key, :value) in renames.entries)
      if (value.startsWith(ownGenerated) && value != key) value,
  ];
  final held = renamedIds.isEmpty
      ? const <String>{}
      : await heldElsewhere(renamedIds);
  final used = {
    for (final s in plan.segments)
      if (!renames.containsKey(s.id)) s.id,
  };
  for (final s in plan.segments) {
    final id = renames[s.id];
    if (id == null) continue;
    if (held.contains(id) || !used.add(id)) {
      final fresh = freshGenerated();
      renames[s.id] = fresh;
      used.add(fresh);
    }
  }
  return renames;
}

/// Namespace for the ids a stored exit kept as the diver's own takes.
///
/// Frozen: every device must derive the same id for the same stored row, or
/// two devices that load and save the plan write the exit twice and sync
/// keeps both.
const String kKeptOverheadSegmentNamespace =
    'c3fa1594-0769-4a8a-bb98-e629a6910ac9';

/// [plan] as stored, its overhead settings read whole or not ([whole]). A
/// stored plan whose settings this build cannot read whole, as a newer build
/// or a damaged sync can leave, cannot rebuild the exit it stores: those
/// segments become the diver's own, under ids derived from their stored
/// ones, and the settings are dropped, as switching them on would add a
/// second exit (issue #5534). Rebuilt from settings read in part, or none,
/// the next save would drop or change the way out.
domain.DivePlan withStoredOverheadCacheKept(
  domain.DivePlan plan, {
  required bool whole,
}) {
  if (whole || !plan.segments.any(isOverheadGeneratedSegment)) return plan;
  return plan.copyWith(
    clearOverhead: true,
    segments: [
      for (final s in plan.segments)
        isOverheadGeneratedSegment(s)
            ? s.copyWith(
                id: const Uuid().v5(
                  kKeptOverheadSegmentNamespace,
                  'submersion:kept-overhead-segment:${s.id}',
                ),
              )
            : s,
    ],
  );
}
