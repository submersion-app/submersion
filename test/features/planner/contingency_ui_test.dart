import 'package:submersion/features/planner/presentation/chart/plan_chart_backdrop_painter.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_series_painter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/setup/plan_number_field.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/turn_rule_choice.dart';
import 'package:submersion/features/planner/domain/entities/plan_setting_group.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_providers.dart';
import 'package:submersion/features/planner/presentation/widgets/contingency_chips.dart';
import 'package:submersion/features/planner/presentation/widgets/contingency_settings_section.dart';
import 'package:submersion/features/planner/presentation/chart/plan_profile_chart.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_results_sheet.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../helpers/planner_results.dart';
import '../../helpers/test_app.dart';

class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier() : super(const AppSettings());

  @override
  Future<void> setMapStyle(MapStyle style) async =>
      state = state.copyWith(mapStyle: style);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

List<dynamic> _overrides() => [
  ...plannerResultsInline(),
  settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
];

/// Leaves only a linear descent, so the plan has no bottom a time delta can
/// lengthen. The quick plan's one leg includes the descent (#5183), so
/// removing a leg would empty the plan instead.
void _dropBottom(ProviderContainer container) {
  final leg = container.read(divePlanNotifierProvider).segments.last;
  container
      .read(divePlanNotifierProvider.notifier)
      .updateSegment(
        leg.id,
        leg.copyWith(splitAtConfiguredRate: false, durationSeconds: 150),
      );
}

void main() {
  testWidgets('selecting a deviation ghosts a second profile line', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        overrides: _overrides(),
        child: const SizedBox(
          width: 500,
          height: 400,
          child: Column(
            children: [
              Expanded(child: PlanProfileChart()),
              ContingencyChips(),
            ],
          ),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PlanProfileChart)),
    );
    container
        .read(divePlanNotifierProvider.notifier)
        .addSimplePlan(maxDepth: 45, bottomTimeMinutes: 25);
    await tester.pumpAndSettle();

    PlanChartSeriesPainter seriesPainter() =>
        tester
                .widget<CustomPaint>(find.byKey(const Key('planChartSeries')))
                .painter
            as PlanChartSeriesPainter;
    PlanChartBackdropPainter backdropPainter() =>
        tester
                .widget<CustomPaint>(find.byKey(const Key('planChartBackdrop')))
                .painter
            as PlanChartBackdropPainter;
    expect(seriesPainter().ghost, isNull);

    final baseCeiling = backdropPainter().ceiling;

    await tester.tap(find.text('+5m'));
    await tester.pumpAndSettle();

    expect(container.read(contingencySelectionProvider).deviationKey, 'deeper');
    expect(seriesPainter().ghost, isNotNull);
    // The backdrop's ceiling band must track the previewed contingency, not
    // stay pinned to the base plan.
    expect(backdropPainter().ceiling, seriesPainter().ghost!.ceiling);
    expect(backdropPainter().ceiling, isNot(baseCeiling));

    // Back to base clears the ghost and restores the base ceiling.
    await tester.tap(find.text('Base'));
    await tester.pumpAndSettle();
    expect(seriesPainter().ghost, isNull);
    expect(backdropPainter().ceiling, baseCeiling);
  });

  testWidgets('time chips are hidden while the plan has no bottom', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(overrides: _overrides(), child: const ContingencyChips()),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ContingencyChips)),
    );
    final notifier = container.read(divePlanNotifierProvider.notifier);
    notifier.addSimplePlan(maxDepth: 45, bottomTimeMinutes: 25);
    await tester.pumpAndSettle();

    expect(find.text('+5\u2032'), findsOneWidget);
    await tester.tap(find.text('+5\u2032'));
    await tester.pumpAndSettle();
    expect(container.read(selectedContingencyProvider), isNotNull);

    // Drop the bottom: only the linear descent is left, so a time delta has
    // nothing to lengthen and the time chips go, along with the preview.
    _dropBottom(container);
    await tester.pumpAndSettle();

    expect(find.text('Base'), findsOneWidget);
    expect(find.text('+5m'), findsOneWidget);
    expect(find.text('+5\u2032'), findsNothing);
    expect(find.text('+5m +5\u2032'), findsNothing);
    expect(container.read(selectedContingencyProvider), isNull);

    // The selection went with the chips: restoring a bottom brings the time
    // chips back but no preview the diver did not ask for.
    expect(container.read(contingencySelectionProvider).deviationKey, isNull);
    notifier.addSimplePlan(maxDepth: 45, bottomTimeMinutes: 25);
    await tester.pumpAndSettle();
    expect(find.text('+5\u2032'), findsOneWidget);
    expect(container.read(selectedContingencyProvider), isNull);
  });

  testWidgets('chips mounted on a plan with no bottom clear a stale +time '
      'selection', (tester) async {
    final showChips = ValueNotifier(false);
    addTearDown(showChips.dispose);
    await tester.pumpWidget(
      testApp(
        overrides: _overrides(),
        child: ValueListenableBuilder<bool>(
          key: const Key('chipsHost'),
          valueListenable: showChips,
          builder: (_, show, _) =>
              show ? const ContingencyChips() : const SizedBox.shrink(),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byKey(const Key('chipsHost'))),
    );
    final notifier = container.read(divePlanNotifierProvider.notifier);
    notifier.addSimplePlan(maxDepth: 45, bottomTimeMinutes: 25);
    container
        .read(contingencySelectionProvider.notifier)
        .selectDeviation('longer');
    // The bottom goes while the chips are not on screen.
    _dropBottom(container);

    showChips.value = true;
    await tester.pumpAndSettle();
    expect(container.read(contingencySelectionProvider).deviationKey, isNull);

    notifier.addSimplePlan(maxDepth: 45, bottomTimeMinutes: 25);
    await tester.pumpAndSettle();
    expect(container.read(selectedContingencyProvider), isNull);
  });

  testWidgets('losing the bottom clears a +time selection with no chips on '
      'screen', (tester) async {
    await tester.pumpWidget(
      testApp(
        overrides: _overrides(),
        child: const SizedBox.shrink(key: Key('noChips')),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byKey(const Key('noChips'))),
    );
    final notifier = container.read(divePlanNotifierProvider.notifier);
    notifier.addSimplePlan(maxDepth: 45, bottomTimeMinutes: 25);
    container
        .read(contingencySelectionProvider.notifier)
        .selectDeviation('both');
    await tester.pump();

    // Edited elsewhere (the segment list, say) while the chart is not shown.
    // Only the +time toggle goes; +depth still applies without a bottom.
    _dropBottom(container);
    await tester.pump();
    expect(container.read(contingencySelectionProvider).deviationKey, 'deeper');

    // Restoring a bottom does not bring +time back.
    notifier.addSimplePlan(maxDepth: 45, bottomTimeMinutes: 25);
    await tester.pump();
    expect(container.read(contingencySelectionProvider).deviationKey, 'deeper');
    container.read(contingencySelectionProvider.notifier).clear();

    // +depth still applies without a bottom, so it stays selected.
    container
        .read(contingencySelectionProvider.notifier)
        .selectDeviation('deeper');
    _dropBottom(container);
    await tester.pump();
    expect(container.read(contingencySelectionProvider).deviationKey, 'deeper');
    expect(container.read(selectedContingencyProvider), isNotNull);
  });

  testWidgets('overlay chips render a single row strip and drive selection', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        overrides: _overrides(),
        child: const Scaffold(
          body: Stack(
            children: [
              Positioned(
                left: 8,
                right: 56,
                bottom: 8,
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: ContingencyChips(overlay: true),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ContingencyChips)),
    );
    // No segments: the selector renders nothing.
    expect(find.text('Base'), findsNothing);

    container
        .read(divePlanNotifierProvider.notifier)
        .addSimplePlan(maxDepth: 45, bottomTimeMinutes: 25);
    await tester.pumpAndSettle();

    expect(find.text('Base'), findsOneWidget);
    // Overlay mode is a single-row strip, not the wrapping layout.
    expect(find.byType(Wrap), findsNothing);

    await tester.tap(find.text('+5m'));
    await tester.pumpAndSettle();
    expect(container.read(contingencySelectionProvider).deviationKey, 'deeper');
  });

  group('the gas row explains a missing turn or min gas (#3603)', () {
    Future<DivePlanNotifier> pumpSheet(WidgetTester tester) async {
      await tester.pumpWidget(
        testApp(
          overrides: _overrides(),
          child: SizedBox(
            width: 520,
            height: 900,
            child: PlanResultsSheet(controller: ScrollController()),
          ),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PlanResultsSheet)),
      );
      final notifier = container.read(divePlanNotifierProvider.notifier);
      notifier.addSimplePlan(maxDepth: 30, bottomTimeMinutes: 20);
      return notifier;
    }

    testWidgets('no turn rule is named next to the min gas', (tester) async {
      await pumpSheet(tester);
      await tester.pumpAndSettle();

      expect(find.textContaining('turn @'), findsNothing);
      expect(find.textContaining('no turn rule set'), findsOneWidget);
      expect(find.textContaining('min gas '), findsOneWidget);
    });

    testWidgets('a back gas without a start pressure says so', (tester) async {
      final notifier = await pumpSheet(tester);
      notifier.updateContingencies(turnRule: domain.TurnPressureRule.thirds);
      final tank = notifier.state.tanks.single;
      notifier.updateTank(
        tank.id,
        DiveTank(
          id: tank.id,
          name: tank.name,
          volume: tank.volume,
          workingPressure: tank.workingPressure,
          gasMix: tank.gasMix,
          role: tank.role,
          order: tank.order,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('turn and min gas need a start pressure'),
        findsOneWidget,
      );
      expect(find.textContaining('turn @'), findsNothing);
    });

    testWidgets('with no depth yet, only the turn names the start pressure', (
      tester,
    ) async {
      // Min gas needs a depth to work from, so before any segment exists the
      // turn is the one figure a missing start pressure blanks.
      await tester.pumpWidget(
        testApp(
          overrides: _overrides(),
          child: SizedBox(
            width: 520,
            height: 900,
            child: PlanResultsSheet(controller: ScrollController()),
          ),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PlanResultsSheet)),
      );
      final notifier = container.read(divePlanNotifierProvider.notifier);
      notifier.updateContingencies(turnRule: domain.TurnPressureRule.thirds);
      final tank = notifier.state.tanks.single;
      notifier.updateTank(
        tank.id,
        DiveTank(
          id: tank.id,
          name: tank.name,
          volume: tank.volume,
          workingPressure: tank.workingPressure,
          gasMix: tank.gasMix,
          role: tank.role,
          order: tank.order,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('turn needs a start pressure'),
        findsOneWidget,
      );
      expect(find.textContaining('min gas'), findsNothing);
    });

    testWidgets('no rule and no start pressure name each input', (
      tester,
    ) async {
      final notifier = await pumpSheet(tester);
      final tank = notifier.state.tanks.single;
      notifier.updateTank(
        tank.id,
        DiveTank(
          id: tank.id,
          name: tank.name,
          volume: tank.volume,
          workingPressure: tank.workingPressure,
          gasMix: tank.gasMix,
          role: tank.role,
          order: tank.order,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('no turn rule set'), findsOneWidget);
      expect(
        find.textContaining('min gas needs a start pressure'),
        findsOneWidget,
      );
    });

    testWidgets('a zero-litre back gas names the missing size', (tester) async {
      final notifier = await pumpSheet(tester);
      final tank = notifier.state.tanks.single;
      notifier.updateTank(tank.id, tank.copyWith(volume: 0));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('min gas needs a cylinder size'),
        findsOneWidget,
      );
    });
  });

  testWidgets('sheet lists deviation tables and turn pressure', (tester) async {
    await tester.pumpWidget(
      testApp(
        overrides: _overrides(),
        child: SizedBox(
          width: 520,
          height: 900,
          child: PlanResultsSheet(controller: ScrollController()),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PlanResultsSheet)),
    );
    final notifier = container.read(divePlanNotifierProvider.notifier);
    notifier.addSimplePlan(maxDepth: 45, bottomTimeMinutes: 25);
    notifier.updateContingencies(turnRule: domain.TurnPressureRule.thirds);
    await tester.pumpAndSettle();

    expect(find.textContaining('turn @'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('CONTINGENCIES'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('CONTINGENCIES'), findsOneWidget);

    // The deviation tables are collapsed by default (they cost extra engine
    // runs); expand the section before the sub-tables render. Assert on the
    // depth-deviation label '+5m', which is unique to the contingency section
    // (the always-visible range table uses +3m/+6m columns).
    expect(find.text('+5m'), findsNothing);
    expect(container.read(contingenciesExpandedProvider), isFalse);
    await tester.tap(find.text('CONTINGENCIES'));
    await tester.pumpAndSettle();
    expect(container.read(contingenciesExpandedProvider), isTrue);

    await tester.scrollUntilVisible(
      find.text('+5m'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('+5m'), findsOneWidget);
  });

  testWidgets(
    'tapping a deviation row in the sheet selects it and collapsing hides '
    'its table',
    (tester) async {
      // Tall physical surface so the whole sheet fits without scrolling --
      // see the "marking a tank lost" test below for why.
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(520, 3000);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        testApp(
          overrides: _overrides(),
          child: SizedBox(
            width: 520,
            height: 3000,
            child: PlanResultsSheet(controller: ScrollController()),
          ),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PlanResultsSheet)),
      );
      container
          .read(divePlanNotifierProvider.notifier)
          .addSimplePlan(maxDepth: 45, bottomTimeMinutes: 25);
      await tester.pumpAndSettle();

      await tester.tap(find.text('CONTINGENCIES'));
      await tester.pumpAndSettle();

      // Selecting the row's own chip (not the separate ContingencyChips
      // widget, which isn't in this tree) drives the same provider.
      await tester.tap(find.text('+5m'));
      await tester.pumpAndSettle();
      expect(
        container.read(contingencySelectionProvider).deviationKey,
        'deeper',
      );
      expect(container.read(contingencySelectionProvider).lostTankIds, isEmpty);

      // Tapping again deselects.
      await tester.tap(find.text('+5m'));
      await tester.pumpAndSettle();
      expect(container.read(contingencySelectionProvider).deviationKey, isNull);

      // Collapsing hides the row's runtime table but keeps its chip.
      await tester.tap(find.byIcon(Icons.expand_more).first);
      await tester.pumpAndSettle();
      expect(
        container.read(collapsedContingencyKeysProvider),
        contains('deeper'),
      );
      expect(find.text('+5m'), findsOneWidget);
    },
  );

  testWidgets(
    'marking a tank lost ghosts a profile line and combines with a deviation',
    (tester) async {
      // A tall physical surface (not just a tall SizedBox, which a Scaffold
      // body would just clamp back down) so the whole results sheet fits
      // without scrolling -- the section's content height changes as
      // contingencies are selected/collapsed, which would otherwise make
      // scroll-to-find flaky against a virtualized ListView.
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(520, 3000);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        testApp(
          overrides: _overrides(),
          child: SizedBox(
            width: 520,
            height: 3000,
            child: Column(
              children: [
                const SizedBox(height: 250, child: PlanProfileChart()),
                const ContingencyChips(),
                Expanded(
                  child: PlanResultsSheet(controller: ScrollController()),
                ),
              ],
            ),
          ),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PlanProfileChart)),
      );
      final notifier = container.read(divePlanNotifierProvider.notifier);
      notifier.addSimplePlan(maxDepth: 45, bottomTimeMinutes: 25);
      notifier.addTank(
        const DiveTank(
          id: 'deco',
          volume: 11.1,
          startPressure: 200,
          gasMix: GasMix(o2: 50),
          role: TankRole.deco,
        ),
      );
      await tester.pumpAndSettle();

      PlanChartSeriesPainter seriesPainter() =>
          tester
                  .widget<CustomPaint>(find.byKey(const Key('planChartSeries')))
                  .painter
              as PlanChartSeriesPainter;
      expect(seriesPainter().ghost, isNull);

      await tester.tap(find.text('CONTINGENCIES'));
      await tester.pumpAndSettle();

      final sheetLostEan50 = find.descendant(
        of: find.byType(PlanResultsSheet),
        matching: find.text('Lost EAN50'),
      );
      await tester.tap(sheetLostEan50);
      await tester.pumpAndSettle();

      expect(container.read(contingencySelectionProvider).lostTankIds, {
        'deco',
      });
      expect(seriesPainter().ghost, isNotNull);
      // Selecting a row for preview does not affect its own collapse state.
      expect(
        container.read(collapsedContingencyKeysProvider),
        isNot(contains('deco')),
      );

      // Tapping again deselects.
      await tester.tap(sheetLostEan50);
      await tester.pumpAndSettle();
      expect(container.read(contingencySelectionProvider).lostTankIds, isEmpty);
      expect(seriesPainter().ghost, isNull);

      // Collapsing the row hides its runtime table but keeps the chip. The
      // chevron is a 20px glyph, so it needs a box around it to stay
      // tappable: the theme's padded tap target (48) trimmed by compact
      // density (-8).
      final chevron = find.ancestor(
        of: find.byIcon(Icons.expand_more).last,
        matching: find.byType(IconButton),
      );
      expect(tester.getSize(chevron).height, greaterThanOrEqualTo(40));
      expect(tester.getSize(chevron).width, greaterThanOrEqualTo(40));
      await tester.tap(find.byIcon(Icons.expand_more).last);
      await tester.pumpAndSettle();
      expect(
        container.read(collapsedContingencyKeysProvider),
        contains('deco'),
      );
      expect(sheetLostEan50, findsOneWidget);

      // Re-expand, re-select, then pick a deviation chip: the two combine
      // into one preview.
      await tester.tap(find.byIcon(Icons.chevron_right).last);
      await tester.pumpAndSettle();
      await tester.tap(sheetLostEan50);
      await tester.pumpAndSettle();
      expect(container.read(contingencySelectionProvider).lostTankIds, {
        'deco',
      });

      await tester.tap(
        find.descendant(
          of: find.byType(ContingencyChips),
          matching: find.text('+5m'),
        ),
      );
      await tester.pumpAndSettle();
      expect(container.read(contingencySelectionProvider).lostTankIds, {
        'deco',
      });
      expect(
        container.read(contingencySelectionProvider).deviationKey,
        'deeper',
      );
      expect(
        container.read(selectedContingencyProvider)!.lostTanks.single.id,
        'deco',
      );
      expect(seriesPainter().ghost, isNotNull);
    },
  );

  testWidgets('settings section edits deltas, turn rule, and custom fraction', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        overrides: _overrides(),
        child: const SizedBox(
          width: 500,
          child: SingleChildScrollView(child: ContingencySettingsSection()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ContingencySettingsSection)),
    );

    // Depth delta and time delta are PlanNumberField (plain TextField,
    // issue #3552); the turn-pressure fraction below still uses the older
    // NumberField (TextFormField).
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '8');
    await tester.enterText(fields.at(1), '12');
    await tester.pumpAndSettle();
    expect(container.read(divePlanNotifierProvider).deviationDepthDelta, 8.0);
    expect(container.read(divePlanNotifierProvider).deviationTimeMinutes, 12);

    // Pick a turn-pressure rule from the dropdown.
    await tester.tap(find.byType(DropdownButtonFormField<TurnRuleChoice?>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thirds').last);
    await tester.pumpAndSettle();
    expect(
      container.read(divePlanNotifierProvider).turnPressureRule,
      domain.TurnPressureRule.thirds,
    );

    // Custom exposes a fraction field.
    await tester.tap(find.byType(DropdownButtonFormField<TurnRuleChoice?>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Custom').last);
    await tester.pumpAndSettle();
    final fractionField = find.byType(TextFormField).last;
    await tester.enterText(fractionField, '0.4');
    await tester.pumpAndSettle();
    expect(container.read(divePlanNotifierProvider).turnPressureFraction, 0.4);
  });

  Widget settingsSection() => testApp(
    overrides: _overrides(),
    locale: const Locale('en'),
    child: const SizedBox(
      width: 500,
      child: SingleChildScrollView(child: ContingencySettingsSection()),
    ),
  );

  for (final mode in domain.PlanMode.values) {
    testWidgets('the turn rule and its fraction show only on open circuit: '
        '${mode.name} (issue #6258)', (tester) async {
      await tester.pumpWidget(settingsSection());
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ContingencySettingsSection)),
      );
      final notifier = container.read(divePlanNotifierProvider.notifier);
      notifier.updateContingencies(
        turnRule: domain.TurnPressureRule.custom,
        turnFraction: 0.4,
      );
      notifier.updateMode(mode);
      await tester.pumpAndSettle();

      final shown = mode == domain.PlanMode.oc ? findsOneWidget : findsNothing;
      expect(find.byType(DropdownButtonFormField<TurnRuleChoice?>), shown);
      expect(find.byType(TextFormField), shown);
      // The deviations apply to a loop plan too.
      expect(find.byType(PlanNumberField), findsNWidgets(2));
    });
  }

  testWidgets('the turn rule comes back after a loop mode (issue #6258)', (
    tester,
  ) async {
    await tester.pumpWidget(settingsSection());
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ContingencySettingsSection)),
    );
    await tester.tap(find.byType(DropdownButtonFormField<TurnRuleChoice?>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Custom').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '0.4');
    await tester.pumpAndSettle();

    final notifier = container.read(divePlanNotifierProvider.notifier);
    notifier.updateMode(domain.PlanMode.ccr);
    await tester.pumpAndSettle();
    final onLoop = container.read(divePlanNotifierProvider);
    expect(onLoop.turnPressureRule, domain.TurnPressureRule.custom);
    expect(onLoop.turnPressureFraction, 0.4);

    notifier.updateMode(domain.PlanMode.oc);
    await tester.pumpAndSettle();
    expect(find.text('Custom'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '0.4'), findsOneWidget);
  });

  group('in a series (issue #6258)', () {
    const note = 'Only used on open-circuit dives';
    final rule = find.byType(DropdownButtonFormField<TurnRuleChoice?>);

    /// Dive A on [first] and Dive B on [second], with Dive A selected.
    Future<ProviderContainer> pumpSeries(
      WidgetTester tester, {
      required domain.PlanMode first,
      required domain.PlanMode second,
    }) async {
      await tester.pumpWidget(settingsSection());
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ContingencySettingsSection)),
      );
      final editor = container.read(divePlanNotifierProvider.notifier);
      final series = container.read(planSeriesNotifierProvider.notifier);
      editor.addSimplePlan(maxDepth: 30, bottomTimeMinutes: 20);
      series.addDive();
      editor.updateMode(second);
      series.select(0);
      editor.updateMode(first);
      await tester.pumpAndSettle();
      return container;
    }

    testWidgets('a loop dive shows the turn rule its open-circuit dives '
        'follow', (tester) async {
      final container = await pumpSeries(
        tester,
        first: domain.PlanMode.ccr,
        second: domain.PlanMode.oc,
      );
      expect(rule, findsOneWidget);
      expect(find.text(note), findsOneWidget);

      await tester.tap(rule);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Halves').last);
      await tester.pumpAndSettle();
      final openCircuit = container
          .read(planSeriesNotifierProvider)
          .dives[1]
          .state;
      expect(openCircuit.turnPressureRule, domain.TurnPressureRule.halves);

      // On the open-circuit dive the rule counts, so it needs no note.
      container.read(planSeriesNotifierProvider.notifier).select(1);
      await tester.pumpAndSettle();
      expect(rule, findsOneWidget);
      expect(find.text(note), findsNothing);
    });

    testWidgets('a loop dive shows the turn rule Apply to all dives copies', (
      tester,
    ) async {
      final container = await pumpSeries(
        tester,
        first: domain.PlanMode.oc,
        second: domain.PlanMode.oc,
      );
      final editor = container.read(divePlanNotifierProvider.notifier);
      final series = container.read(planSeriesNotifierProvider.notifier);
      series.select(1);
      editor.updateContingencies(turnRule: domain.TurnPressureRule.allUsable);
      editor.updateMode(domain.PlanMode.ccr);
      await tester.pumpAndSettle();
      expect(find.text('All usable'), findsOneWidget);

      series.applyGroupToAll(PlanSettingGroup.contingencies);
      await tester.pumpAndSettle();
      final first = container.read(planSeriesNotifierProvider).dives[0].state;
      expect(first.mode, domain.PlanMode.oc);
      expect(first.turnPressureRule, domain.TurnPressureRule.allUsable);
    });

    testWidgets('a series of loop dives shows no turn rule', (tester) async {
      await pumpSeries(
        tester,
        first: domain.PlanMode.ccr,
        second: domain.PlanMode.scr,
      );
      expect(rule, findsNothing);
      expect(find.text(note), findsNothing);
    });
  });

  // Text the plan does not use: unreadable, or outside 0 to 1.
  for (final typed in ['0.3.5', '', '1.2', '0']) {
    testWidgets('a turn fraction typed as "$typed" gives way to the stored one '
        'after a loop mode (issue #6258)', (tester) async {
      await tester.pumpWidget(settingsSection());
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ContingencySettingsSection)),
      );
      final notifier = container.read(divePlanNotifierProvider.notifier);
      notifier.updateContingencies(
        turnRule: domain.TurnPressureRule.custom,
        turnFraction: 0.4,
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), typed);
      await tester.pumpAndSettle();
      expect(
        container.read(divePlanNotifierProvider).turnPressureFraction,
        0.4,
      );

      notifier.updateMode(domain.PlanMode.ccr);
      await tester.pumpAndSettle();
      notifier.updateMode(domain.PlanMode.oc);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextFormField, '0.4'), findsOneWidget);
    });
  }

  testWidgets('a turn fraction the plan uses keeps every digit after a loop '
      'mode (issue #6258)', (tester) async {
    await tester.pumpWidget(settingsSection());
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ContingencySettingsSection)),
    );
    final notifier = container.read(divePlanNotifierProvider.notifier);
    notifier.updateContingencies(
      turnRule: domain.TurnPressureRule.custom,
      turnFraction: 0.4,
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '0.375');
    await tester.pumpAndSettle();

    notifier.updateMode(domain.PlanMode.ccr);
    await tester.pumpAndSettle();
    notifier.updateMode(domain.PlanMode.oc);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextFormField, '0.375'), findsOneWidget);
  });
}
