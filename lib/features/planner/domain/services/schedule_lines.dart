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
  /// line's. At least one minute for any line that takes time at all.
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
List<ScheduleLine> scheduleLines(List<PlanScheduleRow> rows) {
  final lines = <ScheduleLine>[];
  var previousMinutes = 0;
  for (final row in rows) {
    final minutes = printedRuntimeMinutes(
      previousMinutes: previousMinutes,
      runtimeSeconds: row.runtimeSeconds,
      durationSeconds: row.durationSeconds,
    );
    lines.add(
      ScheduleLine(
        row: row,
        runtimeMinutes: minutes,
        durationMinutes: minutes - previousMinutes,
      ),
    );
    previousMinutes = minutes;
  }
  return lines;
}

/// The runtime a line ending at [runtimeSeconds] prints after a line printed
/// at [previousMinutes]: to the nearest minute, and at least one minute on
/// when the line takes any time at all, as [scheduleLines] prints it.
int printedRuntimeMinutes({
  required int previousMinutes,
  required int runtimeSeconds,
  required int durationSeconds,
}) {
  final minutes = ScheduleLine.minutesOf(runtimeSeconds);
  return durationSeconds > 0 && minutes <= previousMinutes
      ? previousMinutes + 1
      : minutes;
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
