import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_issue_text.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/icd_plan_advisories.dart';

PlanScheduleRow _row({
  required int runtime,
  required double depth,
  required double o2,
  required double he,
  double ppO2 = 0,
}) => PlanScheduleRow(
  kind: PlanScheduleRowKind.level,
  depthMeters: depth,
  durationSeconds: 60,
  runtimeSeconds: runtime,
  gasFO2: o2,
  gasFHe: he,
  ppO2: ppO2,
);

void main() {
  test('raises the depth-aware advisory from actual absolute pressure', () {
    final issues = icdPlanAdvisories([
      _row(runtime: 60, depth: 21, o2: .20, he: .55),
      _row(runtime: 120, depth: 21, o2: .50, he: 0),
    ], environment: DiveEnvironment.standard);

    final labels = lookupAppLocalizations(const Locale('en'));
    expect(
      issues.map((i) => i.type),
      containsAll([
        PlanIssueType.icdRuleOfFifths,
        PlanIssueType.icdNitrogenRise,
      ]),
    );
    for (final issue in issues) {
      expect(
        planIssueText(labels, issue, const UnitFormatter(AppSettings())),
        issue.message,
      );
      expect(issue.message, contains('at 21.0 m (runtime 60s)'));
    }
    final nitrogen = issues.singleWhere(
      (issue) => issue.type == PlanIssueType.icdNitrogenRise,
    );
    expect(nitrogen.value, closeTo(.775, 1e-12));
    expect(nitrogen.threshold, icdNitrogenRiseLimitBar);
  });

  test('does not warn below the configured threshold', () {
    final issues = icdPlanAdvisories([
      _row(runtime: 60, depth: 8, o2: .20, he: .55),
      _row(runtime: 120, depth: 8, o2: .50, he: 0),
    ], environment: DiveEnvironment.standard);

    expect(
      issues.where((issue) => issue.type == PlanIssueType.icdNitrogenRise),
      isEmpty,
    );
  });

  test('does not warn at the exact configured threshold', () {
    final issues = icdPlanAdvisories(
      [
        _row(runtime: 60, depth: 21, o2: .20, he: .55),
        _row(runtime: 120, depth: 21, o2: .50, he: 0),
      ],
      environment: DiveEnvironment.standard,
      nitrogenRiseLimitBar: .775,
    );

    expect(
      issues.where((issue) => issue.type == PlanIssueType.icdNitrogenRise),
      isEmpty,
    );
  });

  test(
    'respects disabled warnings, same mixes and non-increasing nitrogen',
    () {
      final same = [
        _row(runtime: 60, depth: 21, o2: .20, he: .55),
        _row(runtime: 120, depth: 21, o2: .20, he: .55),
      ];
      expect(
        icdPlanAdvisories(
          same,
          environment: DiveEnvironment.standard,
          warningsEnabled: false,
        ),
        isEmpty,
      );
      expect(
        icdPlanAdvisories([
          _row(runtime: 60, depth: 21, o2: .20, he: .55),
          _row(runtime: 120, depth: 21, o2: .80, he: 0),
        ], environment: DiveEnvironment.standard),
        isEmpty,
      );
    },
  );

  test('handles a helium-only transition and an inert-free loop', () {
    final heliumOnlyChange = icdPlanAdvisories([
      _row(runtime: 60, depth: 21, o2: .20, he: .55),
      _row(runtime: 120, depth: 21, o2: .20, he: .30),
    ], environment: DiveEnvironment.standard);
    expect(heliumOnlyChange, isNotEmpty);

    final loop = _row(runtime: 60, depth: 21, o2: 1, he: 0, ppO2: 1.2);
    expect(
      icdPlanAdvisories(
        [loop, _row(runtime: 120, depth: 21, o2: .50, he: 0)],
        loopRows: [loop],
        environment: DiveEnvironment.standard,
      ),
      isNotEmpty,
    );
  });

  test('uses the modeled loop mix at a CCR to OC bailout', () {
    final loop = _row(runtime: 60, depth: 21, o2: .10, he: .80, ppO2: 1.2);
    final bailout = _row(runtime: 120, depth: 21, o2: .50, he: 0);
    final issues = icdPlanAdvisories(
      [loop, bailout],
      loopRows: [loop],
      environment: DiveEnvironment.standard,
    );

    expect(
      issues.where((issue) => issue.type == PlanIssueType.icdNitrogenRise),
      isNotEmpty,
    );
    // The raw diluent would make the transition look much larger; the
    // modeled loop has ppO2 1.2 at 3.1 bar before the bailout.
    final nitrogen = issues.singleWhere(
      (issue) => issue.type == PlanIssueType.icdNitrogenRise,
    );
    expect(nitrogen.value, isNot(closeTo(.775, 1e-12)));
  });
}
