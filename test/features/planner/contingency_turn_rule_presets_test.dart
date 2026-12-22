import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/turn_rule_choice.dart';
import 'package:submersion/features/planner/presentation/widgets/contingency_settings_section.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../helpers/mock_providers.dart';
import '../../helpers/planner_results.dart';
import '../../helpers/test_app.dart';

/// Quarters and sixths in the plan's Contingency turn rule (issue #5498):
/// presets of Custom, stored as custom plus their fraction.
void main() {
  Future<ProviderContainer> pumpSection(WidgetTester tester) async {
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...plannerResultsInline(),
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        ],
        child: const SizedBox(
          width: 500,
          child: SingleChildScrollView(child: ContingencySettingsSection()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(
      tester.element(find.byType(ContingencySettingsSection)),
    );
  }

  Future<void> pick(WidgetTester tester, String label) async {
    await tester.tap(find.byType(DropdownButtonFormField<TurnRuleChoice?>));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  Finder fractionField() => find.byType(TextFormField);

  testWidgets('picking Quarters stores custom with a quarter', (tester) async {
    final container = await pumpSection(tester);
    await pick(tester, 'Quarters');
    final plan = container.read(divePlanNotifierProvider);
    expect(plan.turnPressureRule, domain.TurnPressureRule.custom);
    expect(plan.turnPressureFraction, 0.25);
    // A preset, not Custom: no fraction field, and the dropdown names it.
    expect(fractionField(), findsNothing);
    expect(find.text('Quarters'), findsOneWidget);
  });

  testWidgets('picking Sixths stores custom with a sixth', (tester) async {
    final container = await pumpSection(tester);
    await pick(tester, 'Sixths');
    final plan = container.read(divePlanNotifierProvider);
    expect(plan.turnPressureRule, domain.TurnPressureRule.custom);
    expect(plan.turnPressureFraction, closeTo(1 / 6, 1e-12));
    expect(find.text('Sixths'), findsOneWidget);
  });

  testWidgets('Custom after a preset stays Custom, starting from its value', (
    tester,
  ) async {
    final container = await pumpSection(tester);
    await pick(tester, 'Quarters');
    await pick(tester, 'Custom');
    expect(find.text('Custom'), findsOneWidget);
    expect(fractionField(), findsOneWidget);
    expect(
      tester.widget<TextFormField>(fractionField()).controller!.text,
      '0.25',
    );
    expect(container.read(divePlanNotifierProvider).turnPressureFraction, 0.25);
  });

  testWidgets('typing a quarter into Custom keeps the field open', (
    tester,
  ) async {
    final container = await pumpSection(tester);
    await pick(tester, 'Custom');
    await tester.enterText(fractionField(), '0.25');
    await tester.pumpAndSettle();
    expect(fractionField(), findsOneWidget);
    expect(container.read(divePlanNotifierProvider).turnPressureFraction, 0.25);
  });

  testWidgets('typing a quarter into a stored Custom keeps the field open', (
    tester,
  ) async {
    // A plan that loads with its own custom fraction, Custom never picked in
    // this session: the field it shows must not vanish mid-entry.
    final container = await pumpSection(tester);
    container
        .read(divePlanNotifierProvider.notifier)
        .updateContingencies(
          turnRule: domain.TurnPressureRule.custom,
          turnFraction: 0.3,
        );
    await tester.pumpAndSettle();
    expect(fractionField(), findsOneWidget);

    await tester.enterText(fractionField(), '0.25');
    await tester.pumpAndSettle();
    expect(fractionField(), findsOneWidget);
    expect(find.text('Custom'), findsOneWidget);
    expect(container.read(divePlanNotifierProvider).turnPressureFraction, 0.25);
  });

  testWidgets('a stored sixth reads back as Sixths', (tester) async {
    final container = await pumpSection(tester);
    container
        .read(divePlanNotifierProvider.notifier)
        .updateContingencies(
          turnRule: domain.TurnPressureRule.custom,
          turnFraction: 1 / 6,
        );
    await tester.pumpAndSettle();
    expect(find.text('Sixths'), findsOneWidget);
    expect(fractionField(), findsNothing);
  });

  testWidgets('a halves plan leaves the stored fraction alone', (tester) async {
    final container = await pumpSection(tester);
    await pick(tester, 'Quarters');
    await pick(tester, 'Halves');
    final plan = container.read(divePlanNotifierProvider);
    expect(plan.turnPressureRule, domain.TurnPressureRule.halves);
    expect(find.text('Halves'), findsOneWidget);
  });
}
