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
