import 'package:uuid/uuid.dart';

import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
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

/// Namespace for the id of the segment a last "back to" is kept on.
///
/// Frozen: every device must derive the same id for the same stored plan, or
/// two devices that load and save it write the segment twice and sync keeps
/// both.
const String kLastBackToSegmentNamespace =
    'f0c0a6b5-7f0b-4b57-9d0e-5a4f1f3f7c86';

/// [plan] with its overhead route as the diver enters it since issue #6156.
///
/// Settings stored before it hold markers between the segments, whose heading
/// and current belong to the passage after them. Each segment takes the
/// heading of its passage; the first of a passage takes its current, turned
/// from "flows out" into "against" or "with" the way it was swum; a bend
/// without a heading leaves the heading of the segment after it unknown; a
/// "back to" becomes the start of the segment after it. One with no segment
/// after it is dropped where the exit passes that T itself; elsewhere, as in a
/// loop, it stays on a segment without time (see [_withLastBackTo]). A
/// junction after a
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
  // The names of the T a "back to" after the last segment led to.
  var lastBackTo = <String>{};
  SegmentRoute entered(String? segmentId) {
    final flowsOut = info.currentMetersPerMinute ?? 0;
    return SegmentRoute(
      headingDeg: info.headingDeg,
      headingUnknown: headingUnknown,
      // On a plan with a current, a passage without one had none.
      againstMetersPerMinute: hasCurrent && firstOfPassage
          ? (flowsOut != 0 && segmentId != null && _swumOut(route, segmentId)
                ? -flowsOut
                : flowsOut)
          : null,
      startsAt: startsAt,
    );
  }

  for (final segment in route.userSegments) {
    final own = entered(segment.id);
    if (!own.isEmpty) segments[segment.id] = own;
    firstOfPassage = false;
    headingUnknown = false;
    startsAt = null;
    lastBackTo = {};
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
          if (lastBackTo.isNotEmpty) lastBackTo.add(m.label);
        case RouteMarkerKind.turnBack:
          startsAt = backAt = m.label;
          // One a current barred was not swum.
          lastBackTo = {if (!route.ignoredMarkers.contains(m)) m.label};
        case RouteMarkerKind.bend:
      }
    }
  }
  final migrated = plan.copyWith(
    overhead: overhead.copyWith(
      entry: RouteEntry(junctions: junctions, segments: segments),
      markers: const [],
      entrancePassage: PassageInfo.empty,
    ),
  );
  // Flown without its route, the plan swims no way back at all.
  if (lastBackTo.isEmpty || !overheadApplies(plan)) return migrated;
  final exit = _routeOf(migrated, migrated.overhead!).exitSteps;
  if (exit.any((step) => lastBackTo.contains(step.endNode))) return migrated;
  return _withLastBackTo(migrated, route, entered(null));
}

/// [plan] with a segment without time at its end that carries [entered]: where
/// a last "back to" took the team, off the way the exit would take from the
/// segment before. Left out, the exit would come out shorter than the dive the
/// diver planned. It lies at the depth, and on the gas, that way back ended on
/// in [route], the one the older form gave.
DivePlan _withLastBackTo(
  DivePlan plan,
  OverheadRoute route,
  SegmentRoute entered,
) {
  final own = route.userSegments;
  final arrival = route.generatedAfter[own.last.id]?.lastOrNull ?? own.last;
  final stop = PlanSegment(
    id: const Uuid().v5(
      kLastBackToSegmentNamespace,
      'submersion:last-back-to:${[for (final s in own) s.id].join(',')}',
    ),
    targetDepth: arrival.targetDepth,
    durationSeconds: 0,
    tankId: arrival.tankId,
    gasMix: arrival.gasMix,
  );
  // Stored after the ways back and before the exit, which is generated under
  // the key ''.
  final exitIds = {
    for (final s in route.generatedAfter[''] ?? const <PlanSegment>[]) s.id,
  };
  final stored = [...plan.segments]..sort((a, b) => a.order.compareTo(b.order));
  final exitAt = stored.indexWhere((s) => exitIds.contains(s.id));
  final at = exitAt < 0 ? stored.length : exitAt;
  final overhead = plan.overhead!;
  return plan.copyWith(
    segments: [
      for (final (i, s) in [
        ...stored.take(at),
        stop,
        ...stored.skip(at),
      ].indexed)
        s.copyWith(order: i),
    ],
    overhead: overhead.copyWith(
      entry: overhead.route.withSegment(stop.id, entered),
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
///
/// Nor can it name a T at the entrance. Where the team comes back to one, its
/// marker is written without a label, which no older build reads: rather than
/// plan a dive without that way back, it keeps the stored ways back and exit
/// as the diver's own segments and lets go of the overhead settings (see
/// [withStoredOverheadCacheKept]).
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
  // Only a plan flown with its route stores the ways back an older build then
  // keeps.
  final unnamed = overheadApplies(plan)
      ? {
          for (final m in compiled.markers)
            if (m.afterSegmentId == RouteJunction.atStart) m.label,
        }
      : const <String>{};
  return overhead.copyWith(
    entrancePassage: stored(
      atStart?.next ?? compiled.entrance,
      order.firstOrNull,
    ),
    markers: [
      for (final m in compiled.markers)
        if (m.afterSegmentId != RouteJunction.atStart)
          m.copyWith(
            label: unnamed.contains(m.label) ? '' : null,
            next: stored(m.next, next[m.afterSegmentId]),
          ),
    ],
  );
}
