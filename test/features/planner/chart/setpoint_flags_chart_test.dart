import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    show PlanMode;
import 'package:submersion/features/planner/presentation/chart/plan_chart_series_painter.dart';
import 'package:submersion/features/planner/presentation/chart/plan_profile_chart.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/planner_results.dart';
import '../../../helpers/test_app.dart';

void main() {
  Future<ProviderContainer> mount(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...plannerResultsInline(),
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        ],
        child: const SizedBox(
          width: 760,
          height: 400,
          child: PlanProfileChart(),
        ),
      ),
    );
    return ProviderScope.containerOf(
      tester.element(find.byType(PlanProfileChart)),
    );
  }

  PlanChartSeriesPainter painter(WidgetTester tester) =>
      tester
              .widget<CustomPaint>(find.byKey(const Key('planChartSeries')))
              .painter
          as PlanChartSeriesPainter;

  testWidgets('a CCR plan flags the setpoint switch down and up', (
    tester,
  ) async {
    final container = await mount(tester);
    container.read(divePlanNotifierProvider.notifier)
      ..addSimplePlan(maxDepth: 40, bottomTimeMinutes: 25)
      ..updateMode(PlanMode.ccr)
      ..updateSetpoints(low: 0.7, high: 1.3, switchDepth: 10);
    await tester.pumpAndSettle();

    final flags = painter(tester).flaggedSetpointChanges;
    expect(flags.map((f) => (f.depth, f.setpointBar)), [
      (10.0, 1.3),
      (10.0, 0.7),
    ]);
  });

  testWidgets('with the switch off there is no setpoint flag', (tester) async {
    final container = await mount(tester);
    container.read(divePlanNotifierProvider.notifier)
      ..addSimplePlan(maxDepth: 40, bottomTimeMinutes: 25)
      ..updateMode(PlanMode.ccr)
      ..updateSetpoints(switchOff: true);
    await tester.pumpAndSettle();

    expect(painter(tester).flaggedSetpointChanges, isEmpty);
  });

  testWidgets('open circuit has no setpoint flag', (tester) async {
    final container = await mount(tester);
    container
        .read(divePlanNotifierProvider.notifier)
        .addSimplePlan(maxDepth: 40, bottomTimeMinutes: 25);
    await tester.pumpAndSettle();

    expect(painter(tester).flaggedSetpointChanges, isEmpty);
  });
}
