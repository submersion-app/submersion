import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';

/// What identifies one warning row: the type and severity it groups by.
typedef PlanIssueKey = (PlanIssueType, PlanIssueSeverity);

/// The identity used when a warning is selected from the chart or list.
/// Ordinary warnings retain [PlanIssueKey] compatibility; cylinder-specific
/// bailout warnings use their cylinder-aware string identity.
typedef PlanIssueSelectionKey = Object;

/// One warning row standing in for every [PlanIssue] of the same type and
/// severity. [issue] is the representative the row is rendered from and
/// [count] how many raw issues it covers.
class GroupedPlanIssue {
  const GroupedPlanIssue({required this.issue, required this.count});

  final PlanIssue issue;
  final int count;

  PlanIssueKey get key => (issue.type, issue.severity);

  PlanIssueSelectionKey get selectionKey =>
      _isCylinderSpecific(issue) ? identity : key;

  /// Bailout warnings are cylinder-specific even when their type and
  /// severity match. Other engine warnings retain the historical grouping.
  String get identity =>
      '${issue.type.name}:${issue.severity.name}:${_isCylinderSpecific(issue) ? issue.tankId : ''}';
}

/// Collapses issues the engine raised once per segment (gas density, END,
/// ppO2 and so on) into one row per type and severity, keeping the
/// first-seen order and the worst value: the deepest END, the highest
/// density, the lowest hypoxic ppO2 or pressure left. A diver reads "gas density 7.3 g/L over
/// the hard limit, 4 legs" once instead of scrolling past the same line four
/// times.
List<GroupedPlanIssue> groupPlanIssues(List<PlanIssue> issues) {
  final order = <String>[];
  final groups = <String, GroupedPlanIssue>{};

  for (final issue in issues) {
    final key =
        '${issue.type.name}:${issue.severity.name}:${_isCylinderSpecific(issue) ? issue.tankId : ''}';
    final existing = groups[key];
    if (existing == null) {
      order.add(key);
      groups[key] = GroupedPlanIssue(issue: issue, count: 1);
      continue;
    }
    final worse = _isWorse(issue, existing.issue) ? issue : existing.issue;
    groups[key] = GroupedPlanIssue(issue: worse, count: existing.count + 1);
  }

  return [for (final key in order) groups[key]!];
}

bool _isCylinderSpecific(PlanIssue issue) =>
    issue.type == PlanIssueType.bailoutReserveViolation ||
    issue.type == PlanIssueType.bailoutGasOut;

bool _isWorse(PlanIssue candidate, PlanIssue current) {
  if (candidate.type.ranksByThreshold) {
    return (candidate.threshold ?? 0) > (current.threshold ?? 0);
  }
  final a = candidate.value;
  final b = current.value;
  if (a == null) return false;
  if (b == null) return true;
  return candidate.type.lowerValueIsWorse ? a < b : a > b;
}
