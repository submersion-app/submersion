import 'dart:collection';

import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart';

/// Ambient pressure in bar at a depth in metres.
typedef PressureAt = double Function(double depthMeters);

/// A way out: how long it takes, what it costs (see [legsCost]), and its
/// legs as swum.
typedef WayOut = ({int seconds, double cost, List<RouteLeg> legs});

/// What swimming [legs] costs: seconds times ambient pressure, so the
/// cheapest way is the one that needs the least gas (issue #6156). Without
/// [pressureAt], seconds.
double legsCost(Iterable<RouteLeg> legs, PressureAt? pressureAt) => legs.fold(
  0,
  (sum, l) =>
      sum +
      l.durationSeconds * (pressureAt == null ? 1 : pressureAt(l.avgDepth)),
);

/// What swimming [passage] costs one way, null when its current bars it.
double? _stepCost(
  RoutePassage passage,
  double pace, {
  required bool forward,
  required bool withCurrent,
  required PressureAt? pressureAt,
}) {
  final factor = forward
      ? (withCurrent && passage.forwardBlocked(pace) ? null : 1.0)
      : passage.backwardFactor(pace, withCurrent: withCurrent);
  return factor == null ? null : legsCost(passage.legs, pressureAt) * factor;
}

/// The cheapest way from every node of [passages] to the entrance: the one
/// that needs the least gas at [pressureAt], or without it the least time.
/// Nodes current cuts off are left out.
Map<String, WayOut> cheapestExits(
  List<RoutePassage> passages,
  double pace, {
  PressureAt? pressureAt,
  bool withCurrent = true,
}) {
  final result = <String, WayOut>{};
  final nodes = {
    overheadEntranceNode,
    for (final p in passages) ...[p.fromNode, p.toNode],
  };
  for (final node in nodes) {
    final path = cheapestPath(
      passages,
      pace,
      from: node,
      to: overheadEntranceNode,
      pressureAt: pressureAt,
      withCurrent: withCurrent,
    );
    if (path == null) continue;
    var seconds = 0.0;
    var cost = 0.0;
    final legs = <RouteLeg>[];
    for (final step in path) {
      // The path holds no barred step, so the factor is known.
      final factor = step.forward
          ? 1.0
          : step.passage.backwardFactor(pace, withCurrent: withCurrent)!;
      seconds += step.passage.forwardSeconds * factor;
      cost += legsCost(step.passage.legs, pressureAt) * factor;
      if (step.forward) {
        legs.addAll(step.passage.legs);
      } else {
        legs.addAll([
          for (final l in step.passage.legs.reversed)
            l.reversed().scaled(factor),
        ]);
      }
    }
    result[node] = (seconds: seconds.round(), cost: cost, legs: legs);
  }
  return result;
}

/// The cheapest way from [from] to [to] through [passages] (see
/// [cheapestExits]), or null when there is none. A passage swum the other
/// way takes its current.
List<PassageStep>? cheapestPath(
  List<RoutePassage> passages,
  double pace, {
  required String from,
  required String to,
  PressureAt? pressureAt,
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
        final step = _stepCost(
          p,
          pace,
          forward: forward,
          withCurrent: withCurrent,
          pressureAt: pressureAt,
        );
        if (step == null) continue;
        final end = forward ? p.toNode : p.fromNode;
        final next = cost + step;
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
/// [from] through [passages], by time and without current. Never by gas: a
/// stored plan's currents were entered with this reading. A passage into a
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
  final exits = cheapestExits(passages, pace, withCurrent: false);
  final toSeconds = exits[to]?.seconds;
  final fromSeconds = exits[from]?.seconds;
  if (toSeconds == null || fromSeconds == null) return false;
  return toSeconds < fromSeconds;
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
