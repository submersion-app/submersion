import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/deco/deco_model.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/presentation/plan_issue_haptics.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';

import '../../support/haptics_recorder.dart';

PlanOutcome _outcome(List<PlanIssue> issues) => PlanOutcome(
  runtimeSeconds: 1620,
  maxDepth: 36,
  ndlAtBottom: 600,
  ttsAtBottom: 120,
  stops: const [],
  segmentOutcomes: const [],
  tankUsages: const [],
  cnsEnd: 5,
  otuTotal: 10,
  issues: issues,
  endTissue: const BuhlmannState(compartments: []),
  surfacedTissue: const BuhlmannState(compartments: []),
  tissueTimeline: const [],
  ceilingTrace: const [],
);

PlanIssue _issue(
  PlanIssueType type,
  PlanIssueSeverity severity, {
  double? atDepth,
}) => PlanIssue(
  type: type,
  severity: severity,
  message: type.name,
  atDepth: atDepth,
);

void main() {
  Future<List<String>> hapticsFor(
    WidgetTester tester,
    PlanOutcome previous,
    PlanOutcome next,
  ) async {
    final recorded = recordHaptics();
    await tester.pumpWidget(
      withHaptics(
        Builder(
          builder: (context) {
            planIssueHaptics(AppHaptics.of(context), previous, next);
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.pump();
    return recorded;
  }

  final ppO2High = _issue(PlanIssueType.ppO2High, PlanIssueSeverity.warning);
  final cnsCritical = _issue(
    PlanIssueType.cnsCritical,
    PlanIssueSeverity.critical,
  );

  testWidgets('an edit that crosses a limit warns', (tester) async {
    expect(await hapticsFor(tester, _outcome([]), _outcome([ppO2High])), [
      Haptic.heavy,
    ]);
  });

  testWidgets('a further limit on top of one warns again', (tester) async {
    expect(
      await hapticsFor(
        tester,
        _outcome([ppO2High]),
        _outcome([ppO2High, cnsCritical]),
      ),
      [Haptic.heavy],
    );
  });

  testWidgets('keeping a limit already crossed stays silent', (tester) async {
    expect(
      await hapticsFor(
        tester,
        _outcome([ppO2High]),
        _outcome([
          _issue(
            PlanIssueType.ppO2High,
            PlanIssueSeverity.warning,
            atDepth: 40,
          ),
        ]),
      ),
      isEmpty,
    );
  });

  testWidgets('easing back under a limit stays silent', (tester) async {
    expect(
      await hapticsFor(tester, _outcome([ppO2High]), _outcome([])),
      isEmpty,
    );
  });

  testWidgets('a new info note stays silent', (tester) async {
    expect(
      await hapticsFor(
        tester,
        _outcome([]),
        _outcome([_issue(PlanIssueType.esotRun, PlanIssueSeverity.info)]),
      ),
      isEmpty,
    );
  });
}
