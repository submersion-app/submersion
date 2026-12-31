import 'dart:math' as math;

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/entities/overhead/route_entry.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_paths.dart';
import 'package:submersion/features/planner/domain/services/overhead/route_entry_resolver.dart';
import 'package:submersion/features/planner/domain/services/segment_rate_split.dart';

export 'overhead_paths.dart';
export 'overhead_route_times.dart';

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

/// The node name the route gives a bend: one of its own, which no other
/// passage reaches. Every node the route names itself starts with a NUL
/// character, which no label the diver types holds.
const overheadBendNodePrefix = '\u0000bend';

/// The node where the way in ends: the furthest the team swims before the
/// exit. The ends of side passages are named after it with a number.
const overheadWayInEndNode = '\u0000end';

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

  /// Whether the team first swam this passage towards the entrance, as a
  /// loop closing on a junction nearer the entrance does. A current stored
  /// before issue #6156 flows out or in, so on such a passage one that
  /// flows out is with the team the way it was swum.
  final bool swumOut;

  /// Seconds into the way in when the team first reached its end. A passage
  /// with nothing swum in it is passed at once, so no piece of the way in
  /// tells.
  final int doneSeconds;

  const RoutePassage({
    required this.index,
    required this.fromNode,
    required this.toNode,
    required this.legs,
    required this.info,
    this.swumOut = false,
    this.doneSeconds = 0,
  });

  int get forwardSeconds => legs.fold(0, (sum, l) => sum + l.durationSeconds);

  /// The current against the team the way the passage was first swum,
  /// metres per minute; negative when it is with them.
  double get againstMetersPerMinute {
    final c = info.currentMetersPerMinute ?? 0;
    return swumOut && !info.asSwum ? -c : c;
  }

  double _against({bool withCurrent = true}) =>
      withCurrent ? againstMetersPerMinute : 0;

  /// The factor on the forward time for swimming this passage the other way
  /// at [paceMpm] against or with its current; null when the team cannot
  /// make way. Without current, 1.
  double? backwardFactor(double paceMpm, {bool withCurrent = true}) {
    final c = _against(withCurrent: withCurrent);
    if (c == 0) return 1;
    final forward = paceMpm - c;
    final backward = paceMpm + c;
    if (forward <= 0 || backward <= 0) return null;
    return forward / backward;
  }

  /// Whether the team can swim this passage the way it was first swum.
  bool forwardBlocked(double paceMpm) {
    final c = _against();
    return c != 0 && paceMpm - c <= 0;
  }

  /// Distance in metres, for the route sketch: the forward time at the speed
  /// over ground. Without current it is a relative length at the pace.
  double lengthMeters(double paceMpm) {
    final c = _against();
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

  /// Ambient pressure at a depth, in the plan's water and at its altitude:
  /// the way out is the one that needs the least gas (issue #6156).
  final PressureAt pressureAt;

  /// The index of the passage each of the diver's segments lies in, by
  /// segment id.
  final Map<String, int> passageOfSegment;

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
    required this.pressureAt,
    required this.passageOfSegment,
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
    pressureAt: pressureAt,
    passageOfSegment: passageOfSegment,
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
      final swum = [
        for (final l in stepLegs(step, paceMpm))
          if (l.durationSeconds > 0) l,
      ];
      count += swum.length;
      // The depth of the last leg swum: it is the one a segment stands for.
      if (swum.isNotEmpty) depth = swum.last.endDepth;
      result.add((
        segmentId: swum.isEmpty || count > exit.length
            ? null
            : exit[count - 1].id,
        depth: depth,
      ));
    }
    return result;
  }

  /// When each exit step ends, run time in seconds: as flown when
  /// known (see [withFlownExit]), else at the team pace.
  List<int> get exitStepEnds {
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
      // A plan with no ascent rate (a hand-written file can carry 0) sets
      // no least time, as the engine's own ascent then takes none.
      final atRate = ascentRate > 0
          ? ((depth - target) / ascentRate * 60).ceil()
          : 0;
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

  /// Whether any passage of the way in cannot be swum against its current.
  /// A loop around such a passage does not help: while the team is still in
  /// it, back is against the current and onward was never seen, so
  /// [exitLegsAt] has no way out there.
  bool get blockedByCurrent =>
      passages.any((p) => p.forwardBlocked(paceMpm)) ||
      passages.any((p) => p.backwardFactor(paceMpm) == null);

  /// The exit that needs the least gas from [seconds] into the way in, through the
  /// passages dived by then, as the legs swum in order; null when current
  /// cuts the team off. The final climb to the entrance rises no faster
  /// than [ascentRate], as the profile flies it (D25).
  List<RouteLeg>? exitLegsAt(int seconds, {bool withCurrent = true}) {
    final legs = _exitLegsAt(seconds, withCurrent: withCurrent);
    return legs == null ? null : _climbingAtRate(legs);
  }

  /// [exitLegsAt] for each of [seconds]. The ways out are searched once for
  /// each set of passages swum by then, not once for every point: the team
  /// check reads hundreds of points, and only a passage swum end to end
  /// changes them.
  Map<int, List<RouteLeg>?> exitLegsAtEach(
    Iterable<int> seconds, {
    bool withCurrent = true,
  }) {
    final searched = <String, Map<String, List<WayOut>>>{};
    return {
      for (final t in seconds)
        t: switch (_exitLegsAt(
          t,
          withCurrent: withCurrent,
          searched: searched,
        )) {
          final legs? => _climbingAtRate(legs),
          null => null,
        },
    };
  }

  /// [legs] with their final climb to the surface, the rising legs at the
  /// end, stretched to take at least as long as [ascentRate] allows.
  List<RouteLeg> _climbingAtRate(List<RouteLeg> legs) {
    if (legs.isEmpty || legs.last.endDepth > 0 || ascentRate <= 0) {
      return legs;
    }
    var start = legs.length;
    while (start > 0 && legs[start - 1].endDepth < legs[start - 1].startDepth) {
      start--;
    }
    return [
      ...legs.sublist(0, start),
      for (final leg in legs.sublist(start))
        RouteLeg(
          startDepth: leg.startDepth,
          endDepth: leg.endDepth,
          durationSeconds: math.max(
            leg.durationSeconds,
            ((leg.startDepth - leg.endDepth) / ascentRate * 60).ceil(),
          ),
          tankId: leg.tankId,
          gasMix: leg.gasMix,
        ),
    ];
  }

  /// [searched] keeps the ways out already found, by the passages swum,
  /// for a caller that reads many points (see [exitLegsAtEach]).
  List<RouteLeg>? _exitLegsAt(
    int seconds, {
    required bool withCurrent,
    Map<String, Map<String, List<WayOut>>>? searched,
  }) {
    if (wayIn.isEmpty) return const [];
    final clamped = seconds.clamp(0, wayInSeconds);
    var index = wayIn.indexWhere((p) => clamped < p.endSeconds);
    if (index < 0) index = wayIn.length - 1;
    final piece = wayIn[index];
    final swum = piece.stepOffsetSeconds + (clamped - piece.startSeconds);
    // A generated return is swum at its current's pace (see _stepLegs), but
    // partialStepLegs cuts the passage's own legs: measure it in those.
    final returnFactor = piece.step.forward
        ? 1.0
        : piece.step.passage.backwardFactor(paceMpm) ?? 1.0;
    final behind = returnFactor == 1.0 ? swum : (swum / returnFactor).round();

    // Passages swum end to end by then: only those lead anywhere.
    final complete = <int>{
      for (final p in passages)
        if (p.doneSeconds <= clamped) p.index,
    };
    Map<String, List<WayOut>> search() => cheapestExits(
      [
        for (final p in passages)
          if (complete.contains(p.index)) p,
      ],
      paceMpm,
      pressureAt: pressureAt,
      withCurrent: withCurrent,
      ascentRate: ascentRate,
    );
    final distances = searched == null
        ? search()
        : searched.putIfAbsent((complete.toList()..sort()).join(','), search);

    final step = piece.step;
    final options = <({List<RouteLeg> legs, String node, bool passageForward})>[
      // Back along what is behind the team on this traversal.
      (
        legs: partialStepLegs(step, behind, towardsStart: true),
        node: step.startNode,
        passageForward: !step.forward,
      ),
      // Onward only through a passage already swum end to end.
      if (complete.contains(step.passage.index))
        (
          legs: partialStepLegs(step, behind, towardsStart: false),
          node: step.endNode,
          passageForward: step.forward,
        ),
    ];

    List<RouteLeg>? best;
    double? bestCost;
    for (final option in options) {
      final factor = option.passageForward
          ? 1.0
          : step.passage.backwardFactor(paceMpm, withCurrent: withCurrent);
      if (factor == null) continue;
      final head = [for (final l in option.legs) l.scaled(factor)];
      for (final tail in distances[option.node] ?? const <WayOut>[]) {
        final swum = legsCost(
          head,
          pressureAt,
          ascentRate: ascentRate,
          climbs: tail.climbs,
        );
        final cost = swum.cost + tail.cost;
        if (bestCost == null || cost < bestCost) {
          bestCost = cost;
          best = [...head, ...tail.legs];
        }
      }
    }
    return best;
  }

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
    // The conditions PlanEngine.environmentFor computes the plan in.
    final environment = DiveEnvironment.forConditions(
      altitudeMeters: plan.altitude == 0 ? null : plan.altitude,
      waterType: plan.waterType ?? WaterType.salt,
      salinityPpt: plan.salinityPpt,
    );
    double pressureAt(double depth) => environment.pressureAtDepth(depth);
    final compiled = overhead.entry == null
        ? (entrance: overhead.entrancePassage, markers: overhead.markers)
        : compileRouteEntry(overhead.route, [for (final s in user) s.id]);
    final markersAfter = <String, List<RouteMarker>>{};
    final userIds = {for (final s in user) s.id};
    final ignored = <RouteMarker>[];
    for (final marker in compiled.markers) {
      if (marker.afterSegmentId != RouteJunction.atStart &&
          !userIds.contains(marker.afterSegmentId)) {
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
    String ownIdOf(String id) => id.endsWith(rateSplitHoldIdSuffix)
        ? id.substring(0, id.length - rateSplitHoldIdSuffix.length)
        : id;
    final lastPieceOf = <String, int>{};
    for (var i = 0; i < expanded.length; i++) {
      lastPieceOf[ownIdOf(expanded[i].id)] = i;
    }

    final passages = <RoutePassage>[];
    final wayIn = <WayInPiece>[];
    final generatedAfter = <String, List<PlanSegment>>{};
    var currentFrom = overheadEntranceNode;
    var currentInfo = compiled.entrance;
    var currentLegs = <RouteLeg>[];
    var currentStart = 0;
    var clock = 0;
    var depth = 0.0;
    var sideEnds = 0;
    var bends = 0;
    final passageOfSegment = <String, int>{};

    void closePassage(String toNode) {
      final passage = RoutePassage(
        index: passages.length,
        fromNode: currentFrom,
        toNode: toNode,
        legs: List.unmodifiable(currentLegs),
        // A passage with nothing swum in it only joins two nodes: the
        // current the diver set for it would bar the exit through a place
        // the team never is.
        info: currentLegs.isEmpty ? PassageInfo.empty : currentInfo,
        swumOut: passageLeadsOut(passages, pace, from: currentFrom, to: toNode),
        doneSeconds: clock,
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

    // A T before every segment is at the entrance, and so are the others
    // there: a start at one of them is no swim.
    for (final marker
        in markersAfter[RouteJunction.atStart] ?? const <RouteMarker>[]) {
      if (marker.kind == RouteMarkerKind.junction) {
        closePassage(marker.label);
      } else if (!passages.any((p) => p.toNode == marker.label)) {
        ignored.add(marker);
        continue;
      }
      currentFrom = marker.label;
      currentInfo = marker.next;
    }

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
      passageOfSegment.putIfAbsent(ownIdOf(segment.id), () => passages.length);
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
            final bend = '$overheadBendNodePrefix${bends++}';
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
            // Through passages dived so far, as the exit: a loop closed
            // since the junction is left out.
            final path = cheapestPath(
              passages,
              pace,
              from: sideEnd,
              to: marker.label,
              pressureAt: pressureAt,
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
              final legs = stepLegs(step, pace);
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
    const endNode = overheadWayInEndNode;
    closePassage(endNode);
    // A route ending on a marker leaves an empty last passage.
    final usable = [
      for (final p in passages)
        if (p.legs.isNotEmpty || p.fromNode != p.toNode) p,
    ];

    final exit =
        cheapestPath(
          usable,
          pace,
          pressureAt: pressureAt,
          ascentRate: ascentRate,
          from: wayIn.isEmpty ? overheadEntranceNode : endNode,
          to: overheadEntranceNode,
        ) ??
        const <PassageStep>[];
    final exitSegments = <PlanSegment>[];
    var n = 0;
    for (final step in exit) {
      for (final leg in stepLegs(step, pace)) {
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
      // The empty passage a route ending on a marker leaves only joins the
      // end to that marker's node for the exit: it was never swum, so it
      // has no heading or current for the sketch, the scale or the checks.
      passages: List.unmodifiable([
        for (final p in passages)
          if (p.legs.isNotEmpty || p.toNode != endNode) p,
      ]),
      exitSteps: exit,
      generatedAfter: generatedAfter,
      ignoredMarkers: ignored,
      paceMpm: pace,
      pressureAt: pressureAt,
      passageOfSegment: Map.unmodifiable(passageOfSegment),
      ascentRate: ascentRate,
    );
  }

  /// The legs of [step] in the order swum, with current on the way back.
  static List<RouteLeg> stepLegs(PassageStep step, double pace) {
    if (step.forward) return step.passage.legs;
    final factor = step.passage.backwardFactor(pace) ?? 1;
    return [
      for (final l in step.passage.legs.reversed) l.reversed().scaled(factor),
    ];
  }
}
