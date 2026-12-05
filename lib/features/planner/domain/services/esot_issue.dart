import 'package:submersion/core/deco/entities/esot_run.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/diving_day_run.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/issue_onset.dart';

/// The day an undated plan with no run behind it is counted on: any day
/// serves, since it is day one of a run.
final DateTime _undatedDay = DateTime.utc(2000);

/// The ESOT (DMAC 35) issue for [plan] (#5254), or null. [esot] is the dive's
/// own ESOT, [steps] the same stretch by stretch, and [airOnly] whether it
/// breathes only open-circuit air, which leaves its day a rest day.
///
/// The dose since the last 12 h rest over the cap for the dive's day in its
/// run warns, placed where it is reached. Otherwise a run over the days its
/// highest daily dose allows warns, and a run past the 7 days Table 2 covers
/// gives an info note. An air-only dive is checked for its dose alone.
PlanIssue? esotIssue(
  domain.DivePlan plan,
  List<RuntimeIncrement> steps, {
  required double esot,
  required bool airOnly,
  int runtimeSeconds = 0,
}) {
  final start = plan.startEsot.dose;
  final dose = start + esot;
  final run = esotRunWithDive(
    before: plan.startEsotRun,
    start: plan.startDateTime,
    airOnly: airOnly,
    endDose: dose,
    rebreather: plan.mode != domain.PlanMode.oc,
    runtimeSeconds: runtimeSeconds,
  );

  final cap = run.dayCap;
  if (dose > cap) {
    return PlanIssue(
      type: PlanIssueType.esotHigh,
      severity: PlanIssueSeverity.warning,
      message:
          'ESOT ${dose.toStringAsFixed(0)} exceeds the limit of '
          '${cap.toStringAsFixed(0)} for this diving day',
      atRuntime: runtimeReaching(steps, threshold: cap, start: start),
      value: dose,
      threshold: cap,
    );
  }
  // An air dive leaves its day a rest day: it adds no day to the run.
  if (airOnly) return null;
  final limitedByDose = run.allowedDays < EsotRun.tableDays && run.overAllowed;
  if (limitedByDose) {
    return PlanIssue(
      type: PlanIssueType.esotRun,
      severity: PlanIssueSeverity.warning,
      message:
          'ESOT ${run.highestDose.toStringAsFixed(0)} limits this run to '
          '${run.allowedDays} diving days',
      value: run.days.toDouble(),
      threshold: run.allowedDays.toDouble(),
    );
  }
  if (run.beyondTable) {
    return PlanIssue(
      type: PlanIssueType.esotRun,
      severity: PlanIssueSeverity.info,
      message: '7+ diving days: see a diving medical advisor',
      value: run.days.toDouble(),
      threshold: EsotRun.tableDays.toDouble(),
    );
  }
  return null;
}

/// Whether a plan in [mode] carrying [tanks] breathes only open-circuit air,
/// which leaves its day a rest day in a DMAC 35 run.
bool esotAirOnly(domain.PlanMode mode, Iterable<DiveTank> tanks) =>
    mode == domain.PlanMode.oc && tanks.every((tank) => tank.gasMix.o2 <= 21);

/// The run of diving days [before] (null for none) once a dive starting at
/// [start] and lasting [runtimeSeconds] that surfaces with [endDose] is in
/// it. A dive across midnight marks every day it spans, as a logged one does.
/// A dive with no start is read on the run's own day, or as day one of a new
/// run.
EsotRun esotRunWithDive({
  required EsotRun? before,
  required DateTime? start,
  required bool airOnly,
  required double endDose,
  bool rebreather = false,
  int runtimeSeconds = 0,
}) {
  final run = before ?? EsotRun.empty;
  EsotRun onDay(EsotRun run, DateTime day) => run.withDive(
    day: day,
    counted: !airOnly,
    endDose: endDose,
    rebreather: rebreather,
  );
  if (start == null) {
    final day = run.asOfDay;
    return day == null ? onDay(EsotRun.empty, _undatedDay) : onDay(run, day);
  }
  final lastDay = lastDayOfDive(
    start,
    start.add(Duration(seconds: runtimeSeconds)),
  );
  var marked = run;
  for (
    var day = DateTime.utc(start.year, start.month, start.day);
    !day.isAfter(lastDay);
    day = DateTime.utc(day.year, day.month, day.day + 1)
  ) {
    marked = onDay(marked, day);
  }
  return marked;
}
