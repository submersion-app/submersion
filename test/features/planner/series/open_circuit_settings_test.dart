import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/setup/plan_gas_options_section.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart';
import 'package:submersion/features/planner/domain/entities/turn_rule_choice.dart';
import 'package:submersion/features/planner/domain/services/plan_setting_groups.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_providers.dart';
import 'package:submersion/features/planner/presentation/widgets/contingency_settings_section.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_app.dart';
import 'series_fixtures.dart';

/// Which loop dives of a series show the turn pressure rule and the RMV
/// factor, which only open-circuit dives use (issue #6258): those whose value
/// would reach another dive that uses it, or replace another dive's unseen.
void main() {
  final rule = find.byType(DropdownButtonFormField<TurnRuleChoice?>);
  final factor = find.text('RMV factor');
  final note = find.text('Only used on open-circuit dives');

  /// Both sections over a series of one dive per mode in [modes], every dive
  /// following the first, with the dive at [selected] selected.
  Future<ProviderContainer> pumpSeries(
    WidgetTester tester,
    List<PlanMode> modes, {
    required int selected,
  }) async {
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        ],
        child: const SizedBox(
          width: 500,
          child: SingleChildScrollView(
            child: Column(
              children: [ContingencySettingsSection(), PlanGasOptionsSection()],
            ),
          ),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ContingencySettingsSection)),
    );
    final editor = container.read(divePlanNotifierProvider.notifier);
    final series = container.read(planSeriesNotifierProvider.notifier);
    editor.addSimplePlan(maxDepth: 30, bottomTimeMinutes: 20);
    for (final _ in modes.skip(1)) {
      series.addDive();
    }
    for (final (index, mode) in modes.indexed) {
      series.select(index);
      editor.updateMode(mode);
    }
    series.select(selected);
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('a later loop dive that follows the series shows neither: '
      'setting one there would reach no other dive', (tester) async {
    await pumpSeries(tester, [PlanMode.oc, PlanMode.ccr], selected: 1);

    expect(rule, findsNothing);
    expect(factor, findsNothing);
    expect(note, findsNothing);
  });

  testWidgets('a later loop dive shows the one in a group it keeps its own, '
      'which Apply to all dives would hand on', (tester) async {
    final container = await pumpSeries(tester, [
      PlanMode.oc,
      PlanMode.ccr,
    ], selected: 1);
    final editor = container.read(divePlanNotifierProvider.notifier);

    editor.updateContingencies(depthDelta: 9);
    await tester.pumpAndSettle();
    expect(rule, findsOneWidget);
    expect(factor, findsNothing);
    expect(note, findsOneWidget);

    editor.updateGasOptions(problemSolvingMinutes: 4);
    await tester.pumpAndSettle();
    expect(factor, findsOneWidget);
    expect(note, findsNWidgets(2));
  });

  testWidgets('a first loop dive shows neither once its open-circuit dive '
      'keeps both groups its own', (tester) async {
    final container = await pumpSeries(tester, [
      PlanMode.ccr,
      PlanMode.oc,
    ], selected: 0);
    expect(rule, findsOneWidget);
    expect(factor, findsOneWidget);
    expect(note, findsNWidgets(2));

    final editor = container.read(divePlanNotifierProvider.notifier);
    final series = container.read(planSeriesNotifierProvider.notifier);
    series.select(1);
    editor.updateContingencies(turnRule: TurnPressureRule.halves);
    editor.updateGasOptions(sacFactor: 3);
    series.select(0);
    await tester.pumpAndSettle();
    expect(rule, findsNothing);
    expect(factor, findsNothing);
    expect(note, findsNothing);
  });

  testWidgets('with only loop dives, a dive whose own values differ shows '
      'them before Apply to all dives copies them', (tester) async {
    final container = await pumpSeries(tester, [
      PlanMode.oc,
      PlanMode.oc,
    ], selected: 1);
    final editor = container.read(divePlanNotifierProvider.notifier);
    final series = container.read(planSeriesNotifierProvider.notifier);
    editor.updateContingencies(turnRule: TurnPressureRule.off);
    editor.updateGasOptions(sacFactor: 1);
    editor.updateMode(PlanMode.ccr);
    series.select(0);
    editor.updateMode(PlanMode.ccr);
    series.select(1);
    await tester.pumpAndSettle();
    expect(rule, findsOneWidget);
    expect(factor, findsOneWidget);
    expect(note, findsNWidgets(2));

    series.applyGroupToAll(PlanSettingGroup.contingencies);
    series.applyGroupToAll(PlanSettingGroup.gas);
    await tester.pumpAndSettle();
    expect(rule, findsNothing);
    expect(factor, findsNothing);
    expect(note, findsNothing);
  });

  testWidgets('with only loop dives, a dive that changed another setting of '
      'the group shows neither', (tester) async {
    final container = await pumpSeries(tester, [
      PlanMode.ccr,
      PlanMode.ccr,
    ], selected: 1);
    final editor = container.read(divePlanNotifierProvider.notifier);
    editor.updateContingencies(depthDelta: 9);
    editor.updateGasOptions(problemSolvingMinutes: 4);
    await tester.pumpAndSettle();

    expect(rule, findsNothing);
    expect(factor, findsNothing);
    expect(note, findsNothing);
  });

  testWidgets('a loop dive with its own values shows neither when no '
      'open-circuit dive would take them', (tester) async {
    final container = await pumpSeries(tester, [
      PlanMode.ccr,
      PlanMode.ccr,
      PlanMode.oc,
    ], selected: 2);
    final editor = container.read(divePlanNotifierProvider.notifier);
    final series = container.read(planSeriesNotifierProvider.notifier);
    // The open-circuit dive keeps its own, so Apply to all dives skips it.
    editor.updateContingencies(depthDelta: 7);
    editor.updateGasOptions(problemSolvingMinutes: 3);
    series.select(1);
    editor.updateContingencies(depthDelta: 9);
    editor.updateGasOptions(problemSolvingMinutes: 4);
    await tester.pumpAndSettle();

    expect(rule, findsNothing);
    expect(factor, findsNothing);
    expect(note, findsNothing);
  });

  testWidgets('the fraction a loop dive hides does not show on the '
      'open-circuit dive selected next', (tester) async {
    final container = await pumpSeries(tester, [
      PlanMode.ccr,
      PlanMode.oc,
    ], selected: 1);
    final editor = container.read(divePlanNotifierProvider.notifier);
    final series = container.read(planSeriesNotifierProvider.notifier);
    editor.updateContingencies(
      turnRule: TurnPressureRule.custom,
      turnFraction: 0.4,
    );
    series.select(0);
    editor.updateContingencies(
      turnRule: TurnPressureRule.custom,
      turnFraction: 0.3,
    );
    await tester.pumpAndSettle();
    expect(rule, findsNothing);

    series.select(1);
    await tester.pumpAndSettle();
    expect(container.read(divePlanNotifierProvider).turnPressureFraction, 0.4);
    final box = find.widgetWithText(TextFormField, 'Turn fraction');
    expect(
      find.descendant(of: box, matching: find.text('0.4')),
      findsOneWidget,
    );
  });

  test(
    'only the gas and contingencies groups hold an open-circuit setting',
    () {
      final plan = seriesDiveState();
      final other = plan.copyWith(
        sacFactor: 3,
        turnPressureRule: TurnPressureRule.halves,
      );
      expect(
        [
          for (final group in PlanSettingGroup.values)
            if (!sameOpenCircuitSettings(group, plan, other)) group,
        ],
        unorderedEquals([PlanSettingGroup.gas, PlanSettingGroup.contingencies]),
      );
    },
  );
}
