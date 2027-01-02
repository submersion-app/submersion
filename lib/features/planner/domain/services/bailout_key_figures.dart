import 'dart:math' as math;

import 'package:submersion/core/constants/units.dart';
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

  /// The depth [minutesToShallow] runs to for a diver reading [unit], where
  /// the last long stops are held: 6 m, or 20 ft, which is a little deeper.
  static double shallowMetersIn(DepthUnit unit) => switch (unit) {
    DepthUnit.meters => 6,
    DepthUnit.feet => DepthUnit.feet.convert(20, DepthUnit.meters),
  };

  // 20 ft is kept as 6.096 m or rounded to 6.1 m. Any stop deeper than that is
  // still to be held, so its time counts.
  static const double _sameDepth = 0.01;

  // A stop this little above the depth is where the diver stops for it, as at
  // 6 m for 20 ft. Its arrival is then the time the stop table prints.
  static const double _justAbove = 0.15;

  /// The first stop the table lists, one held only to switch gas included, or
  /// null when the ascent goes straight to the surface.
  final double? firstStopMeters;

  /// Until the diver reaches [shallowMetersIn] the unit asked for, or null when
  /// the loop fails no deeper than that.
  final int? minutesToShallow;

  final int minutesToSurface;

  factory BailoutKeyFigures.of(
    BailoutOutcome outcome, {
    DepthUnit unit = DepthUnit.meters,
  }) {
    final minutes = bailoutScheduleMinutes(outcome);
    final reached = _secondsAt(shallowMetersIn(unit), outcome);
    return BailoutKeyFigures(
      firstStopMeters: outcome.ocStops.firstOrNull?.depthMeters,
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

  /// The runtime at which the ascent reaches [meters].
  static int? _secondsAt(double meters, BailoutOutcome outcome) {
    final worst = outcome.worstCase;
    final reachedAt = meters + _sameDepth;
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
      if (depth >= meters - _justAbove) return time;
      final (fromTime, fromDepth) = path[i - 1];
      final share = (fromDepth - meters) / (fromDepth - depth);
      return fromTime + ((time - fromTime) * share).round();
    }
    return null;
  }
}
