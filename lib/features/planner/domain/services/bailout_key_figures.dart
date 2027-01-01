import 'dart:math' as math;

import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/bailout_solver.dart';
import 'package:submersion/features/planner/domain/services/schedule_lines.dart';
import 'package:submersion/features/planner/domain/services/schedule_minutes.dart';

/// The figures of a bailout ascent a diver learns by heart (issue #5924):
/// where the first stop is, and how long it takes to 6 m and to the surface.
/// Times run from the moment the loop fails, in the minutes its runtime table
/// prints (issue #5038).
class BailoutKeyFigures {
  const BailoutKeyFigures({
    required this.firstStopMeters,
    required this.minutesToShallow,
    required this.minutesToSurface,
  });

  /// The depth [minutesToShallow] runs to, where the last long stops are held.
  static const double shallowMeters = 6;

  // A 20 ft stop is a little deeper than 6 m and is that same stop.
  static const double _shallowTolerance = 0.15;

  /// The first decompression stop, or null when the ascent owes none. A stop
  /// held only for a gas switch is not one.
  final double? firstStopMeters;

  /// Until the diver reaches [shallowMeters], or null when the loop fails no
  /// deeper than that.
  final int? minutesToShallow;

  final int minutesToSurface;

  factory BailoutKeyFigures.of(BailoutOutcome outcome) {
    final minutes = bailoutScheduleMinutes(outcome);
    final reached = _secondsAtShallow(outcome);
    return BailoutKeyFigures(
      firstStopMeters: outcome.ocStops
          .where((stop) => !stop.isGasSwitchOnly)
          .firstOrNull
          ?.depthMeters,
      minutesToShallow: reached == null
          ? null
          : (_printedMinutesAt(reached, outcome.worstCaseRows) -
                    minutes.ascentStart)
                .clamp(0, minutes.tts),
      minutesToSurface: minutes.tts,
    );
  }

  /// The runtime the table of [rows] gives [seconds]. Where a row ends there,
  /// that row's. Within a row, as on the way to a stop that carries its own
  /// travel, what the table would print for a leg ending there: at least a
  /// minute after the row before, and never past the row itself.
  static int _printedMinutesAt(int seconds, List<PlanScheduleRow> rows) {
    ScheduleLine? before;
    for (final line in scheduleLines(rows)) {
      if (line.row.runtimeSeconds == seconds) return line.runtimeMinutes;
      if (line.row.runtimeSeconds > seconds) {
        final printed = printedRuntimeMinutes(
          previousMinutes: before?.runtimeMinutes ?? 0,
          runtimeSeconds: seconds,
          durationSeconds: seconds - (before?.row.runtimeSeconds ?? 0),
        );
        return math.min(printed, line.runtimeMinutes);
      }
      before = line;
    }
    return before?.runtimeMinutes ?? ScheduleLine.minutesOf(seconds);
  }

  /// The runtime at which the ascent reaches [shallowMeters].
  static int? _secondsAtShallow(BailoutOutcome outcome) {
    final worst = outcome.worstCase;
    const reachedAt = shallowMeters + _shallowTolerance;
    if (worst.depthMeters <= reachedAt) return null;
    final path = <(int, double)>[
      (worst.ascentStartRuntimeSeconds, worst.depthMeters),
      for (final stop in outcome.ocStops) ...[
        (stop.arrivalRuntimeSeconds, stop.depthMeters),
        (stop.arrivalRuntimeSeconds + stop.durationSeconds, stop.depthMeters),
      ],
      (worst.runtimeSeconds + worst.ttsSeconds, 0),
    ];
    for (var i = 1; i < path.length; i++) {
      final (time, depth) = path[i];
      if (depth > reachedAt) continue;
      if (depth >= shallowMeters) return time;
      final (fromTime, fromDepth) = path[i - 1];
      final share = (fromDepth - shallowMeters) / (fromDepth - depth);
      return fromTime + ((time - fromTime) * share).round();
    }
    return null;
  }
}
