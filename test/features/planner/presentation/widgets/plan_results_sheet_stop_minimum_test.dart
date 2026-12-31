import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/deco/deco_model.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_results_sheet.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/planner_results.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

/// A 6 m stop of [stopSeconds] ending at 18:00, after [travelSeconds] of
/// ascent folded into its line.
PlanOutcome _outcomeWithStop({int stopSeconds = 180, int travelSeconds = 0}) {
  return PlanOutcome(
    runtimeSeconds: 1200,
    maxDepth: 21,
    ndlAtBottom: -1,
    ttsAtBottom: 300,
    stops: [
      PlanStop(
        depthMeters: 6,
        durationSeconds: stopSeconds,
        gasFO2: 0.21,
        gasFHe: 0,
        arrivalRuntimeSeconds: 1080 - stopSeconds,
      ),
    ],
    schedule: [
      // The bottom up to the stop, so the stop line's minutes count from
      // where it starts, as in a real table.
      PlanScheduleRow(
        kind: PlanScheduleRowKind.level,
        depthMeters: 21,
        durationSeconds: 1080 - stopSeconds - travelSeconds,
        runtimeSeconds: 1080 - stopSeconds - travelSeconds,
        gasFO2: 0.21,
        gasFHe: 0,
      ),
      PlanScheduleRow(
        kind: PlanScheduleRowKind.stop,
        depthMeters: 6,
        durationSeconds: stopSeconds,
        runtimeSeconds: 1080,
        gasFO2: 0.21,
        gasFHe: 0,
        foldedTravel: [
          if (travelSeconds > 0)
            PlanFoldedTravel(
              fromDepthMeters: 9,
              toDepthMeters: 6,
              seconds: travelSeconds,
              tankId: null,
            ),
        ],
      ),
    ],
    segmentOutcomes: const [],
    tankUsages: const [],
    cnsEnd: 5,
    otuTotal: 5,
    issues: const [],
    endTissue: const BuhlmannState(compartments: [], gfLowCeilingAnchor: 0),
    surfacedTissue: const BuhlmannState(
      compartments: [],
      gfLowCeilingAnchor: 0,
    ),
    tissueTimeline: const [],
    ceilingTrace: const [],
  );
}

Future<DivePlanNotifier> _pumpSheet(
  WidgetTester tester, {
  int stopSeconds = 180,
  int travelSeconds = 0,
}) async {
  final notifier = DivePlanNotifier();
  await tester.pumpWidget(
    testApp(
      locale: const Locale('en'),
      overrides: [
        ...plannerResultsInline(),
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        activePlanOutcomeProvider.overrideWithValue(
          _outcomeWithStop(
            stopSeconds: stopSeconds,
            travelSeconds: travelSeconds,
          ),
        ),
        divePlanNotifierProvider.overrideWith((ref) => notifier),
      ],
      child: PlanResultsSheet(controller: ScrollController()),
    ),
  );
  await tester.pumpAndSettle();
  return notifier;
}

void main() {
  testWidgets(
    'tapping a stop row opens the minimum-duration dialog and applying it '
    'updates the notifier state',
    (tester) async {
      final notifier = await _pumpSheet(tester);

      expect(notifier.state.stopMinimums, isEmpty);

      // Tap anywhere within the stop row (it's wrapped in one InkWell).
      await tester.tap(find.text('6m'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Minimum stop time at 6m'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '5');
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      expect(notifier.state.stopMinimums[6], 5 * 60);
      expect(find.byIcon(Icons.push_pin), findsOneWidget);
    },
  );

  testWidgets('a stop of seconds opens on one minute', (tester) async {
    // A stop held only until the dive clock's next minute can last seconds
    // (#5929). The table prints it as one minute; the dialog must not open
    // on 0, which applied would clear the minimum.
    await _pumpSheet(tester, stopSeconds: 5);
    await tester.tap(find.text('6m'));
    await tester.pumpAndSettle();

    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '1',
    );
  });

  for (final (held, opensOn) in [(180, '3'), (150, '2')]) {
    testWidgets('a stop held $held s opens on its own whole minutes, without '
        'the travel its line folds in', (tester) async {
      // The minimum applies to the hold alone: a seed above it would lengthen
      // the stop when applied unedited.
      final notifier = await _pumpSheet(
        tester,
        stopSeconds: held,
        travelSeconds: 240 - held,
      );
      expect(find.text('4′'), findsWidgets);
      await tester.tap(find.text('6m'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        opensOn,
      );

      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(notifier.state.stopMinimums[6], lessThanOrEqualTo(held));
    });
  }

  testWidgets(
    'applying 0 minutes clears the minimum instead of persisting a no-op 0',
    (tester) async {
      final notifier = await _pumpSheet(tester);
      notifier.setStopMinimum(6, 5 * 60);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.push_pin), findsOneWidget);

      await tester.tap(find.text('6m'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '0');
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      expect(notifier.state.stopMinimums.containsKey(6), isFalse);
      expect(find.byIcon(Icons.push_pin), findsNothing);
    },
  );

  testWidgets(
    'a fractional minimum keeps the dialog open and says why (#1900 review)',
    (tester) async {
      final notifier = await _pumpSheet(tester);
      await tester.tap(find.text('6m'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '5.5');
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Enter a whole number'), findsOneWidget);
      expect(notifier.state.stopMinimums, isEmpty);
    },
  );
}
