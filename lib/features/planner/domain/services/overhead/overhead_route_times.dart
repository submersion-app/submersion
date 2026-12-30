import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart';

/// What a point of the route the team passes is.
enum RouteWaypointKind { junction, bend }

/// A junction or bend the team passes, and when: for the deco schedule,
/// which marks where the direction changes (#5540).
class RouteWaypoint {
  final RouteWaypointKind kind;

  /// The junction's label; empty for a bend.
  final String label;

  /// The heading the team swims on in from here, when the diver gave one;
  /// null on the way back and in the exit.
  final double? headingDeg;

  /// Run time, seconds from the start of the dive.
  final int seconds;

  /// Whether the exit passes it, rather than the way in.
  final bool onExit;

  const RouteWaypoint({
    required this.kind,
    required this.label,
    required this.headingDeg,
    required this.seconds,
    required this.onExit,
  });
}

/// The run time of an overhead route: when the team is in each passage,
/// and when it passes each junction and bend (#5540).
extension OverheadRouteTimes on OverheadRoute {
  /// Each passage's stretches of run time, by passage index: when the way
  /// in swims it, the planner's returns included, and when the exit does.
  /// For the shared hover of the route sketch (#5540).
  Map<int, List<({int start, int end})>> get passageSpans {
    final spans = <int, List<({int start, int end})>>{};
    void add(int index, int start, int end) {
      if (end <= start) return;
      final list = spans.putIfAbsent(index, () => []);
      // Pieces of one passage swum back to back are one stretch.
      if (list.isNotEmpty && list.last.end == start) {
        list[list.length - 1] = (start: list.last.start, end: end);
      } else {
        list.add((start: start, end: end));
      }
    }

    for (final piece in wayIn) {
      add(
        piece.step.passage.index,
        piece.startSeconds,
        piece.startSeconds + piece.leg.durationSeconds,
      );
    }
    var clock = wayInSeconds;
    for (final (i, end) in exitStepEnds.indexed) {
      add(exitSteps[i].passage.index, clock, end);
      clock = end;
    }
    return spans;
  }

  /// The junctions and bends the team passes, in time order: on the way
  /// in, the planner's returns included, and in the exit. The entrance and
  /// the ends of side passages are no waypoints.
  List<RouteWaypoint> get waypoints {
    final result = <RouteWaypoint>[];
    void pass(
      String node,
      int seconds, {
      double? heading,
      bool onExit = false,
    }) {
      final bend = node.startsWith(overheadBendNodePrefix);
      if (!bend &&
          (node == overheadEntranceNode || node.startsWith('\u0000'))) {
        return;
      }
      result.add(
        RouteWaypoint(
          kind: bend ? RouteWaypointKind.bend : RouteWaypointKind.junction,
          label: bend ? '' : node,
          headingDeg: heading,
          seconds: seconds,
          onExit: onExit,
        ),
      );
    }

    final byIndex = {for (final p in passages) p.index: p};
    for (var i = 0; i + 1 < wayIn.length; i++) {
      final here = wayIn[i].step;
      final next = wayIn[i + 1].step;
      if (here.passage.index == next.passage.index &&
          here.forward == next.forward) {
        continue;
      }
      final at = wayIn[i].endSeconds;
      final heading = next.forward ? next.passage.info.headingDeg : null;
      // Only the current changes here: nothing the team turns for.
      if (next.startNode == here.endNode && _currentOnly(here, next)) continue;
      if (next.startNode == here.endNode) {
        pass(here.endNode, at, heading: heading);
        continue;
      }
      // Markers on one segment join through passages with nothing swum in
      // them, which have no piece of their own: the team passes their
      // nodes at once, on to where the next piece starts.
      pass(here.endNode, at);
      final joined = <String>[];
      for (var k = next.passage.index - 1; ; k--) {
        final p = byIndex[k];
        if (p == null || p.legs.isNotEmpty) break;
        joined.insert(0, p.toNode);
        if (p.fromNode == here.endNode) break;
      }
      if (joined.isEmpty || joined.last != next.startNode) {
        joined
          ..clear()
          ..add(next.startNode);
      }
      for (final node in joined) {
        pass(node, at, heading: node == next.startNode ? heading : null);
      }
    }
    for (final (i, end) in exitStepEnds.indexed) {
      if (i + 1 < exitSteps.length &&
          _currentOnly(exitSteps[i], exitSteps[i + 1])) {
        continue;
      }
      pass(exitSteps[i].endNode, end, onExit: true);
    }
    return result;
  }

  /// Whether the passages of [here] and [next] meet at a bend that a change
  /// of current alone makes (issue #6156).
  static bool _currentOnly(PassageStep here, PassageStep next) {
    final a = here.passage.info;
    final b = next.passage.info;
    // The passage that starts at the bend, whichever way the team passes it.
    final after = here.passage.fromNode == here.endNode ? a : b;
    return here.endNode.startsWith(overheadBendNodePrefix) &&
        a.asSwum &&
        !after.headingUnknown &&
        a.headingDeg == b.headingDeg;
  }
}
