import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_issue_text.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/icd_plan_advisories.dart';
import 'package:submersion/features/gas_calculators/domain/icd_calculator.dart';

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
        contains('20/55 → 50/0'),
      );
      expect(issue.message, contains('at 21.0 m (runtime 60s)'));
    }
    final nitrogen = issues.singleWhere(
      (issue) => issue.type == PlanIssueType.icdNitrogenRise,
    );
    expect(nitrogen.value, closeTo(.775, 1e-12));
    expect(nitrogen.threshold, icdNitrogenRiseLimitBar);
  });

  test('CCR switches preserve the helium share of the diluent inert gas', () {
    final rows = [
      _row(runtime: 60, depth: 21, o2: .18, he: .45, ppO2: 1.2),
      _row(runtime: 120, depth: 21, o2: .21, he: 0, ppO2: 1.2),
    ];
    final issues = icdPlanAdvisories(
      rows,
      loopRows: rows,
      environment: DiveEnvironment.standard,
    );
    // At the same setpoint, all 1.9 bar of inert gas becomes nitrogen.
    // Before the change, 45 of the 82 inert parts were helium.
    final rise = issues.singleWhere(
      (i) => i.type == PlanIssueType.icdNitrogenRise,
    );
    expect(rise.value, closeTo(1.9 * 45 / 82, 1e-12));
  });

  test('checks gas switches folded into ascent rows at their switch depth', () {
    final issues = icdPlanAdvisories(const [
      PlanScheduleRow(
        kind: PlanScheduleRowKind.level,
        depthMeters: 30,
        durationSeconds: 60,
        runtimeSeconds: 60,
        gasFO2: .18,
        gasFHe: .45,
        tankId: 'bottom',
      ),
      PlanScheduleRow(
        kind: PlanScheduleRowKind.stop,
        depthMeters: 6,
        durationSeconds: 60,
        runtimeSeconds: 180,
        gasFO2: .50,
        gasFHe: 0,
        tankId: 'deco',
        foldedTravel: [
          PlanFoldedTravel(
            fromDepthMeters: 30,
            toDepthMeters: 21,
            seconds: 60,
            tankId: 'bottom',
          ),
          PlanFoldedTravel(
            fromDepthMeters: 21,
            toDepthMeters: 6,
            seconds: 60,
            tankId: 'deco',
          ),
        ],
      ),
    ], environment: DiveEnvironment.standard);

    final switchIssue = issues.singleWhere(
      (issue) => issue.type == PlanIssueType.icdRuleOfFifths,
    );
    expect(switchIssue.atDepth, 21);
    expect(switchIssue.atRuntime, 120);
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
}
