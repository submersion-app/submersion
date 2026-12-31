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
        heading = own.headingUnknown
            ? null
            : own.headingDeg ?? (junction == null ? heading : null);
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
/// its own, and the next segment starts where it would have without the
/// deleted one (see [_withoutPassage]).
RouteEntry routeWithoutSegment(
  RouteEntry entry,
  String id,
  List<String> segmentOrder,
) => _keepingTakenOver(
  _withoutPassage(entry, id, segmentOrder),
  resolveRouteEntry(entry, segmentOrder),
  [
    for (final s in segmentOrder)
      if (s != id) s,
  ],
);

/// [entry] without the segment [id] of [segmentOrder], whose time the next
/// segment takes over, for the diver who removes a waypoint in the chart.
///
/// The merged segment starts where the removed one did and is swum in one, so
/// what lay between the two is gone. Where that leaves a choice, the way out
/// must not come out too short: a T first reached there is reached at the end
/// of the merged segment, one that only closed a loop closes it no more, and
/// of the two currents the one with the longer way back at the team [pace]
/// stays. Without a next segment the time goes too, as in
/// [routeWithoutSegment].
RouteEntry routeWithSegmentMerged(
  RouteEntry entry,
  String id,
  List<String> segmentOrder, {
  required double pace,
}) {
  final rows = entry.rows(segmentOrder);
  final at = rows.indexWhere((r) => r is SegmentRow && r.segmentId == id);
  final nextAt = rows.indexWhere((r) => r is SegmentRow, at + 1);
  if (at < 0 || nextAt < 0) return routeWithoutSegment(entry, id, segmentOrder);

  final next = (rows[nextAt] as SegmentRow).segmentId;
  final known = entry.labelsBefore(id, segmentOrder);
  final moved = [
    for (final t in rows.sublist(at + 1, nextAt).cast<JunctionRow>())
      if (!known.contains(t.junction.label)) t,
  ];
  final after = rows.sublist(nextAt + 1);
  final nextEnds = after.takeWhile((r) => r is JunctionRow).length;
  final joined = entry.withRows([
    ...rows.sublist(0, at),
    rows[nextAt],
    ...moved,
    // The next one can end at the same T by a loop that is gone now.
    for (final (i, row) in after.indexed)
      if (i >= nextEnds ||
          !moved.any(
            (t) => t.junction.label == (row as JunctionRow).junction.label,
          ))
        row,
  ]);

  final before = resolveRouteEntry(entry, segmentOrder);
  final (gone, kept) = (before[id]!, before[next]!);
  final (goneOwn, keptOwn) = (entry.segment(id), entry.segment(next));
  final goneAgainst = gone.againstMetersPerMinute ?? 0;
  final keptAgainst = kept.againstMetersPerMinute ?? 0;
  final takesGone = _longerWayBack(goneAgainst, keptAgainst, pace);
  // One current for both is entered on either of them.
  final own = takesGone
      ? goneOwn.againstMetersPerMinute
      : goneAgainst == keptAgainst
      ? keptOwn.againstMetersPerMinute ?? goneOwn.againstMetersPerMinute
      : keptOwn.againstMetersPerMinute;
  return _keepingTakenOver(
    joined.withSegment(
      next,
      keptOwn.copyWith(
        startsAt: goneOwn.startsAt,
        clearStartsAt: goneOwn.startsAt == null,
        againstMetersPerMinute: own,
        clearCurrent: own == null,
      ),
    ),
    {
      ...before,
      next: ResolvedSegmentRoute(
        headingDeg: kept.headingDeg,
        againstMetersPerMinute: takesGone ? goneAgainst : keptAgainst,
        inheritedAgainst: gone.inheritedAgainst,
        fromJunction: gone.fromJunction,
        needsCurrentCheck: gone.needsCurrentCheck,
      ),
    },
    [
      for (final s in segmentOrder)
        if (s != id) s,
    ],
  );
}

/// Whether a passage swum with the current [a] takes longer back than one
/// with [b], both positive against the team, for a team swimming at [pace]:
/// one it cannot beat bars the way, else the way back is the longer the more
/// the current helped on the way in.
bool _longerWayBack(double a, double b, double pace) {
  final aBars = a.abs() >= pace;
  final bBars = b.abs() >= pace;
  return aBars == bBars ? a < b : aBars;
}

/// [without], which holds the segments [order], with what they took over
/// [before] it was changed kept: the first that would now read another heading
/// or current gets the old one as its own.
RouteEntry _keepingTakenOver(
  RouteEntry without,
  Map<String, ResolvedSegmentRoute> before,
  List<String> order,
) {
  var result = without;

  for (final segmentId in order) {
    final was = before[segmentId]!;
    final own = result.segment(segmentId);
    final now = resolveRouteEntry(result, order)[segmentId]!;
    final turned = own.headingDeg == null && now.headingDeg != was.headingDeg;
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
        headingDeg: turned ? was.headingDeg : null,
        headingUnknown: turned && was.headingDeg == null ? true : null,
      ),
    );
  }
  return result;
}

/// [entry] without the segment [id], the route after it joined on again.
///
/// The Ts after a segment say where it led. Without it a new T is where the
/// segment started, and one that only closed a loop goes with the passage that
/// closed it: left behind, it would join two places the team swam between. The
/// next segment starts where it did, at the last of these.
RouteEntry _withoutPassage(
  RouteEntry entry,
  String id,
  List<String> segmentOrder,
) {
  final result = entry.withoutSegment(id, segmentOrder);
  final rows = entry.rows(segmentOrder);
  final at = rows.indexWhere((r) => r is SegmentRow && r.segmentId == id);
  if (at < 0) return result;
  final earlier = rows.sublist(0, at);
  final ended = [
    ...rows.skip(at + 1).takeWhile((r) => r is JunctionRow).cast<JunctionRow>(),
  ];
  final later = rows.sublist(at + 1 + ended.length);
  int rowOf(String label) =>
      earlier.indexWhere((r) => r is JunctionRow && r.junction.label == label);

  final start = entry.segment(id).startsAt;
  final startRow = start == null ? -1 : rowOf(start);
  // It carried on in the passage of the segment before, which still leads to
  // the Ts after it.
  if (startRow < 0 && ended.isNotEmpty && earlier.lastOrNull is SegmentRow) {
    return result;
  }

  // The row the team stands at, and the new Ts that belong right after it.
  var place = startRow < 0 ? earlier.length - 1 : startRow;
  final placed = <int, List<JunctionRow>>{};
  for (final t in ended) {
    final known = rowOf(t.junction.label);
    if (known < 0) {
      placed.putIfAbsent(place, () => []).add(t);
    } else {
      place = known;
    }
  }
  final joined = result.withRows([
    ...?placed[-1],
    for (final (i, row) in earlier.indexed) ...[row, ...?placed[i]],
    ...later,
  ]);
  final next = later.firstOrNull;
  if (next is! SegmentRow || joined.segment(next.segmentId).startsAt != null) {
    return joined;
  }
  // At the last row the next segment is there without saying so.
  final from = start == null && place == earlier.length - 1
      ? null
      : ended.lastOrNull?.junction.label ?? start;
  return joined.withSegment(
    next.segmentId,
    joined.segment(next.segmentId).copyWith(startsAt: from),
  );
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
  PassageInfo infoOf(String id, {bool headingUnknown = false}) => PassageInfo(
    headingDeg: resolved[id]!.headingDeg,
    currentMetersPerMinute: resolved[id]!.againstMetersPerMinute,
    asSwum: true,
    headingUnknown: headingUnknown,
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
          } else if (before != info ||
              entry.segment(segmentId).headingUnknown) {
            markers.add(
              RouteMarker(
                id: 'bend-$segmentId',
                afterSegmentId: after,
                kind: RouteMarkerKind.bend,
                label: '',
                next: infoOf(
                  segmentId,
                  headingUnknown: entry.segment(segmentId).headingUnknown,
                ),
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
