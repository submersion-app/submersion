import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/bailout_icd_advisories.dart';

PlanScheduleRow _row({
  required int runtime,
  required double depth,
  required double o2,
  required double he,
  PlanScheduleRowKind kind = PlanScheduleRowKind.level,
  double ppO2 = 0,
}) => PlanScheduleRow(
  kind: kind,
  depthMeters: depth,
  durationSeconds: 60,
  runtimeSeconds: runtime,
  gasFO2: o2,
  gasFHe: he,
  ppO2: ppO2,
);

void main() {
  test('a loop row without ppO2 uses the recorded gas for the switch', () {
    final issue = bailoutIcdRuleOfFifthsAdvisories(
      loopRows: [_row(runtime: 60, depth: 12, o2: .20, he: .50)],
      bailoutRows: [_row(runtime: 120, depth: 12, o2: .60, he: 0)],
      environment: DiveEnvironment.standard,
    ).single;
    expect(issue.fromGasMix?.he, 50);
    expect(issue.value, 10);
    expect(issue.threshold, 10);
  });

  test('a pure oxygen loop has no inert gas to redistribute at bailout', () {
    expect(
      bailoutIcdRuleOfFifthsAdvisories(
        // At 3 m, the modeled inspired pressure leaves no inert gas in this
        // Tx10/80 loop even though its diluent contains helium.
        loopRows: [_row(runtime: 60, depth: 3, o2: .10, he: .80, ppO2: 1.3)],
        bailoutRows: [_row(runtime: 120, depth: 3, o2: .21, he: 0)],
        environment: DiveEnvironment.standard,
      ),
      isEmpty,
    );
  });

  test('an oxygen-only diluent falls back without a spurious advisory', () {
    expect(
      bailoutIcdRuleOfFifthsAdvisories(
        loopRows: [_row(runtime: 60, depth: 21, o2: 1.0, he: 0, ppO2: 1.3)],
        bailoutRows: [_row(runtime: 120, depth: 21, o2: .50, he: 0)],
        environment: DiveEnvironment.standard,
      ),
      isEmpty,
    );
  });

  test('compares the first bailout gas with the inspired loop mix', () {
    final loop = _row(runtime: 60, depth: 21, o2: .10, he: .80, ppO2: 1.2);
    final bailout = _row(
      runtime: 120,
      depth: 6,
      o2: .50,
      he: 0,
      kind: PlanScheduleRowKind.ascent,
    );

    final issues = bailoutIcdRuleOfFifthsAdvisories(
      loopRows: [loop],
      bailoutRows: [bailout],
      environment: DiveEnvironment.standard,
    );

    expect(issues, hasLength(1));
    expect(issues.single.type, PlanIssueType.icdRuleOfFifths);
    expect(issues.single.message, contains('40/54 → 50/0 at 21.0 m'));
    expect(issues.single.message, contains('runtime 60s'));
    expect(issues.single.atDepth, 21);
    expect(issues.single.isBailout, isTrue);
  });

  test('keeps a final authored OC row as the source gas', () {
    final loop = _row(runtime: 60, depth: 21, o2: .10, he: .80, ppO2: .31);
    final bailout = _row(runtime: 120, depth: 21, o2: .50, he: 0);

    final issues = bailoutIcdRuleOfFifthsAdvisories(
      loopRows: [loop],
      bailoutRows: [bailout],
      environment: DiveEnvironment.standard,
    );

    expect(issues.single.fromGasMix?.o2, closeTo(10, 1e-9));
    expect(issues.single.fromGasMix?.he, closeTo(80, 1e-9));
  });

  test('checks later bailout gas switches as open-circuit transitions', () {
    final loop = _row(runtime: 60, depth: 21, o2: .10, he: .80, ppO2: 1.2);
    final first = _row(runtime: 120, depth: 21, o2: .30, he: .65);
    final second = _row(runtime: 180, depth: 6, o2: .50, he: 0);

    final issues = bailoutIcdRuleOfFifthsAdvisories(
      loopRows: [loop],
      bailoutRows: [first, second],
      environment: DiveEnvironment.standard,
    );

    expect(issues, hasLength(1));
    expect(issues.single.atRuntime, 120);
    expect(issues.single.message, contains('30/65 → 50/0'));
  });

  test('does not add a finding when the bailout gas is unchanged', () {
    final loop = _row(runtime: 60, depth: 21, o2: .10, he: .80, ppO2: 1.2);
    final bailout = _row(runtime: 120, depth: 21, o2: .10, he: .80);

    expect(
      bailoutIcdRuleOfFifthsAdvisories(
        loopRows: [loop],
        bailoutRows: [bailout],
        environment: DiveEnvironment.standard,
      ),
      isEmpty,
    );
  });
}
