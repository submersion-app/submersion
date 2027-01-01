import 'dart:collection';
import 'dart:math' as math;

import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart';

/// Ambient pressure in bar at a depth in metres.
typedef PressureAt = double Function(double depthMeters);

/// A way out: how long it takes, what it costs (see [legsCost]), and its
/// legs as swum. It [climbs] when it only rises: a leg before it that rises
/// too then belongs to the same last climb.
typedef WayOut = ({int seconds, double cost, List<RouteLeg> legs, bool climbs});

/// What swimming [legs] costs, each taking [factor] of its time: seconds times
/// ambient pressure, so the cheapest way is the one that needs the least gas
/// (issue #6156). Without [pressureAt], seconds.
///
/// With [climbs] they lead to a last climb to the surface, or to the surface
/// itself, and the legs at their end that rise are part of it: none of them
/// rises faster than [ascentRate], as the profile flies them (D25). The answer
/// says whether they all do, so that a leg before them is part of it as well.
({double cost, bool climbs}) legsCost(
  List<RouteLeg> legs,
  PressureAt? pressureAt, {
  double factor = 1,
  double ascentRate = 0,
  bool climbs = false,
}) {
  var cost = 0.0;
  var climbing = climbs;
  for (final leg in legs.reversed) {
    final rise = leg.startDepth - leg.endDepth;
    climbing = climbing && rise > 0;
    final swum = leg.durationSeconds * factor;
    final seconds = climbing && ascentRate > 0
        ? math.max(swum, rise / ascentRate * 60)
        : swum;
    cost += seconds * (pressureAt == null ? 1 : pressureAt(leg.avgDepth));
  }
  return (cost: cost, climbs: climbing);
}

/// A place on the way to a node, and whether the way on from it only climbs.
typedef _Stop = ({String node, bool climbs});

/// How the cheapest way goes on from a [_Stop]: what is left of it costs
/// [cost], and it takes [step] to [next]. Both are null at its end.
typedef _Onward = ({double cost, PassageStep? step, _Stop? next});

/// The factor on the time of [passage] swum one way, null when its current
/// bars it.
double? _stepFactor(
  RoutePassage passage,
  double pace, {
  required bool forward,
  required bool withCurrent,
}) => forward
    ? (withCurrent && passage.forwardBlocked(pace) ? null : 1.0)
    : passage.backwardFactor(pace, withCurrent: withCurrent);

/// The legs of [step] in the direction it is swum, as long as the passage took
/// the first time.
List<RouteLeg> _directed(PassageStep step) => step.forward
    ? step.passage.legs
    : [for (final l in step.passage.legs.reversed) l.reversed()];

/// The cheapest ways to [to] from every node of [passages], searched from
/// [to] outwards: what a leg of the last climb costs depends on what comes
/// after it. With an [ascentRate] a node can have two, one that climbs from
/// there on and one that does not, as either can be the cheaper one for a way
/// that comes through it. Stops once [until] is found.
Map<_Stop, _Onward> _waysTo(
  List<RoutePassage> passages,
  double pace, {
  required String to,
  required PressureAt? pressureAt,
  required bool withCurrent,
  required double ascentRate,
  String? until,
}) {
  final start = (node: to, climbs: ascentRate > 0);
  final best = <_Stop, _Onward>{start: (cost: 0, step: null, next: null)};
  final queue = SplayTreeSet<(double, _Stop)>((a, b) {
    final byCost = a.$1.compareTo(b.$1);
    if (byCost != 0) return byCost;
    final byNode = a.$2.node.compareTo(b.$2.node);
    if (byNode != 0) return byNode;
    return (a.$2.climbs ? 1 : 0) - (b.$2.climbs ? 1 : 0);
  })..add((0, start));

  /// Whether the way on from [stop] passes [node]. One that swam there twice
  /// would only do so to end its last climb early.
  bool passes(_Stop stop, String node) {
    for (_Stop? s = stop; s != null; s = best[s]!.next) {
      if (s.node == node) return true;
    }
    return false;
  }

  while (queue.isNotEmpty) {
    final (cost, stop) = queue.first;
    queue.remove(queue.first);
    if (stop.node == until) break;
    if (cost > best[stop]!.cost) continue;
    for (final p in passages) {
      for (final forward in const [true, false]) {
        final step = PassageStep(p, forward: forward);
        if (step.endNode != stop.node || passes(stop, step.startNode)) continue;
        final factor = _stepFactor(
          p,
          pace,
          forward: forward,
          withCurrent: withCurrent,
        );
        if (factor == null) continue;
        final swum = legsCost(
          _directed(step),
          pressureAt,
          factor: factor,
          ascentRate: ascentRate,
          climbs: stop.climbs,
        );
        final from = (node: step.startNode, climbs: swum.climbs);
        final total = cost + swum.cost;
        if (total < (best[from]?.cost ?? double.infinity)) {
          best[from] = (cost: total, step: step, next: stop);
          queue.add((total, from));
        }
      }
    }
  }
  return best;
}

/// The steps from [stop] to the end of the way [ways] were searched to.
List<PassageStep> _stepsFrom(Map<_Stop, _Onward> ways, _Stop stop) {
  final steps = <PassageStep>[];
  for (var at = ways[stop]!; at.step != null; at = ways[at.next]!) {
    steps.add(at.step!);
  }
  return steps;
}

/// The cheapest ways from every node of [passages] to the entrance: those that
/// need the least gas at [pressureAt], or without it the least time. Nodes
/// current cuts off are left out.
///
/// With an [ascentRate] the last climb to the surface rises no faster, and a
/// node can have two ways (see [WayOut]): which is the cheaper one depends on
/// how the team comes to it.
Map<String, List<WayOut>> cheapestExits(
  List<RoutePassage> passages,
  double pace, {
  PressureAt? pressureAt,
  bool withCurrent = true,
  double ascentRate = 0,
}) {
  final ways = _waysTo(
    passages,
    pace,
    to: overheadEntranceNode,
    pressureAt: pressureAt,
    withCurrent: withCurrent,
    ascentRate: ascentRate,
  );
  final result = <String, List<WayOut>>{};
  for (final MapEntry(key: stop, value: way) in ways.entries) {
    var seconds = 0.0;
    final legs = <RouteLeg>[];
    for (final step in _stepsFrom(ways, stop)) {
      // The way holds no barred step, so the factor is known.
      final factor = _stepFactor(
        step.passage,
        pace,
        forward: step.forward,
        withCurrent: withCurrent,
      )!;
      seconds += step.passage.forwardSeconds * factor;
      legs.addAll([
        for (final l in _directed(step)) factor == 1 ? l : l.scaled(factor),
      ]);
    }
    result.putIfAbsent(stop.node, () => []).add((
      seconds: seconds.round(),
      cost: way.cost,
      legs: legs,
      climbs: stop.climbs,
    ));
  }
  return result;
}

/// The cheapest way from [from] to [to] through [passages] (see
/// [cheapestExits]), or null when there is none. A passage swum the other
/// way takes its current. Only a way to the surface has an [ascentRate].
List<PassageStep>? cheapestPath(
  List<RoutePassage> passages,
  double pace, {
  required String from,
  required String to,
  PressureAt? pressureAt,
  bool withCurrent = true,
  double ascentRate = 0,
}) {
  if (from == to) return const [];
  final ways = _waysTo(
    passages,
    pace,
    to: to,
    pressureAt: pressureAt,
    withCurrent: withCurrent,
    ascentRate: ascentRate,
    until: from,
  );
  _Stop? cheapest;
  for (final climbs in const [false, true]) {
    final stop = (node: from, climbs: climbs);
    final way = ways[stop];
    if (way == null) continue;
    if (cheapest == null || way.cost < ways[cheapest]!.cost) cheapest = stop;
  }
  return cheapest == null ? null : _stepsFrom(ways, cheapest);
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
  final toSeconds = exits[to]?.single.seconds;
  final fromSeconds = exits[from]?.single.seconds;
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
  final directed = _directed(step);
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
