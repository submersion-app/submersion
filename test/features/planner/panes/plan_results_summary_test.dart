import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/deco/deco_model.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/presentation/providers/plan_issue_marker_providers.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_results_summary.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_warnings_section.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';

import '../../../helpers/info_sheets.dart';
import '../../../helpers/test_app.dart';

PlanOutcome _outcome({bool deco = true, bool warnings = true}) => PlanOutcome(
  runtimeSeconds: 3060,
  maxDepth: 40,
  ndlAtBottom: 600,
  ttsAtBottom: 1500,
  stops: deco
      ? const [
          PlanStop(
            depthMeters: 5,
            durationSeconds: 660,
            gasFO2: 0.5,
            gasFHe: 0,
            arrivalRuntimeSeconds: 2100,
          ),
        ]
      : const [],
  segmentOutcomes: const [],
  tankUsages: const [],
  cnsEnd: 15,
  otuTotal: 10,
  // Repeated occurrences of one issue must still count as one warning.
  issues: warnings
      ? const [
          PlanIssue(
            type: PlanIssueType.cnsWarning,
            severity: PlanIssueSeverity.warning,
            message: 'CNS limit',
            value: 85,
            threshold: 80,
          ),
          PlanIssue(
            type: PlanIssueType.cnsWarning,
            severity: PlanIssueSeverity.warning,
            message: 'CNS limit',
            value: 90,
            threshold: 80,
          ),
        ]
      : const [],
  endTissue: const BuhlmannState(compartments: []),
  surfacedTissue: const BuhlmannState(compartments: []),
  tissueTimeline: const [],
  ceilingTrace: const [],
);

Future<void> _pump(
  WidgetTester tester, {
  double width = 390,
  double textScale = 1,
  Locale locale = const Locale('en'),
  bool deco = true,
  bool warnings = true,
}) async {
  await tester.pumpWidget(
    testApp(
      locale: locale,
      overrides: [
        highlightedPlanIssuesProvider.overrideWith((ref) => const {}),
        unitFormatterProvider.overrideWithValue(
          UnitFormatter(const AppSettings()),
        ),
      ],
      child: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: PlanResultsSummary(
              outcome: _outcome(deco: deco, warnings: warnings),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  for (final width in [296.0, 366.0, 776.0]) {
    testWidgets('four metrics stay in one compact row at width $width', (
      tester,
    ) async {
      await _pump(tester, width: width);

      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(PlanResultsSummary)).height,
        lessThanOrEqualTo(80),
      );
      final values = ["51'", "25'", '15%', '1'];
      final baseline = tester.getBottomLeft(find.text(values.first)).dy;
      for (final value in values) {
        expect(find.text(value), findsOneWidget);
        expect(tester.getBottomLeft(find.text(value)).dy, baseline);
      }
    });
  }

  for (final locale in [
    const Locale('en'),
    const Locale('pt'),
    const Locale('de'),
  ]) {
    testWidgets('larger text and $locale labels fit without clipping', (
      tester,
    ) async {
      await _pump(tester, width: 296, textScale: 2, locale: locale);

      expect(tester.takeException(), isNull);
      expect(find.text("51'"), findsOneWidget);
      expect(find.text('15%'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('15%')).dy,
        greaterThan(tester.getBottomLeft(find.text("51'")).dy),
      );
    });
  }

  testWidgets('no-deco plans show NDL and an unaccented zero warning count', (
    tester,
  ) async {
    await _pump(tester, deco: false, warnings: false);

    expect(find.text('NDL'), findsOneWidget);
    expect(find.text("10'"), findsOneWidget);
    expect(find.text('TTS'), findsNothing);
    expect(find.text('0'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
  });

  testWidgets('warning count opens the grouped warning details', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(find.text('1'));
    await tester.pumpAndSettle();

    expect(find.byType(PlanWarningsSection), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('summary help keeps a 48 px target and opens the results info', (
    tester,
  ) async {
    await _pump(tester);
    expect(tester.getSize(find.byType(InfoButton)), const Size(48, 48));
    expect(await openEveryInfoSheet(tester), 1);
  });
}
