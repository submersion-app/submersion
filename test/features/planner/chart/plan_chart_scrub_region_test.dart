import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/presentation/chart/plan_profile_chart.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/planner_results.dart';
import '../../../helpers/test_app.dart';

/// Mounts the chart with the mouse resting on it, so a cursor is showing.
Future<ProviderContainer> _hover(
  WidgetTester tester,
  ValueNotifier<bool> shown,
) async {
  const host = Key('host');
  await tester.pumpWidget(
    testApp(
      overrides: [
        ...plannerResultsInline(),
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
      ],
      child: SizedBox(
        key: host,
        width: 500,
        height: 400,
        child: ValueListenableBuilder(
          valueListenable: shown,
          builder: (_, on, _) =>
              on ? const PlanProfileChart() : const SizedBox.expand(),
        ),
      ),
    ),
  );
  final container = ProviderScope.containerOf(tester.element(find.byKey(host)));
  loadPlan(container, ordinaryOcPlan());
  await tester.pumpAndSettle();
  final rect = tester.getRect(find.byKey(const Key('planChartOverlay')));
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: Offset.zero);
  addTearDown(mouse.removePointer);
  await mouse.moveTo(rect.topLeft + Offset(rect.width * .5, rect.height * .2));
  await tester.pumpAndSettle();
  expect(container.read(scrubTimeProvider), isNotNull);
  return container;
}

void main() {
  testWidgets('a chart removed under the mouse takes its cursor along', (
    tester,
  ) async {
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    final container = await _hover(tester, shown);

    shown.value = false;
    await tester.pumpAndSettle();
    expect(container.read(scrubTimeProvider), isNull);
  });

  testWidgets('so does a plan emptied under the mouse', (tester) async {
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    final container = await _hover(tester, shown);

    container.read(divePlanNotifierProvider.notifier).newPlan();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('planChartOverlay')), findsNothing);
    expect(container.read(scrubTimeProvider), isNull);
  });
}
