import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';

/// Warns when an edit makes the plan cross a limit it did not cross before
/// (issue #5715): a type of issue at warning severity or worse that
/// [previous] did not have. Recomputing the same plan, easing a limit or
/// only moving where an issue falls gives nothing, so the warning marks the
/// moment the plan turns, not every keystroke after it.
///
/// The caller passes only consecutive outcomes of one plan: opening or
/// switching plans is not an edit.
void planIssueHaptics(
  AppHaptics haptics,
  PlanOutcome previous,
  PlanOutcome next,
) {
  final before = _limitTypes(previous);
  if (_limitTypes(next).any((type) => !before.contains(type))) {
    haptics.warning();
  }
}

Set<PlanIssueType> _limitTypes(PlanOutcome outcome) => {
  for (final issue in outcome.issues)
    if (issue.severity.index >= PlanIssueSeverity.warning.index) issue.type,
};
