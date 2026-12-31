import 'package:submersion/features/planner/domain/entities/dive_plan.dart';
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/entities/overhead/route_entry.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_plan_segments.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart';
import 'package:submersion/features/planner/domain/services/overhead/route_entry_resolver.dart';

OverheadRoute _routeOf(DivePlan plan, PlanOverhead overhead) =>
    OverheadRoute.build(
      segments: plan.segments,
      overhead: overhead,
      plan: plan,
      descentRate: plan.descentRate ?? overheadDefaultDescentRate,
      ascentRate: plan.ascentRate ?? overheadDefaultAscentRate,
    );

/// Whether the passage the segment [id] lies in was swum towards the
/// entrance, where a current that flows out is with the team.
bool _swumOut(OverheadRoute route, String id) {
  final index = route.passageOfSegment[id];
  return index != null &&
      route.passages.any((p) => p.index == index && p.swumOut);
}

/// [plan] with its overhead route as the diver enters it since issue #6156.
///
/// Settings stored before it hold markers between the segments, whose heading
/// and current belong to the passage after them. Each segment takes the
/// heading of its passage; the first of a passage takes its current, turned
/// from "flows out" into "against" or "with" the way it was swum; a bend
/// without a heading leaves the heading of the segment after it unknown; a
/// "back to" becomes the start of the segment after it. One with no segment
/// after it is dropped: the exit swims that way back itself. A junction after a
/// "back to" on the same segment is another name for the T that led to: a new
/// one is placed there, and one known from elsewhere is only where the next
/// segment starts, as the team swam no way between the two. Settings that
/// already hold a [RouteEntry] are left as they are.
///
/// The result depends on the stored plan alone, so two devices that migrate
/// it agree.
DivePlan withRouteEntry(DivePlan plan) {
  final overhead = plan.overhead;
  if (overhead == null || overhead.entry != null) return plan;
  final route = _routeOf(plan, overhead);
  final hasCurrent = overhead.hasCurrent;
  final junctions = <RouteJunction>[];
  final segments = <String, SegmentRoute>{};
  var info = overhead.entrancePassage;
  var firstOfPassage = true;
  var headingUnknown = false;
  String? startsAt;
  final reached = <String>{};
  for (final segment in route.userSegments) {
    final flowsOut = info.currentMetersPerMinute ?? 0;
    final entered = SegmentRoute(
      headingDeg: info.headingDeg,
      headingUnknown: headingUnknown,
      // On a plan with a current, a passage without one had none.
      againstMetersPerMinute: hasCurrent && firstOfPassage
          ? (flowsOut != 0 && _swumOut(route, segment.id)
                ? -flowsOut
                : flowsOut)
          : null,
      startsAt: startsAt,
    );
    if (!entered.isEmpty) segments[segment.id] = entered;
    firstOfPassage = false;
    headingUnknown = false;
    startsAt = null;
    // The T the team is back at after this segment, by a "back to".
    String? backAt;
    for (final m in overhead.markers) {
      if (m.afterSegmentId != segment.id) continue;
      if (m.kind == RouteMarkerKind.turnBack && !reached.contains(m.label)) {
        // The route left such a marker out and stayed in its passage. The
        // start is kept, so the segment says that its T is never reached,
        // unless one beside it led to a T that is.
        startsAt ??= m.label;
        continue;
      }
      info = m.next;
      firstOfPassage = true;
      headingUnknown =
          m.kind == RouteMarkerKind.bend && m.next.headingDeg == null;
      switch (m.kind) {
        case RouteMarkerKind.junction:
          final isNew = reached.add(m.label);
          if (backAt == null) {
            junctions.add(
              RouteJunction(
                id: m.id,
                afterSegmentId: segment.id,
                label: m.label,
              ),
            );
            continue;
          }
          if (isNew) {
            final at = junctions.indexWhere((j) => j.label == backAt);
            junctions.insert(
              at + 1,
              RouteJunction(
                id: m.id,
                afterSegmentId: junctions[at].afterSegmentId,
                label: m.label,
              ),
            );
          }
          startsAt = backAt = m.label;
        case RouteMarkerKind.turnBack:
          startsAt = backAt = m.label;
        case RouteMarkerKind.bend:
      }
    }
  }
  return plan.copyWith(
    overhead: overhead.copyWith(
      entry: RouteEntry(junctions: junctions, segments: segments),
      markers: const [],
      entrancePassage: PassageInfo.empty,
    ),
  );
}

/// The overhead settings of [plan] as stored and written to a file: the route
/// entry, and beside it the markers it stands for in the form older builds
/// read, so a device not updated yet still plans what the diver swims. Such a
/// build drops the entry when it saves, and its markers are migrated again.
///
/// The ways back it computes itself, and can come out with another run time
/// and gas need: it retraces the last way to a T and exits by the shortest
/// time, while this build takes the least gas for both. The older form names
/// only the T, not the way to it, so the two cannot be made to agree.
PlanOverhead? overheadForStorage(DivePlan plan) {
  final overhead = plan.overhead;
  final entry = overhead?.entry;
  if (overhead == null || entry == null) return overhead;
  final route = _routeOf(plan, overhead);
  final order = [for (final s in route.userSegments) s.id];
  final compiled = compileRouteEntry(entry, order);
  PassageInfo stored(PassageInfo info, String? segmentId) {
    final against = info.currentMetersPerMinute;
    return PassageInfo(
      headingDeg: info.headingDeg,
      currentMetersPerMinute: against == null || against == 0
          ? null
          : segmentId != null && _swumOut(route, segmentId)
          ? -against
          : against,
    );
  }

  final next = {
    for (var i = 0; i + 1 < order.length; i++) order[i]: order[i + 1],
  };
  // The older form has no place for a T before the first segment, but the
  // passage it leads into is the one from the entrance.
  final atStart = compiled.markers
      .where((m) => m.afterSegmentId == RouteJunction.atStart)
      .lastOrNull;
  return overhead.copyWith(
    entrancePassage: stored(
      atStart?.next ?? compiled.entrance,
      order.firstOrNull,
    ),
    markers: [
      for (final m in compiled.markers)
        if (m.afterSegmentId != RouteJunction.atStart)
          m.copyWith(next: stored(m.next, next[m.afterSegmentId])),
    ],
  );
}
