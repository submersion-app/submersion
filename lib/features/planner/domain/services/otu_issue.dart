import 'package:submersion/core/deco/entities/otu_run.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/issue_onset.dart';

/// The OTU warning for [plan], from whichever REPEX limit the dive reaches
/// first: its calendar day's [dayLimit], or the total for the run of days it
/// joins (#5215). [otu] is the dive's total with the carried OTU, [otuStart]
/// that carry, and [steps] the dive's own OTU, stretch by stretch.
PlanIssue? otuIssue(
  domain.DivePlan plan,
  List<RuntimeIncrement> steps, {
  required double otu,
  required double otuStart,
  required double dayLimit,
}) {
  final days = plan.startOtuRunDays.clamp(1, OtuRun.maxDays);
  final prior = plan.startOtuRunPrior;
  final run = prior + otu;
  final runLimit = OtuRun.limitForDays(days);
  final earlierDays = plan.startOtuEarlierDays;
  final day = otu - earlierDays;
  final dayOver = day > dayLimit;
  final runOver = days > 1 && run > runLimit;
  if (!dayOver && !runOver) return null;
  final dayOnset = dayOver
      ? runtimeReaching(
          steps,
          threshold: dayLimit,
          start: otuStart - earlierDays,
        )
      : null;
  final runOnset = runOver
      ? runtimeReaching(steps, threshold: runLimit, start: prior + otuStart)
      : null;
  final dayFirst = dayOver && (!runOver || (dayOnset ?? 0) <= (runOnset ?? 0));
  return dayFirst
      ? PlanIssue(
          type: PlanIssueType.otuHigh,
          severity: PlanIssueSeverity.warning,
          message: 'OTU ${day.toStringAsFixed(0)} exceeds the single-day limit',
          atRuntime: dayOnset,
          value: day,
          threshold: dayLimit,
        )
      : PlanIssue(
          type: PlanIssueType.otuHigh,
          severity: PlanIssueSeverity.warning,
          message:
              'OTU ${run.toStringAsFixed(0)} exceeds the REPEX limit for '
              '$days days',
          atRuntime: runOnset,
          value: run,
          threshold: runLimit,
        );
}
