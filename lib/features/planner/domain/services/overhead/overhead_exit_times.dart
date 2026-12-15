import 'dart:math' as math;

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart';

/// When each of [route]'s exit steps ends as the engine flew the dive, run
/// time in seconds, for [OverheadRoute.withFlownExit] (#5540).
///
/// A step whose last exit segment was flown as generated ends when that
/// segment does, by [segmentEnds] (see `flownSegmentEnds`). A step of the
/// final climb that [flown] cut at a stop, or left out, the engine flies in
/// its own ascent: it ends when [schedule] first reaches the step's depth
/// after the segments end.
List<int> flownExitEnds({
  required OverheadRoute route,
  required Map<String, int> segmentEnds,
  required List<PlanSegment> flown,
  required List<PlanScheduleRow> schedule,
}) {
  final byId = {for (final s in flown) s.id: s};
  final segmentsEnd = segmentEnds.values.fold(0, math.max);
  // The exit starts where the flown way in ends: after the last segment
  // that is not the exit's.
  final exitIds = {
    for (final s in route.generatedAfter[''] ?? const <PlanSegment>[]) s.id,
  };
  final wayInEnd = [
    for (final s in flown)
      if (!exitIds.contains(s.id)) ?segmentEnds[s.id],
  ].fold(route.wayInSeconds, math.max);
  final result = <int>[];
  var last = wayInEnd;
  for (final target in route.exitStepTargets) {
    final id = target.segmentId;
    final segment = id == null ? null : byId[id];
    final flownEnd = id == null ? null : segmentEnds[id];
    int at;
    if (id == null) {
      at = last;
    } else if (segment != null &&
        flownEnd != null &&
        (segment.targetDepth - target.depth).abs() < 1e-6) {
      at = flownEnd;
    } else {
      at =
          scheduleArrival(schedule, after: segmentsEnd, depth: target.depth) ??
          last;
    }
    last = math.max(at, last);
    result.add(last);
  }
  return result;
}

/// When [schedule] first reaches [depth] or shallower after [after]
/// seconds: on arrival at a stop, partway up a travel line, or partway up
/// the travel a line folds in. Never before [after].
@visibleForTesting
int? scheduleArrival(
  List<PlanScheduleRow> schedule, {
  required int after,
  required double depth,
}) {
  double? previousDepth;
  for (final row in schedule) {
    if (row.runtimeSeconds <= after) {
      previousDepth = row.depthMeters;
      continue;
    }
    if (row.depthMeters <= depth + 1e-6) {
      // The travel folded into the line comes before it, deepest first.
      final folded = row.foldedTravel;
      if (folded.isNotEmpty) {
        var t =
            row.startRuntimeSeconds -
            folded.fold<int>(0, (sum, stretch) => sum + stretch.seconds);
        for (final stretch in folded) {
          final from = stretch.fromDepthMeters;
          final to = stretch.toDepthMeters;
          if (from <= depth + 1e-6) return math.max(t, after);
          if (to <= depth + 1e-6) {
            final share = (from - depth) / (from - to);
            return math.max(t + (stretch.seconds * share).round(), after);
          }
          t += stretch.seconds;
        }
      }
      final start = math.max(row.runtimeSeconds - row.durationSeconds, after);
      final from = previousDepth ?? row.depthMeters;
      if (row.kind == PlanScheduleRowKind.stop || from <= depth) return start;
      final share = (from - depth) / (from - row.depthMeters);
      return start + ((row.runtimeSeconds - start) * share).round();
    }
    previousDepth = row.depthMeters;
  }
  return null;
}
