import 'dart:collection';
import 'dart:math' as math;

import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/services/segment_rate_split.dart';

/// Every segment id the planner generates for an overhead plan starts with
/// this prefix (issue #5534). Such segments are a cache of the route: never
/// the diver's own, stripped on load and regenerated on every change. The
/// plan id follows the prefix: segment ids are unique across all plans, and
/// the store renames an id another plan holds, which would drop the prefix.
const overheadSegmentIdPrefix = 'overhead-';

bool isOverheadGeneratedSegment(PlanSegment segment) =>
    segment.id.startsWith(overheadSegmentIdPrefix);

/// The id of the "back to" marker whose return a generated segment of the
/// plan [planId] swims, or null for any other segment.
String? overheadReturnMarkerId(PlanSegment segment, String planId) {
  final head = '$overheadSegmentIdPrefix$planId-back-';
  if (!segment.id.startsWith(head)) return null;
  final rest = segment.id.substring(head.length);
  final cut = rest.lastIndexOf('-');
  return cut <= 0 ? null : rest.substring(0, cut);
}

/// The node every route starts and ends at.
const overheadEntranceNode = '';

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

/// The node name the route gives a bend: one of its own, which no other
/// passage reaches. Every node the route names itself starts with a NUL
/// character, which no label the diver types holds.
const _bendNodePrefix = '\u0000bend';

/// One straight piece of depth over time: what a resolved segment is, without
/// its place in a chain.
class RouteLeg {
  final double startDepth;
  final double endDepth;
  final int durationSeconds;
  final String tankId;
  final GasMix gasMix;

  const RouteLeg({
    required this.startDepth,
    required this.endDepth,
    required this.durationSeconds,
    required this.tankId,
    required this.gasMix,
  });

  double get avgDepth => (startDepth + endDepth) / 2;

  RouteLeg reversed() => RouteLeg(
    startDepth: endDepth,
    endDepth: startDepth,
    durationSeconds: durationSeconds,
    tankId: tankId,
    gasMix: gasMix,
  );

  RouteLeg scaled(double factor) => RouteLeg(
    startDepth: startDepth,
    endDepth: endDepth,
    durationSeconds: (durationSeconds * factor).round(),
    tankId: tankId,
    gasMix: gasMix,
  );
}

/// A passage the team has dived: the legs between two nodes, in the
/// direction it was first swum.
class RoutePassage {
  final int index;
  final String fromNode;
  final String toNode;
  final List<RouteLeg> legs;
  final PassageInfo info;

  const RoutePassage({
    required this.index,
    required this.fromNode,
    required this.toNode,
    required this.legs,
    required this.info,
  });

  int get forwardSeconds => legs.fold(0, (sum, l) => sum + l.durationSeconds);

  /// The factor on the forward time for swimming this passage the other way
  /// at [paceMpm] against or with its current; null when the team cannot
  /// make way. Without current, 1.
  double? backwardFactor(double paceMpm, {bool withCurrent = true}) {
    final c = withCurrent ? (info.currentMetersPerMinute ?? 0) : 0.0;
    if (c == 0) return 1;
    final inbound = paceMpm - c;
    final outbound = paceMpm + c;
    if (inbound <= 0 || outbound <= 0) return null;
    return inbound / outbound;
  }

  /// Whether the team can swim this passage in at all.
  bool forwardBlocked(double paceMpm) {
    final c = info.currentMetersPerMinute ?? 0;
    return c != 0 && paceMpm - c <= 0;
  }

  /// Distance in metres, for the route sketch: the forward time at the speed
  /// over ground. Without current it is a relative length at the pace.
  double lengthMeters(double paceMpm) {
    final c = info.currentMetersPerMinute ?? 0;
    final speed = (paceMpm - c) <= 0 ? paceMpm : paceMpm - c;
    return forwardSeconds / 60 * speed;
  }
}

/// A traversal of a passage: forward as it was first swum, or back.
class PassageStep {
  final RoutePassage passage;
  final bool forward;

  const PassageStep(this.passage, {required this.forward});

  String get startNode => forward ? passage.fromNode : passage.toNode;
  String get endNode => forward ? passage.toNode : passage.fromNode;
}

/// A piece of the way in, in time order, with the passage it lies on.
class WayInPiece {
  final RouteLeg leg;
  final int startSeconds;
  final PassageStep step;

  /// Seconds of [step]'s traversal already behind the team when this piece
  /// starts, and the traversal's total, both in the direction of [step].
  final int stepOffsetSeconds;
  final int stepTotalSeconds;

  const WayInPiece({
    required this.leg,
    required this.startSeconds,
    required this.step,
    required this.stepOffsetSeconds,
    required this.stepTotalSeconds,
  });

  int get endSeconds => startSeconds + leg.durationSeconds;
}

/// The route of an overhead plan: the way in as the diver entered it with
/// the planner's side-passage returns, the passages dived, and the exit
/// (issue #5534, decisions D17 and D21 of the design).
class OverheadRoute {
  /// The diver's own segments, unchanged.
  final List<PlanSegment> userSegments;

  /// The way in in time order, the planner's returns from side passages
  /// included. Ends where the team is when the plan's way in ends.
  final List<WayInPiece> wayIn;

  final List<RoutePassage> passages;

  /// The exit from the end of the way in.
  final List<PassageStep> exitSteps;

  /// Segments the planner adds, keyed by the user segment they follow; the
  /// exit is keyed by the empty string and goes last.
  final Map<String, List<PlanSegment>> generatedAfter;

  /// Markers the route could not use: a turn back to a label not reached
  /// before it, or one after a segment that no longer exists.
  final List<RouteMarker> ignoredMarkers;

  final double paceMpm;

  /// The plan's ascent rate, metres per minute: the exit's final climb
  /// never rises faster.
  final double ascentRate;

  /// When each exit step ends as the engine flew it, run time in seconds,
  /// one per step; null times the exit at the team pace. See
  /// [withFlownExit].
  final List<int>? flownExitEnds;

  const OverheadRoute._({
    required this.userSegments,
    required this.wayIn,
    required this.passages,
    required this.exitSteps,
    required this.generatedAfter,
    required this.ignoredMarkers,
    required this.paceMpm,
    required this.ascentRate,
    this.flownExitEnds,
  });

  /// This route with its exit timed as the engine flew it: [ends] holds the
  /// run time each exit step ends at. The final climb can be stretched to
  /// the ascent rate or cut at a stop, and the engine adds its own stops,
  /// so the team pace alone puts the exit's moments off (#5540). Ignored
  /// unless it has one time per step.
  OverheadRoute withFlownExit(List<int>? ends) => OverheadRoute._(
    userSegments: userSegments,
    wayIn: wayIn,
    passages: passages,
    exitSteps: exitSteps,
    generatedAfter: generatedAfter,
    ignoredMarkers: ignoredMarkers,
    paceMpm: paceMpm,
    ascentRate: ascentRate,
    flownExitEnds: ends != null && ends.length == exitSteps.length
        ? List.unmodifiable(ends)
        : null,
  );

  /// For each exit step, in order: the id of the generated exit segment
  /// that ends it (null for a step with nothing to swim) and the depth the
  /// step ends at.
  List<({String? segmentId, double depth})> get exitStepTargets {
    final exit = generatedAfter[''] ?? const <PlanSegment>[];
    final result = <({String? segmentId, double depth})>[];
    var count = 0;
    var depth = wayIn.isEmpty ? 0.0 : wayIn.last.leg.endDepth;
    for (final step in exitSteps) {
      final legs = _stepLegs(step, paceMpm);
      final swum = legs.where((l) => l.durationSeconds > 0).length;
      count += swum;
      if (legs.isNotEmpty) depth = legs.last.endDepth;
      result.add((
        segmentId: swum == 0 || count > exit.length ? null : exit[count - 1].id,
        depth: depth,
      ));
    }
    return result;
  }

  /// When each exit step ends: as flown when known, else at the team pace.
  List<int> get _exitEnds {
    final flown = flownExitEnds;
    if (flown != null) return flown;
    final ends = <int>[];
    var clock = wayInSeconds;
    for (final step in exitSteps) {
      clock += _stepsSeconds([step], paceMpm, withCurrent: true) ?? 0;
      ends.add(clock);
    }
    return ends;
  }

  int get wayInSeconds => wayIn.isEmpty ? 0 : wayIn.last.endSeconds;

  /// The whole dive as segments: the diver's own with the planner's returns
  /// and exit, numbered in order. The exit follows the passage to the
  /// surface; see [segmentsClimbingTo].
  List<PlanSegment> get allSegments => segmentsClimbingTo();

  /// The index in the exit where its final climb to the surface begins:
  /// the legs from there on all rise, and the last one surfaces. Null when
  /// the exit does not end at the surface.
  int? get _finalClimbStart {
    final exit = generatedAfter[''] ?? const <PlanSegment>[];
    if (exit.isEmpty || exit.last.targetDepth > 0) return null;
    final before = _beforeExit;
    double startOf(int i) => i > 0
        ? exit[i - 1].targetDepth
        : (before.isEmpty ? 0 : before.last.targetDepth);
    var start = exit.length;
    while (start > 0 && exit[start - 1].targetDepth < startOf(start - 1)) {
      start--;
    }
    return start;
  }

  /// Whether the exit ends by climbing to the surface along a passage.
  bool get endsWithClimb {
    final start = _finalClimbStart;
    return start != null && start < (generatedAfter['']?.length ?? 0);
  }

  List<PlanSegment> get _beforeExit => [
    for (final segment in userSegments) ...[
      segment,
      ...?generatedAfter[segment.id],
    ],
  ];

  /// The whole dive as segments with the exit's final climb followed up to
  /// [floorMeters] (D25). The climb takes as long as the way in did, but
  /// never rises faster than the plan's ascent rate. With [floorMeters] at
  /// a deco stop the climb ends there, a leg crossing it cut short, and the
  /// engine flies the rest with its stops; 0 follows the passage all the
  /// way out, for a dive that owes no stop.
  List<PlanSegment> segmentsClimbingTo([double floorMeters = 0]) {
    final result = _beforeExit;
    final exit = generatedAfter[''] ?? const <PlanSegment>[];
    final start = _finalClimbStart ?? exit.length;
    result.addAll(exit.sublist(0, start));
    var depth = result.isEmpty ? 0.0 : result.last.targetDepth;
    for (final leg in exit.sublist(start)) {
      if (depth <= floorMeters) break;
      final target = math.max(leg.targetDepth, floorMeters);
      // The share of the leg swum before the floor.
      final share = (depth - target) / (depth - leg.targetDepth);
      final atRate = ((depth - target) / ascentRate * 60).ceil();
      result.add(
        leg.copyWith(
          targetDepth: target,
          durationSeconds: math.max(
            (leg.durationSeconds * share).round(),
            atRate,
          ),
        ),
      );
      depth = target;
    }
    return [
      for (var i = 0; i < result.length; i++) result[i].copyWith(order: i),
    ];
  }

  /// Seconds to swim the exit from the end of the way in, with or without
  /// current; null when current blocks it.
  int? exitSeconds({bool withCurrent = true}) =>
      _stepsSeconds(exitSteps, paceMpm, withCurrent: withCurrent);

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
    for (final (i, end) in _exitEnds.indexed) {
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
      final bend = node.startsWith(_bendNodePrefix);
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

    for (var i = 0; i + 1 < wayIn.length; i++) {
      final here = wayIn[i].step;
      final next = wayIn[i + 1].step;
      if (here.passage.index == next.passage.index &&
          here.forward == next.forward) {
        continue;
      }
      pass(
        here.endNode,
        wayIn[i].endSeconds,
        heading: next.forward ? next.passage.info.headingDeg : null,
      );
    }
    for (final (i, end) in _exitEnds.indexed) {
      pass(exitSteps[i].endNode, end, onExit: true);
    }
    return result;
  }

  /// Whether any passage of the way in cannot be swum against its current.
  bool get blockedByCurrent =>
      passages.any((p) => p.forwardBlocked(paceMpm)) ||
      passages.any((p) => p.backwardFactor(paceMpm) == null);

  /// The shortest exit, by time, from [seconds] into the way in, through the
  /// passages dived by then, as the legs swum in order; null when current
  /// cuts the team off.
  List<RouteLeg>? exitLegsAt(int seconds, {bool withCurrent = true}) {
    if (wayIn.isEmpty) return const [];
    final clamped = seconds.clamp(0, wayInSeconds);
    var index = wayIn.indexWhere((p) => clamped < p.endSeconds);
    if (index < 0) index = wayIn.length - 1;
    final piece = wayIn[index];
    final swum = piece.stepOffsetSeconds + (clamped - piece.startSeconds);
    // A generated return is swum at its current's pace (see _stepLegs), but
    // _partialLegs cuts the passage's own legs: measure it in those.
    final returnFactor = piece.step.forward
        ? 1.0
        : piece.step.passage.backwardFactor(paceMpm) ?? 1.0;
    final behind = returnFactor == 1.0 ? swum : (swum / returnFactor).round();

    // Passages swum end to end by then: only those lead anywhere.
    final complete = <int>{
      for (final p in wayIn)
        if (p.endSeconds <= clamped &&
            p.stepOffsetSeconds + p.leg.durationSeconds >= p.stepTotalSeconds)
          p.step.passage.index,
    };
    final graph = [
      for (final p in passages)
        if (complete.contains(p.index)) p,
    ];
    final distances = _dijkstra(graph, withCurrent: withCurrent);

    final step = piece.step;
    final options = <({List<RouteLeg> legs, String node, bool passageForward})>[
      // Back along what is behind the team on this traversal.
      (
        legs: _partialLegs(step, behind, towardsStart: true),
        node: step.startNode,
        passageForward: !step.forward,
      ),
      // Onward only through a passage already swum end to end.
      if (complete.contains(step.passage.index))
        (
          legs: _partialLegs(step, behind, towardsStart: false),
          node: step.endNode,
          passageForward: step.forward,
        ),
    ];

    List<RouteLeg>? best;
    int? bestSeconds;
    for (final option in options) {
      final tail = distances[option.node];
      if (tail == null) continue;
      final factor = option.passageForward
          ? 1.0
          : step.passage.backwardFactor(paceMpm, withCurrent: withCurrent);
      if (factor == null) continue;
      final head = [for (final l in option.legs) l.scaled(factor)];
      final total =
          head.fold(0, (s, l) => s + l.durationSeconds) + tail.seconds;
      if (bestSeconds == null || total < bestSeconds) {
        bestSeconds = total;
        best = [...head, ...tail.legs];
      }
    }
    return best;
  }

  /// The legs of [step] behind (towards its start) or ahead of the team,
  /// [behindSeconds] into it, in the order they would be swum.
  static List<RouteLeg> _partialLegs(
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

  Map<String, ({int seconds, List<RouteLeg> legs})> _dijkstra(
    List<RoutePassage> graph, {
    required bool withCurrent,
  }) => shortestExits(graph, paceMpm, withCurrent: withCurrent);

  static int? _stepsSeconds(
    List<PassageStep> steps,
    double pace, {
    required bool withCurrent,
  }) {
    var total = 0.0;
    for (final step in steps) {
      final factor = step.forward
          ? 1.0
          : step.passage.backwardFactor(pace, withCurrent: withCurrent);
      if (factor == null) return null;
      total += step.passage.forwardSeconds * factor;
    }
    return total.round();
  }

  /// Builds the route for [segments] (the diver's own, in order) and
  /// [overhead]. [descentRate] and [ascentRate] fly a rate-split segment
  /// the way the engine does.
  static OverheadRoute build({
    required List<PlanSegment> segments,
    required PlanOverhead overhead,
    required domain.DivePlan plan,
    required double descentRate,
    required double ascentRate,
  }) {
    final user = [
      for (final s in segments)
        if (!isOverheadGeneratedSegment(s)) s,
    ]..sort((a, b) => a.order.compareTo(b.order));
    final pace = overhead.teamPace;
    final markersAfter = <String, List<RouteMarker>>{};
    final userIds = {for (final s in user) s.id};
    final ignored = <RouteMarker>[];
    for (final marker in overhead.markers) {
      if (!userIds.contains(marker.afterSegmentId)) {
        ignored.add(marker);
        continue;
      }
      markersAfter.putIfAbsent(marker.afterSegmentId, () => []).add(marker);
    }

    // Flown the way the engine flies them, so the legs match the profile.
    final expanded = expandRateSplitSegments(
      user,
      plan,
      descentRate: descentRate,
      ascentRate: ascentRate,
    );
    final lastPieceOf = <String, int>{};
    for (var i = 0; i < expanded.length; i++) {
      final id = expanded[i].id.endsWith(rateSplitHoldIdSuffix)
          ? expanded[i].id.substring(
              0,
              expanded[i].id.length - rateSplitHoldIdSuffix.length,
            )
          : expanded[i].id;
      lastPieceOf[id] = i;
    }

    final passages = <RoutePassage>[];
    final wayIn = <WayInPiece>[];
    final generatedAfter = <String, List<PlanSegment>>{};
    var currentFrom = overheadEntranceNode;
    var currentInfo = overhead.entrancePassage;
    var currentLegs = <RouteLeg>[];
    var currentStart = 0;
    var clock = 0;
    var depth = 0.0;
    var sideEnds = 0;
    var bends = 0;

    void closePassage(String toNode) {
      final passage = RoutePassage(
        index: passages.length,
        fromNode: currentFrom,
        toNode: toNode,
        legs: List.unmodifiable(currentLegs),
        info: currentInfo,
      );
      passages.add(passage);
      // The pieces swum in it so far get their passage now.
      var offset = 0;
      final total = passage.forwardSeconds;
      for (var i = currentStart; i < wayIn.length; i++) {
        final old = wayIn[i];
        wayIn[i] = WayInPiece(
          leg: old.leg,
          startSeconds: old.startSeconds,
          step: PassageStep(passage, forward: true),
          stepOffsetSeconds: offset,
          stepTotalSeconds: total,
        );
        offset += old.leg.durationSeconds;
      }
      currentLegs = <RouteLeg>[];
      currentStart = wayIn.length;
    }

    // A placeholder passage for pieces whose passage is not closed yet.
    const open = RoutePassage(
      index: -1,
      fromNode: '',
      toNode: '',
      legs: [],
      info: PassageInfo.empty,
    );

    for (var i = 0; i < expanded.length; i++) {
      final segment = expanded[i];
      final leg = RouteLeg(
        startDepth: depth,
        endDepth: segment.targetDepth,
        durationSeconds: segment.durationSeconds,
        tankId: segment.tankId,
        gasMix: segment.gasMix,
      );
      depth = segment.targetDepth;
      if (leg.durationSeconds > 0) {
        currentLegs.add(leg);
        wayIn.add(
          WayInPiece(
            leg: leg,
            startSeconds: clock,
            step: const PassageStep(open, forward: true),
            stepOffsetSeconds: 0,
            stepTotalSeconds: 0,
          ),
        );
        clock += leg.durationSeconds;
      }

      final originalId = lastPieceOf.entries
          .firstWhere((e) => e.value == i, orElse: () => const MapEntry('', -1))
          .key;
      if (originalId.isEmpty) continue;
      for (final marker in markersAfter[originalId] ?? const <RouteMarker>[]) {
        switch (marker.kind) {
          case RouteMarkerKind.junction:
            closePassage(marker.label);
            currentFrom = marker.label;
            currentInfo = marker.next;
          case RouteMarkerKind.bend:
            // A node of its own that no other passage reaches: the exit
            // runs straight through it.
            final bend = '$_bendNodePrefix${bends++}';
            closePassage(bend);
            currentFrom = bend;
            currentInfo = marker.next;
          case RouteMarkerKind.turnBack:
            final known = {
              overheadEntranceNode,
              for (final p in passages) ...[p.fromNode, p.toNode],
              currentFrom,
            };
            if (!known.contains(marker.label)) {
              ignored.add(marker);
              continue;
            }
            final sideEnd = '\u0000end${sideEnds++}';
            closePassage(sideEnd);
            final path = shortestPath(
              passages,
              pace,
              from: sideEnd,
              to: marker.label,
            );
            if (path == null) {
              ignored.add(marker);
              currentFrom = sideEnd;
              currentInfo = marker.next;
              continue;
            }
            final generated = <PlanSegment>[];
            var n = 0;
            for (final step in path) {
              final legs = _stepLegs(step, pace);
              var offset = 0;
              final total = legs.fold(0, (s, l) => s + l.durationSeconds);
              for (final leg in legs) {
                if (leg.durationSeconds <= 0) continue;
                wayIn.add(
                  WayInPiece(
                    leg: leg,
                    startSeconds: clock,
                    step: step,
                    stepOffsetSeconds: offset,
                    stepTotalSeconds: total,
                  ),
                );
                offset += leg.durationSeconds;
                clock += leg.durationSeconds;
                generated.add(
                  PlanSegment(
                    id:
                        '$overheadSegmentIdPrefix${plan.id}-back-'
                        '${marker.id}-${n++}',
                    targetDepth: leg.endDepth,
                    durationSeconds: leg.durationSeconds,
                    tankId: leg.tankId,
                    gasMix: leg.gasMix,
                  ),
                );
                depth = leg.endDepth;
              }
            }
            generatedAfter.putIfAbsent(originalId, () => []).addAll(generated);
            currentStart = wayIn.length;
            currentFrom = marker.label;
            currentInfo = marker.next;
        }
      }
    }
    const endNode = '\u0000end';
    closePassage(endNode);
    // A route ending on a marker leaves an empty last passage.
    final usable = [
      for (final p in passages)
        if (p.legs.isNotEmpty || p.fromNode != p.toNode) p,
    ];

    final exit =
        shortestPath(
          usable,
          pace,
          from: wayIn.isEmpty ? overheadEntranceNode : endNode,
          to: overheadEntranceNode,
        ) ??
        const <PassageStep>[];
    final exitSegments = <PlanSegment>[];
    var n = 0;
    for (final step in exit) {
      for (final leg in _stepLegs(step, pace)) {
        if (leg.durationSeconds <= 0) continue;
        exitSegments.add(
          PlanSegment(
            id: '$overheadSegmentIdPrefix${plan.id}-exit-${n++}',
            targetDepth: leg.endDepth,
            durationSeconds: leg.durationSeconds,
            tankId: leg.tankId,
            gasMix: leg.gasMix,
          ),
        );
      }
    }
    if (exitSegments.isNotEmpty) generatedAfter[''] = exitSegments;

    return OverheadRoute._(
      userSegments: user,
      wayIn: List.unmodifiable(wayIn),
      passages: List.unmodifiable(passages),
      exitSteps: exit,
      generatedAfter: generatedAfter,
      ignoredMarkers: ignored,
      paceMpm: pace,
      ascentRate: ascentRate,
    );
  }

  /// The legs of [step] in the order swum, with current on the way back.
  static List<RouteLeg> _stepLegs(PassageStep step, double pace) {
    if (step.forward) return step.passage.legs;
    final factor = step.passage.backwardFactor(pace) ?? 1;
    return [
      for (final l in step.passage.legs.reversed) l.reversed().scaled(factor),
    ];
  }
}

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
