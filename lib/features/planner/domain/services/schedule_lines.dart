import 'dart:math' as math;

import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';

/// A [PlanScheduleRow] with the whole-minute numbers a table prints.
///
/// A slate shows minutes, but travel legs end at odd seconds (3 m at
/// 6 m/min is thirty seconds) while stops end on whole minutes. Printing each
/// line's own duration rounded would make the column stop adding up to the
/// runtime beside it. So the runtime is rounded to the nearest minute and
/// each duration is the difference between consecutive printed runtimes:
/// whatever a travel leg's minute overstates, the stop after it gives back.
/// The column always sums to the runtime, which is what a diver checks it
/// against. This is how Subsurface's plan table reads too.
class ScheduleLine {
  const ScheduleLine({
    required this.row,
    required this.runtimeMinutes,
    required this.durationMinutes,
  });

  final PlanScheduleRow row;

  /// The row's end time to the nearest whole minute.
  final int runtimeMinutes;

  /// The printed duration: this line's [runtimeMinutes] less the previous
  /// line's. At least one minute for any line that takes time at all, but for
  /// a leg of seconds before a line that needs the minute, which prints none.
  final int durationMinutes;

  /// Half-up rounding of a runtime in seconds to whole minutes.
  static int minutesOf(int seconds) => (seconds + 30) ~/ 60;

  /// [durationMinutes] as a table prints it, then any air break within it
  /// rounded up to a whole minute. [minuteMark] closes each number.
  String durationLabel([String minuteMark = '']) {
    final base = '$durationMinutes$minuteMark';
    if (row.airBreakSeconds == 0) return base;
    return '$base (+${(row.airBreakSeconds / 60).ceil()}$minuteMark)';
  }
}

/// The printable lines for [rows], in order.
///
/// A line that takes any time prints at least one minute and advances the
/// runtime by at least one, even when its end rounds back onto the previous
/// line's minute. A thirty-second leg between stops therefore prints as
/// "1 min" and the stop after it gives that minute back, exactly as
/// Subsurface prints a twenty-second leg. Printing the odd seconds instead
/// was tried and read as minutes at a glance; a slate has one unit.
///
/// A stop prints the minute it is left at: where the lines before it have
/// used that minute up, they give way instead ([_makeRoomForStop]), down to
/// a leg that prints no minute of its own. A stop of no duration has no minute
/// to keep, so nothing gives way to it.
///
/// A descent or an ascent never prints fewer whole minutes than it takes: a
/// leg of seconds before it gives its minute back ([_keepTravelMinutes]).
///
/// Lines that end at the same second print the same runtime: a line of no
/// duration keeps the minute of the line before it.
List<ScheduleLine> scheduleLines(List<PlanScheduleRow> rows) {
  final printed = <int>[];
  for (final (index, row) in rows.indexed) {
    printed.add(
      printedRuntimeMinutes(
        previousMinutes: printed.lastOrNull ?? 0,
        runtimeSeconds: row.runtimeSeconds,
        durationSeconds: row.durationSeconds,
      ),
    );
    if (row.kind == PlanScheduleRowKind.stop && row.durationSeconds > 0) {
      _makeRoomForStop(rows, printed, index);
    } else if (_travelMinutes(row) > 0) {
      _keepTravelMinutes(rows, printed, index);
    }
  }
  return [
    for (final (index, row) in rows.indexed)
      ScheduleLine(
        row: row,
        runtimeMinutes: printed[index],
        durationMinutes: printed[index] - (index == 0 ? 0 : printed[index - 1]),
      ),
  ];
}

/// Moves the [printed] runtimes before the stop at [stopIndex] down where
/// they have pushed it past the minute it ends in.
///
/// A stop held only to the dive clock's next minute can last seconds
/// (#5929), so the leg to it can round up to the very minute the stop ends
/// at. Left alone, the stop and every stop after it would print a minute
/// late. The leg gives way instead, and the bottom before it when the leg
/// needs its minutes. Where one minute a line is still too many, as on a short
/// leg up from a level the diver planned, a leg of under a minute shares the
/// minute of the line before it. Two stops that end in one minute cannot share
/// it, nor can a longer leg print less than it takes: the stop prints a minute
/// late, which only ever holds the diver longer.
void _makeRoomForStop(
  List<PlanScheduleRow> rows,
  List<int> printed,
  int stopIndex,
) {
  final minute = ScheduleLine.minutesOf(rows[stopIndex].runtimeSeconds);
  final lowered =
      _loweredTo(minute, rows, printed, stopIndex, legsShare: false) ??
      _loweredTo(minute, rows, printed, stopIndex, legsShare: true) ??
      _loweredTo(minute + 1, rows, printed, stopIndex, legsShare: true);
  if (lowered != null) _lower(printed, lowered);
}

/// Gives the leg at [legIndex] the whole minutes it takes, where the
/// [printed] runtimes before it have left it fewer.
///
/// A leg of seconds rounds up to a minute, which can leave the leg after it
/// one minute for two of travel, read as twice the planned rate. The lines
/// before the leg give way as they do for a stop. Where they cannot, the leg
/// prints later than it ends, which only ever holds the diver longer.
void _keepTravelMinutes(
  List<PlanScheduleRow> rows,
  List<int> printed,
  int legIndex,
) {
  if (legIndex == 0) return;
  final before = legIndex - 1;
  final travel = _travelMinutes(rows[legIndex]);
  final minute = printed[legIndex] - travel;
  final lowered =
      _loweredTo(minute, rows, printed, before, legsShare: false) ??
      _loweredTo(minute, rows, printed, before, legsShare: true);
  if (lowered != null) return _lower(printed, lowered);
  printed[legIndex] = printed[before] + travel;
}

/// Prints the [lowered] minutes, by index, in place of those in [printed].
void _lower(List<int> printed, Map<int, int> lowered) {
  for (final MapEntry(key: index, value: minutes) in lowered.entries) {
    printed[index] = minutes;
  }
}

/// The lines to lower, by index, for the line at [last] to print [minute] at
/// the latest, or null when they cannot make that much room.
///
/// No line goes below the minute its own end falls in, and no timed stop below
/// the minute its end is nearest to: printed any lower, a level the diver
/// planned to hold would be left early. A descent or an ascent keeps the whole
/// minutes it takes: printed in fewer, it would read as a faster leg than the
/// one planned. With [legsShare], one of under a minute may print the same
/// minute as the line before it.
Map<int, int>? _loweredTo(
  int minute,
  List<PlanScheduleRow> rows,
  List<int> printed,
  int last, {
  required bool legsShare,
}) {
  final lowered = <int, int>{};
  var latest = minute;
  for (var i = last; i >= 0 && printed[i] > latest; i--) {
    final row = rows[i];
    final timed = row.durationSeconds > 0;
    final lowest = timed && row.kind == PlanScheduleRowKind.stop
        ? ScheduleLine.minutesOf(row.runtimeSeconds)
        : row.runtimeSeconds ~/ 60;
    if (latest < lowest) return null;
    lowered[i] = latest;
    if (!timed) continue;
    final shares = legsShare && i > 0 && _travels(row);
    latest -= math.max(shares ? 0 : 1, _travelMinutes(row));
  }
  // A timed first line still prints at least one minute.
  return latest < 0 ? null : lowered;
}

bool _travels(PlanScheduleRow row) => switch (row.kind) {
  PlanScheduleRowKind.descent || PlanScheduleRowKind.ascent => true,
  PlanScheduleRowKind.level || PlanScheduleRowKind.stop => false,
};

/// The whole minutes [row] travels for, or none for a line that holds a depth.
int _travelMinutes(PlanScheduleRow row) =>
    _travels(row) ? row.durationSeconds ~/ 60 : 0;

/// The runtime a line ending at [runtimeSeconds] prints after a line printed
/// at [previousMinutes]: to the nearest minute, and at least one minute on
/// when the line takes any time at all, or that same minute when it takes
/// none. [scheduleLines] prints it so too, unless a line after it needs the
/// minute or the line is a leg that takes more of them.
int printedRuntimeMinutes({
  required int previousMinutes,
  required int runtimeSeconds,
  required int durationSeconds,
}) {
  final minutes = ScheduleLine.minutesOf(runtimeSeconds);
  if (minutes > previousMinutes) return minutes;
  return durationSeconds > 0 ? previousMinutes + 1 : previousMinutes;
}

/// A whole plan of [runtimeSeconds] as its table's last line prints it when
/// only the total is known: [printedRuntimeMinutes] of one line from the
/// surface, so a plan of under a minute reads one minute, never none.
int printedPlanRuntimeMinutes(int runtimeSeconds) => printedRuntimeMinutes(
  previousMinutes: 0,
  runtimeSeconds: runtimeSeconds,
  durationSeconds: runtimeSeconds,
);

/// The direction glyph a slate prints in front of a line: descending,
/// level, ascending, or holding a stop.
String scheduleRowGlyph(PlanScheduleRowKind kind) => switch (kind) {
  PlanScheduleRowKind.descent => '↘',
  PlanScheduleRowKind.level => '→',
  PlanScheduleRowKind.ascent => '↗',
  PlanScheduleRowKind.stop => '−',
};
