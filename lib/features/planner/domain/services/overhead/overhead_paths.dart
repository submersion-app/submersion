import 'dart:collection';

import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart';

/// The shortest way by time from every node of [passages] to the entrance,
/// as the legs swum. Nodes current cuts off are left out.
Map<String, ({int seconds, List<RouteLeg> legs})> shortestExits(
  List<RoutePassage> passages,
  double pace, {
  bool withCurrent = true,
}) {
  final result = <String, ({int seconds, List<RouteLeg> legs})>{};
  final nodes = {
    overheadEntranceNode,
    for (final p in passages) ...[p.fromNode, p.toNode],
  };
  for (final node in nodes) {
    final path = shortestPath(
      passages,
      pace,
      from: node,
      to: overheadEntranceNode,
      withCurrent: withCurrent,
    );
    if (path == null) continue;
    var seconds = 0.0;
    final legs = <RouteLeg>[];
    var blocked = false;
    for (final step in path) {
      final factor = step.forward
          ? 1.0
          : step.passage.backwardFactor(pace, withCurrent: withCurrent);
      if (factor == null) {
        blocked = true;
        break;
      }
      seconds += step.passage.forwardSeconds * factor;
      if (step.forward) {
        legs.addAll(step.passage.legs);
      } else {
        legs.addAll([
          for (final l in step.passage.legs.reversed)
            l.reversed().scaled(factor),
        ]);
      }
    }
    if (!blocked) result[node] = (seconds: seconds.round(), legs: legs);
  }
  return result;
}

/// The shortest way by time from [from] to [to] through [passages], or null
/// when there is none. A passage swum the other way takes its current.
List<PassageStep>? shortestPath(
  List<RoutePassage> passages,
  double pace, {
  required String from,
  required String to,
  bool withCurrent = true,
}) {
  if (from == to) return const [];
  final best = <String, double>{from: 0};
  final via = <String, PassageStep>{};
  final queue = SplayTreeSet<(double, String)>((a, b) {
    final byCost = a.$1.compareTo(b.$1);
    return byCost != 0 ? byCost : a.$2.compareTo(b.$2);
  })..add((0, from));
  while (queue.isNotEmpty) {
    final (cost, node) = queue.first;
    queue.remove(queue.first);
    if (node == to) break;
    if (cost > (best[node] ?? double.infinity)) continue;
    for (final p in passages) {
      for (final forward in const [true, false]) {
        final start = forward ? p.fromNode : p.toNode;
        if (start != node) continue;
        final factor = forward
            ? (p.forwardBlocked(pace) && withCurrent ? null : 1.0)
            : p.backwardFactor(pace, withCurrent: withCurrent);
        if (factor == null) continue;
        final end = forward ? p.toNode : p.fromNode;
        final next = cost + p.forwardSeconds * factor;
        if (next < (best[end] ?? double.infinity)) {
          best[end] = next;
          via[end] = PassageStep(p, forward: forward);
          queue.add((next, end));
        }
      }
    }
  }
  if (!via.containsKey(to)) return null;
  final steps = <PassageStep>[];
  var node = to;
  while (node != from) {
    final step = via[node]!;
    steps.add(step);
    node = step.startNode;
  }
  return steps.reversed.toList();
}

/// Whether a passage from [from] to [to] runs towards the entrance: [to]
/// is a node the team has already reached, nearer the entrance than
/// [from] through [passages], timed without current. A passage into a
/// new node runs away from it.
bool passageLeadsOut(
  List<RoutePassage> passages,
  double pace, {
  required String from,
  required String to,
}) {
  if (to == overheadEntranceNode) return from != overheadEntranceNode;
  final known = {
    for (final p in passages) ...[p.fromNode, p.toNode],
  };
  if (!known.contains(to)) return false;
  final exits = shortestExits(passages, pace, withCurrent: false);
  final toSeconds = exits[to]?.seconds;
  final fromSeconds = exits[from]?.seconds;
  if (toSeconds == null || fromSeconds == null) return false;
  return toSeconds < fromSeconds;
}

/// The way back to [label] the same way, as the spec has it ("back to T1
/// the same way"): every step since the team was last at [label], swum
/// the other way round in reverse order. Null when the team was never
/// there, or current bars a step of it.
List<PassageStep>? retraceTo(
  List<PassageStep> traversal,
  String label,
  double pace,
) {
  var start = -1;
  for (var i = traversal.length - 1; i >= 0; i--) {
    if (traversal[i].endNode == label) {
      start = i + 1;
      break;
    }
  }
  if (start < 0) {
    if (traversal.isEmpty || traversal.first.startNode != label) {
      return null;
    }
    start = 0;
  }
  final path = [
    for (final step in traversal.sublist(start).reversed)
      PassageStep(step.passage, forward: !step.forward),
  ];
  for (final step in path) {
    final blocked = step.forward
        ? step.passage.forwardBlocked(pace)
        : step.passage.backwardFactor(pace) == null;
    if (blocked) return null;
  }
  return path;
}

/// The legs of [step] behind (towards its start) or ahead of the team,
/// [behindSeconds] into it, in the order they would be swum.
List<RouteLeg> partialStepLegs(
  PassageStep step,
  int behindSeconds, {
  required bool towardsStart,
}) {
  final directed = step.forward
      ? step.passage.legs
      : [for (final l in step.passage.legs.reversed) l.reversed()];
  final result = <RouteLeg>[];
  var t = 0;
  for (final leg in directed) {
    final start = t;
    final end = t + leg.durationSeconds;
    t = end;
    final cut = behindSeconds.clamp(start, end);
    final fraction = leg.durationSeconds == 0
        ? 0.0
        : (cut - start) / leg.durationSeconds;
    final depthAtCut =
        leg.startDepth + (leg.endDepth - leg.startDepth) * fraction;
    if (towardsStart) {
      if (cut <= start) continue;
      result.add(
        RouteLeg(
          startDepth: leg.startDepth,
          endDepth: depthAtCut,
          durationSeconds: cut - start,
          tankId: leg.tankId,
          gasMix: leg.gasMix,
        ),
      );
    } else {
      if (cut >= end) continue;
      result.add(
        RouteLeg(
          startDepth: depthAtCut,
          endDepth: leg.endDepth,
          durationSeconds: end - cut,
          tankId: leg.tankId,
          gasMix: leg.gasMix,
        ),
      );
    }
  }
  // Back towards the start means swimming these the other way round.
  if (towardsStart) {
    return [for (final l in result.reversed) l.reversed()];
  }
  return result;
}
