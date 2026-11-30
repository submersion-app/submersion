import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/bailout_solver.dart';
import 'package:submersion/features/planner/domain/services/schedule_lines.dart';

/// A schedule's figures in the whole minutes its runtime table prints, so
/// the stop tags, Deco, TTS and runtime shown beside the table add up with
/// it (issue #5038).
class ScheduleMinutes {
  const ScheduleMinutes({
    required this.runtime,
    required this.ascentStart,
    required this.tts,
    required this.deco,
    required this.stopMinutes,
  });

  /// The last line's printed runtime.
  final int runtime;

  /// The printed runtime where the ascent starts: the end of the bottom, or
  /// the bailout's worst-case instant.
  final int ascentStart;

  /// [runtime] less the printed runtime where the ascent starts.
  final int tts;

  /// The stop lines' printed minutes, switch-only stops left out.
  final int deco;

  /// Each stop line's printed minutes, by the runtime in seconds its stop
  /// ends at.
  final Map<int, int> stopMinutes;
}

/// The printed minutes of [rows], whose ascent starts at
/// [ascentStartSeconds]. Stops ending at one of [switchOnlyStopEnds] are
/// held for a gas switch alone and are no deco, nor, with
/// [decoFromAscentStart], are stops before the ascent starts.
ScheduleMinutes scheduleMinutes(
  List<PlanScheduleRow> rows, {
  required int ascentStartSeconds,
  Set<int> switchOnlyStopEnds = const {},
  bool decoFromAscentStart = false,
}) {
  final lines = scheduleLines(rows);
  if (lines.isEmpty) {
    return const ScheduleMinutes(
      runtime: 0,
      ascentStart: 0,
      tts: 0,
      deco: 0,
      stopMinutes: {},
    );
  }
  final stopMinutes = <int, int>{};
  var deco = 0;
  var ascentStart = ScheduleLine.minutesOf(ascentStartSeconds);
  for (final line in lines) {
    if (line.row.runtimeSeconds == ascentStartSeconds) {
      ascentStart = line.runtimeMinutes;
    }
    if (line.row.kind != PlanScheduleRowKind.stop) continue;
    stopMinutes[line.row.runtimeSeconds] = line.durationMinutes;
    final beforeAscent = line.row.runtimeSeconds <= ascentStartSeconds;
    if (!switchOnlyStopEnds.contains(line.row.runtimeSeconds) &&
        !(decoFromAscentStart && beforeAscent)) {
      deco += line.durationMinutes;
    }
  }
  final runtime = lines.last.runtimeMinutes;
  return ScheduleMinutes(
    runtime: runtime,
    ascentStart: ascentStart,
    tts: runtime - ascentStart,
    deco: deco,
    stopMinutes: stopMinutes,
  );
}

/// [outcome]'s printed minutes: its ascent starts where its authored legs end.
ScheduleMinutes planScheduleMinutes(PlanOutcome outcome) => scheduleMinutes(
  outcome.schedule,
  ascentStartSeconds: outcome.runtimeSeconds - outcome.ttsAtBottom,
  switchOnlyStopEnds: _switchOnlyEnds(outcome.stops),
);

/// [bailout]'s printed minutes: its ascent starts at the worst-case instant,
/// and only the open-circuit stops after it are its deco, not a loop stop
/// held before the loop was lost.
ScheduleMinutes bailoutScheduleMinutes(BailoutOutcome bailout) =>
    scheduleMinutes(
      bailout.worstCaseRows,
      ascentStartSeconds: bailout.worstCase.runtimeSeconds,
      switchOnlyStopEnds: _switchOnlyEnds(bailout.ocStops),
      decoFromAscentStart: true,
    );

/// Where [stops] held only for a gas switch end, which are no deco.
Set<int> _switchOnlyEnds(List<PlanStop> stops) => {
  for (final stop in stops)
    if (stop.isGasSwitchOnly) stop.arrivalRuntimeSeconds + stop.durationSeconds,
};

/// NDL in whole minutes, rounded down: a minute shown is a minute the diver
/// has. -1 (in deco) stays -1.
int ndlMinutes(int ndlSeconds) => ndlSeconds < 0 ? -1 : ndlSeconds ~/ 60;
