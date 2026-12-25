import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/entities/overhead/route_entry.dart';

/// A segment of an overhead plan with what it takes over from before it
/// filled in (issue #6156).
class ResolvedSegmentRoute {
  /// The heading entered, or the one before it in the same passage.
  final double? headingDeg;

  /// The current entered or taken over, positive against the team; null when
  /// none was given up to here.
  final double? againstMetersPerMinute;

  /// The current the segment takes over when it has none of its own.
  final double? inheritedAgainst;

  /// The T the segment starts at; null in the middle of a passage.
  final String? fromJunction;

  /// Whether the current is only suggested: the first segment after a T with
  /// none of its own, on a plan with a current somewhere.
  final bool needsCurrentCheck;

  const ResolvedSegmentRoute({
    required this.headingDeg,
    required this.againstMetersPerMinute,
    required this.inheritedAgainst,
    required this.fromJunction,
    required this.needsCurrentCheck,
  });
}

/// What each of the diver's segments in [segmentOrder] carries, by id.
///
/// A current applies to every segment after it until it is changed. After a
/// T the water can differ: the suggestion is the current with which that T
/// was first reached, which in a cave whose water flows out keeps a passage
/// beyond a still loop on the main passage's current.
Map<String, ResolvedSegmentRoute> resolveRouteEntry(
  RouteEntry entry,
  List<String> segmentOrder,
) {
  final hasCurrent = entry.hasCurrent;
  final onReaching = <String, double?>{};
  final result = <String, ResolvedSegmentRoute>{};
  String? junction;
  double? heading;
  double? against;
  for (final row in entry.rows(segmentOrder)) {
    switch (row) {
      case JunctionRow(junction: RouteJunction(:final label)):
        onReaching.putIfAbsent(label, () => against);
        junction = label;
      case SegmentRow(:final segmentId):
        final own = entry.segment(segmentId);
        final start = own.startsAt;
        if (start != null && onReaching.containsKey(start)) junction = start;
        final inherited = junction == null ? against : onReaching[junction];
        heading = own.headingDeg ?? (junction == null ? heading : null);
        against = own.againstMetersPerMinute ?? inherited;
        result[segmentId] = ResolvedSegmentRoute(
          headingDeg: heading,
          againstMetersPerMinute: against,
          inheritedAgainst: inherited,
          fromJunction: junction,
          needsCurrentCheck:
              hasCurrent &&
              junction != null &&
              own.againstMetersPerMinute == null,
        );
        junction = null;
    }
  }
  return result;
}

/// [entry] without the segment [id] of [segmentOrder], for the diver who
/// deletes it. What later segments took over from it stays with them: the
/// first that would now read another heading or current gets the old one as
/// its own, and the next segment starts at the T the deleted one started at.
RouteEntry routeWithoutSegment(
  RouteEntry entry,
  String id,
  List<String> segmentOrder,
) {
  final before = resolveRouteEntry(entry, segmentOrder);
  final order = [
    for (final s in segmentOrder)
      if (s != id) s,
  ];
  var result = entry.withoutSegment(id, segmentOrder);

  final start = entry.segment(id).startsAt;
  final rows = entry.rows(segmentOrder);
  final at = rows.indexWhere((r) => r is SegmentRow && r.segmentId == id);
  if (start != null && at >= 0 && at + 1 < rows.length) {
    // Past a T the next segment starts there already.
    if (rows[at + 1] case SegmentRow(
      :final segmentId,
    ) when result.segment(segmentId).startsAt == null) {
      result = result.withSegment(
        segmentId,
        result.segment(segmentId).copyWith(startsAt: start),
      );
    }
  }

  for (final segmentId in order) {
    final was = before[segmentId]!;
    final own = result.segment(segmentId);
    final now = resolveRouteEntry(result, order)[segmentId]!;
    result = result.withSegment(
      segmentId,
      own.copyWith(
        // One never entered reads as none.
        againstMetersPerMinute:
            own.againstMetersPerMinute == null &&
                (now.againstMetersPerMinute ?? 0) !=
                    (was.againstMetersPerMinute ?? 0)
            ? was.againstMetersPerMinute ?? 0
            : null,
        headingDeg: own.headingDeg == null && now.headingDeg != was.headingDeg
            ? was.headingDeg
            : null,
      ),
    );
  }
  return result;
}

/// [entry] as the markers the route is built from: a T is a junction, a
/// segment that starts at a T turns back to it, and a change of heading or
/// current within a passage is a bend. Currents are as swum
/// ([PassageInfo.asSwum]).
///
/// The "back to" of a segment carries the segment's id, so its generated
/// return names the segment it leads to.
({PassageInfo entrance, List<RouteMarker> markers}) compileRouteEntry(
  RouteEntry entry,
  List<String> segmentOrder,
) {
  final resolved = resolveRouteEntry(entry, segmentOrder);
  PassageInfo infoOf(String id) => PassageInfo(
    headingDeg: resolved[id]!.headingDeg,
    currentMetersPerMinute: resolved[id]!.againstMetersPerMinute,
    asSwum: true,
  );
  final markers = <RouteMarker>[];
  var entrance = PassageInfo.empty;
  var after = RouteJunction.atStart;
  // The Ts reached so far, and those since the last segment.
  final known = <String>{};
  var reached = <RouteJunction>[];
  PassageInfo? before;

  void addJunctions(PassageInfo next) {
    for (final (i, j) in reached.indexed) {
      markers.add(
        RouteMarker(
          id: j.id,
          afterSegmentId: after,
          kind: RouteMarkerKind.junction,
          label: j.label,
          next: i == reached.length - 1 ? next : PassageInfo.empty,
        ),
      );
    }
  }

  for (final row in entry.rows(segmentOrder)) {
    switch (row) {
      case JunctionRow(:final junction):
        reached.add(junction);
        known.add(junction.label);
      case SegmentRow(:final segmentId):
        final info = infoOf(segmentId);
        addJunctions(info);
        final start = entry.segment(segmentId).startsAt;
        // Standing at the T already, there is nothing to swim back; one never
        // reached is left out, and the segment carries on.
        if (start != null &&
            known.contains(start) &&
            start != reached.lastOrNull?.label) {
          markers.add(
            RouteMarker(
              id: segmentId,
              afterSegmentId: after,
              kind: RouteMarkerKind.turnBack,
              label: start,
              next: info,
            ),
          );
        } else if (reached.isEmpty) {
          if (before == null) {
            entrance = info;
          } else if (before != info) {
            markers.add(
              RouteMarker(
                id: 'bend-$segmentId',
                afterSegmentId: after,
                kind: RouteMarkerKind.bend,
                label: '',
                next: info,
              ),
            );
          }
        }
        before = info;
        after = segmentId;
        reached = [];
    }
  }
  addJunctions(PassageInfo.empty);
  return (entrance: entrance, markers: markers);
}
