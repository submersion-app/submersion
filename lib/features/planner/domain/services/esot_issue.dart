import 'package:submersion/core/deco/entities/esot_run.dart';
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
}) {
  final start = plan.startEsot.dose;
  final dose = start + esot;
  final before = plan.startEsotRun ?? EsotRun.empty;
  final startDateTime = plan.startDateTime;
  final day =
      (startDateTime == null
          ? null
          : DateTime.utc(
              startDateTime.year,
              startDateTime.month,
              startDateTime.day,
            )) ??
      before.asOfDay;
  final run = day == null
      ? EsotRun.empty.withDive(
          day: _undatedDay,
          counted: !airOnly,
          endDose: dose,
        )
      : before.withDive(day: day, counted: !airOnly, endDose: dose);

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
