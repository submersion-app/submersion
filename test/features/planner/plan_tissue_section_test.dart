import 'dart:ui' show SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tissue_pressure_bar_chart.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/plan_tissue_profile.dart';
import 'package:submersion/features/planner/presentation/providers/plan_background_results.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_results_providers.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_results_sheet.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_tissue_readout.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../helpers/mock_providers.dart';
import '../../helpers/planner_results.dart';
import '../../helpers/test_app.dart';

Future<ProviderContainer> _mount(
  WidgetTester tester,
  domain.DivePlan plan, {
  PlanResultRunner runner = const InlinePlanResultRunner(),
}) async {
  tester.view.physicalSize = const Size(1200, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    testApp(
      locale: const Locale('en'),
      overrides: [
        planResultsSettleDelayProvider.overrideWithValue(Duration.zero),
        planResultRunnerProvider.overrideWithValue(runner),
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
      ],
      child: PlanResultsSheet(controller: ScrollController()),
    ),
  );
  final container = ProviderScope.containerOf(
    tester.element(find.byType(PlanResultsSheet)),
  );
  loadPlan(container, plan);
  await tester.pumpAndSettle();
  return container;
}

final _readout = find.byType(PlanTissueReadout);
final _slider = find.descendant(of: _readout, matching: find.byType(Slider));

Finder _inReadout(String text) =>
    find.descendant(of: _readout, matching: find.textContaining(text));

double _depth(WidgetTester tester) => tester
    .widget<TissuePressureBarChart>(find.byType(TissuePressureBarChart))
    .status
    .currentDepthMeters;

String _spoken(WidgetTester tester) {
  final slider = tester.widget<Slider>(_slider);
  return slider.semanticFormatterCallback!(slider.value);
}

Future<void> _focusSlider(WidgetTester tester) async {
  await tester.ensureVisible(_slider);
  tester.semantics.performAction(
    find.semantics.byValue(_spoken(tester)),
    SemanticsAction.focus,
  );
  await tester.pumpAndSettle();
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

String _clock(PlanTissueSample sample) =>
    '${sample.seconds ~/ 60}:'
    '${(sample.seconds % 60).toString().padLeft(2, '0')}';

void main() {
  testWidgets("Bailout view shows the previewed deviation's tissues", (
    tester,
  ) async {
    final container = await _mount(tester, ccrWithBailoutPlan());
    container.read(chartDisplayModeProvider.notifier).state =
        ChartDisplayMode.bailout;
    await tester.pumpAndSettle();
    final base = container.read(planChartBailoutProvider).picture!;
    expect(_depth(tester), base.worstCase.depthMeters);

    container.read(contingencySelectionProvider.notifier).toggleDeeper();
    await tester.pumpAndSettle();

    final deeper = container.read(planChartBailoutPreviewProvider).picture!;
    expect(deeper.worstCase.depthMeters, greaterThan(60));
    expect(_depth(tester), deeper.worstCase.depthMeters);
    final delta = container
        .read(resolvedPlanEngineConfigProvider)
        .deviationDepthDelta;
    expect(_inReadout('+${delta.round()}m'), findsOneWidget);
  });

  testWidgets('a previewed contingency names itself, also while scrubbing', (
    tester,
  ) async {
    final container = await _mount(tester, multiGasDecoPlan());
    expect(_inReadout('+'), findsNothing);

    final selection = container.read(contingencySelectionProvider.notifier);
    selection.toggleDeeper();
    selection.toggleLonger();
    await tester.pumpAndSettle();
    final config = container.read(resolvedPlanEngineConfigProvider);
    final label =
        '+${config.deviationDepthDelta.round()}m '
        '+${config.deviationTimeMinutes}\u2032';
    expect(_inReadout(label), findsOneWidget);

    container.read(scrubTimeProvider.notifier).state = 600;
    await tester.pumpAndSettle();
    expect(_inReadout(label), findsOneWidget);

    container.read(scrubTimeProvider.notifier).state = null;
    selection.clear();
    selection.toggleLostGas('oxygen');
    await tester.pumpAndSettle();
    expect(
      container.read(selectedContingencyProvider)!.lostTanks,
      hasLength(1),
    );
    expect(_inReadout('+'), findsNothing);
    expect(_inReadout('O2'), findsOneWidget);
  });

  testWidgets('bailout tissues say so while a newer result is on its way', (
    tester,
  ) async {
    final runner = HeldPlanResultRunner();
    final container = await _mount(
      tester,
      ccrWithBailoutPlan(),
      runner: runner,
    );
    runner.latest(computeBailout).finish();
    container.read(chartDisplayModeProvider.notifier).state =
        ChartDisplayMode.bailout;
    await tester.pumpAndSettle();
    final updating = find.descendant(
      of: find.byKey(const Key('planTissueSection')),
      matching: find.text('Updating'),
    );
    expect(_inReadout('Bailout'), findsOneWidget);
    expect(updating, findsNothing);

    editBottomTime(container, 30 * 60);
    await tester.pumpAndSettle();
    expect(_inReadout('Bailout'), findsOneWidget);
    expect(updating, findsOneWidget);
    // Under its own heading, or it reads as the gas section's.
    expect(
      tester.getTopLeft(updating).dy,
      greaterThan(tester.getTopLeft(find.text('TISSUE LOADING')).dy),
    );

    runner.latest(computeBailout).finish();
    await tester.pumpAndSettle();
    expect(updating, findsNothing);
  });

  testWidgets('one arrow press is one sample on a long deco plan', (
    tester,
  ) async {
    final container = await _mount(tester, multiGasDecoPlan());
    editBottomTime(container, 90 * 60);
    await tester.pumpAndSettle();
    final profile = container.read(activePlanOutcomeProvider).tissueProfile!;
    expect(profile.samples.last.seconds, greaterThan(150 * 60));
    await _focusSlider(tester);

    final after = profile.samples
        .where((s) => s.seconds > profile.bottom.seconds)
        .take(5);
    for (final sample in after) {
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(_spoken(tester), startsWith(_clock(sample)));
      expect(_inReadout(_clock(sample)), findsOneWidget);
      expect(_depth(tester), sample.depth);
    }
  });

  testWidgets('a rename keeps the chosen time and focus, an edit drops them', (
    tester,
  ) async {
    final container = await _mount(tester, multiGasDecoPlan());
    await _focusSlider(tester);
    final bottom = _spoken(tester);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    final chosen = _spoken(tester);
    expect(chosen, isNot(bottom));

    container.read(divePlanNotifierProvider.notifier).updateName('Renamed');
    await tester.pumpAndSettle();
    expect(container.read(divePlanNotifierProvider).name, 'Renamed');
    expect(_spoken(tester), chosen);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    expect(_spoken(tester), bottom);

    await _press(tester, LogicalKeyboardKey.arrowRight);
    editBottomTime(container, 20 * 60);
    await tester.pumpAndSettle();
    expect(_inReadout('Bottom Time'), findsOneWidget);
  });

  testWidgets('bailout tissues stay named at any chosen time', (tester) async {
    final container = await _mount(tester, ccrWithBailoutPlan());
    container.read(chartDisplayModeProvider.notifier).state =
        ChartDisplayMode.bailout;
    await tester.pumpAndSettle();
    expect(_inReadout('Bailout \u00b7 '), findsOneWidget);

    await _focusSlider(tester);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(_inReadout('Bailout \u00b7 ${_spoken(tester)}'), findsOneWidget);

    container.read(scrubTimeProvider.notifier).state = 600;
    container.read(contingencySelectionProvider.notifier).toggleLonger();
    await tester.pumpAndSettle();
    expect(_inReadout('\u2032 \u00b7 Bailout \u00b7 '), findsOneWidget);
  });

  testWidgets('a bailout refresh of the same dive keeps time and focus', (
    tester,
  ) async {
    final runner = HeldPlanResultRunner();
    final container = await _mount(
      tester,
      ccrWithBailoutPlan(),
      runner: runner,
    );
    runner.latest(computeBailout).finish();
    container.read(chartDisplayModeProvider.notifier).state =
        ChartDisplayMode.bailout;
    await tester.pumpAndSettle();
    final updating = find.descendant(
      of: find.byKey(const Key('planTissueSection')),
      matching: find.text('Updating'),
    );
    await _focusSlider(tester);
    final failure = _spoken(tester);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    final next = _spoken(tester);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    final chosen = _spoken(tester);
    expect({failure, next, chosen}, hasLength(3));

    // A fuller cylinder changes the gas figures, not the dive.
    final bailout = container
        .read(divePlanNotifierProvider)
        .tanks
        .firstWhere((tank) => tank.id == 'bo');
    container
        .read(divePlanNotifierProvider.notifier)
        .updateTank(bailout.id, bailout.copyWith(startPressure: 230));
    await tester.pumpAndSettle();
    expect(updating, findsOneWidget);
    expect(_spoken(tester), chosen);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    expect(_spoken(tester), next);

    runner.latest(computeBailout).finish();
    await tester.pumpAndSettle();
    expect(updating, findsNothing);
    expect(_spoken(tester), next);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    expect(_spoken(tester), failure);
  });
}
