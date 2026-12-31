import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/services/bailout_rmv_phases.dart';
import 'package:submersion/features/planner/domain/services/schedule_minutes.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_palette.dart';
import 'package:submersion/features/planner/presentation/chart/plan_scrub_readout.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_rmv_bands.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/planner_results.dart';
import '../../../helpers/test_app.dart';

const _air = GasMix(o2: 21);

final _plan = domain.DivePlan(
  id: 'scrub',
  name: 'scrub',
  mode: domain.PlanMode.oc,
  gfLow: 50,
  gfHigh: 85,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
  tanks: const [
    DiveTank(
      id: 'back',
      volume: 11.1,
      startPressure: 200,
      gasMix: _air,
      role: TankRole.backGas,
    ),
  ],
  segments: [
    PlanSegment.travel(
      id: 'down',
      fromDepth: 0,
      targetDepth: 20,
      ratePerMinute: 18,
      tankId: 'back',
      gasMix: _air,
      order: 0,
    ),
    PlanSegment.hold(
      id: 'bottom',
      depth: 20,
      durationMinutes: 28,
      tankId: 'back',
      gasMix: _air,
      order: 1,
    ),
  ],
);

void main() {
  testWidgets("the scrub TTS is the table's runtime less the scrub minute", (
    tester,
  ) async {
    late ProviderContainer container;
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...plannerResultsInline(),
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            container = ProviderScope.containerOf(context);
            return PlanScrubReadout(
              runtimeSeconds: 1800,
              depthMeters: 40,
              units: const UnitFormatter(AppSettings()),
              palette: PlanChartPalette.of(Theme.of(context)),
            );
          },
        ),
      ),
    );
    loadPlan(container, _plan);
    await tester.pumpAndSettle();

    final outcome = container.read(planOutcomeProvider);
    // Surfacing a few seconds past a minute, where rounding up reads a
    // minute more than the table. A no-stop plan: planned stops end on whole
    // minutes of the dive (#5185), so a deco plan surfaces on the minute.
    expect(outcome.runtimeSeconds % 60, inExclusiveRange(0, 30));
    final table = planScheduleMinutes(outcome).runtime;

    expect(find.textContaining('TTS ${table - 30}′'), findsOneWidget);
  });

  testWidgets('on the bailout chart it names the RMV phase and its rate '
      '(#5646)', (tester) async {
    late ProviderContainer container;
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...plannerResultsInline(),
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            container = ProviderScope.containerOf(context);
            return PlanScrubReadout(
              runtimeSeconds: 1800,
              depthMeters: 40,
              units: const UnitFormatter(AppSettings()),
              palette: PlanChartPalette.of(Theme.of(context)),
              rmvBand: const CanvasRmvBand(
                startSeconds: 1700,
                endSeconds: 1900,
                kind: BailoutRmvPhaseKind.stressed,
                amv: 30,
              ),
            );
          },
        ),
      ),
    );
    loadPlan(container, _plan);
    await tester.pumpAndSettle();

    expect(find.textContaining('Stressed 30'), findsOneWidget);
  });
}
