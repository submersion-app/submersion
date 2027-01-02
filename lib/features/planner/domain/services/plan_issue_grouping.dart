import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';

/// What identifies one warning row: type and severity for ordinary warnings.
/// ICD rule-of-fifths transitions additionally use a third runtime field so
/// each switch stays visible. The two record shapes are intentional: existing
/// ordinary warning identity remains stable while distinct ICD transitions do
/// not collapse into one row.
typedef PlanIssueKey = Object;

/// Common accessors for the first two fields of either key record shape.
/// Ordinary warning keys remain two-field records for identity compatibility;
/// ICD keys add their transition runtime as a third field.
extension PlanIssueKeyFields on PlanIssueKey {
  PlanIssueType get $1 => (this as dynamic).$1 as PlanIssueType;
  PlanIssueSeverity get $2 => (this as dynamic).$2 as PlanIssueSeverity;
}

/// One warning row standing in for every [PlanIssue] of the same type and
/// severity. [issue] is the representative the row is rendered from and
/// [count] how many raw issues it covers.
class GroupedPlanIssue {
  const GroupedPlanIssue({required this.issue, required this.count});

  final PlanIssue issue;
  final int count;

  PlanIssueKey get key => planIssueKey(issue);
}

PlanIssueKey planIssueKey(PlanIssue issue) =>
    issue.type == PlanIssueType.icdRuleOfFifths
    ? (issue.type, issue.severity, issue.atRuntime)
    : (issue.type, issue.severity);

/// Collapses issues the engine raised once per segment (gas density, END,
/// ppO2 and so on) into one row per type and severity, keeping the
/// first-seen order and the worst value: the deepest END, the highest
/// density, the lowest hypoxic ppO2 or pressure left. A diver reads "gas density 7.3 g/L over
/// the hard limit, 4 legs" once instead of scrolling past the same line four
/// times.
List<GroupedPlanIssue> groupPlanIssues(List<PlanIssue> issues) {
  final order = <PlanIssueKey>[];
  final groups = <PlanIssueKey, GroupedPlanIssue>{};

  for (final issue in issues) {
    final key = planIssueKey(issue);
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
