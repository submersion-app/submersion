import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/deco_calculator/presentation/pages/deco_calculator_page.dart';
import 'package:submersion/features/deco_calculator/presentation/providers/deco_calculator_providers.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_tank.dart';
import 'package:submersion/features/planner/domain/services/dive_plan_state_mapper.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    show PlanMode;
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';
import '../../../../helpers/info_sheets.dart';

class _FixedSettings extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _FixedSettings({double ccrSetpointHigh = 1.3})
    : super(const AppSettings().copyWith(ccrSetpointHigh: ccrSetpointHigh));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  /// Pumps the real calculator page with the planner route replaced by a
  /// placeholder, so the shared planner state can be read after the tap.
  Future<ProviderContainer> pumpCalculator(
    WidgetTester tester, {
    double ccrSetpointHigh = 1.3,
  }) async {
    tester.view.physicalSize = const Size(1200, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(
          (ref) => _FixedSettings(ccrSetpointHigh: ccrSetpointHigh),
        ),
      ],
    );
    addTearDown(container.dispose);

    final router = GoRouter(
      initialLocation: '/calculator',
      routes: [
        GoRoute(
          path: '/calculator',
          builder: (_, _) => const DecoCalculatorPage(),
        ),
        GoRoute(
          path: '/planning/dive-planner',
          builder: (_, _) => const Scaffold(body: Text('Planner destination')),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> tapAddToPlanner(WidgetTester tester) async {
    // The action's icon, not its localized label, so a copy change does not
    // break the test.
    await tester.tap(find.byIcon(Icons.edit_calendar));
    await tester.pumpAndSettle();
    expect(find.text('Planner destination'), findsOneWidget);
    // Dismiss the confirmation SnackBar so its timer is not left pending at
    // teardown, whatever duration the page gives it.
    tester
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
        .removeCurrentSnackBar();
    await tester.pumpAndSettle();
  }

  group('Add to Planner carries the calculator environment (#4314)', () {
    testWidgets('a fresh plan takes the selected altitude and water', (
      tester,
    ) async {
      final container = await pumpCalculator(tester);
      container.read(calcDepthProvider.notifier).state = 30;
      container.read(calcAltitudeProvider.notifier).state = 3000;
      container.read(calcWaterTypeProvider.notifier).state = WaterType.fresh;
      await tester.pump();

      await tapAddToPlanner(tester);

      final plan = container.read(divePlanNotifierProvider);
      expect(plan.altitude, 3000);
      expect(plan.waterType, WaterType.fresh);
      expect(plan.salinityPpt, isNull);
      expect(plan.segments.last.targetDepth, 30);
      // The planner's engine now computes in the conditions the calculator
      // showed, not sea-level salt water.
      expect(
        PlanEngine.environmentFor(divePlanFromState(plan)),
        container.read(calcEnvironmentProvider),
      );
    });

    testWidgets('an existing plan drops its old altitude and custom salinity', (
      tester,
    ) async {
      final container = await pumpCalculator(tester);
      final notifier = container.read(divePlanNotifierProvider.notifier);
      notifier.updateAltitude(1500);
      notifier.updateSalinityPpt(70);
      notifier.addSimplePlan(maxDepth: 20, bottomTimeMinutes: 10);

      container.read(calcAltitudeProvider.notifier).state = 3000;
      container.read(calcWaterTypeProvider.notifier).state = WaterType.fresh;
      await tester.pump();

      await tapAddToPlanner(tester);

      final plan = container.read(divePlanNotifierProvider);
      expect(plan.altitude, 3000);
      expect(plan.waterType, WaterType.fresh);
      expect(
        plan.salinityPpt,
        isNull,
        reason: 'a leftover custom salinity would override Fresh Water',
      );
    });

    testWidgets('a below-sea-level altitude computes at its own surface '
        'pressure in the planner', (tester) async {
      final container = await pumpCalculator(tester);
      container.read(calcAltitudeProvider.notifier).state = -430;
      container.read(calcWaterTypeProvider.notifier).state = WaterType.salt;
      await tester.pump();

      await tapAddToPlanner(tester);

      final plan = container.read(divePlanNotifierProvider);
      expect(plan.altitude, -430);
      expect(
        PlanEngine.environmentFor(divePlanFromState(plan)),
        container.read(calcEnvironmentProvider),
        reason: 'the engine used to read -430 m as a 1.0 bar surface',
      );
    });

    testWidgets('a blank altitude is sea level and Standard water leaves the '
        "plan's water alone", (tester) async {
      final container = await pumpCalculator(tester);
      final notifier = container.read(divePlanNotifierProvider.notifier);
      notifier.updateAltitude(1500);
      notifier.updateWaterType(WaterType.brackish);

      // Calculator defaults: altitude blank (sea level), water Standard.
      expect(container.read(calcAltitudeProvider), isNull);
      expect(container.read(calcWaterTypeProvider), isNull);

      await tapAddToPlanner(tester);

      final plan = container.read(divePlanNotifierProvider);
      expect(
        plan.altitude,
        isNull,
        reason: 'the calculator computed at sea level',
      );
      expect(
        plan.waterType,
        WaterType.brackish,
        reason: 'Standard (EN13319) has no planner preset to transfer',
      );
    });
  });
  group('Add to Planner hands over the dive the calculator showed (#5183)', () {
    testWidgets("the plan descends at the calculator's rate", (tester) async {
      final container = await pumpCalculator(tester);
      container.read(divePlanNotifierProvider.notifier).updateRates(descent: 9);

      await tapAddToPlanner(tester);

      expect(container.read(divePlanNotifierProvider).descentRate, isNull);
    });

    testWidgets('a time shorter than the descent goes over as the shortest '
        'bottom time', (tester) async {
      final container = await pumpCalculator(tester);
      // 60 m at the default 18 m/min takes 3:20: 4 min down, plus a minute.
      container.read(calcDepthProvider.notifier).state = 60;
      container.read(calcTimeProvider.notifier).state = 2;
      await tester.pump();
      // The time shown and the slider's lower bound.
      expect(find.text('5 min'), findsNWidgets(2));

      await tapAddToPlanner(tester);

      final segment = container.read(divePlanNotifierProvider).segments.single;
      expect(segment.durationSeconds, 5 * 60);
    });
  });

  testWidgets('Add to Planner carries CCR mode and fixed setpoint', (
    tester,
  ) async {
    final container = await pumpCalculator(tester);
    container.read(calcModeProvider.notifier).state = DecoCalculatorMode.ccr;
    container.read(calcSetpointProvider.notifier).state = 1.4;
    await tester.pump();

    await tapAddToPlanner(tester);

    final plan = container.read(divePlanNotifierProvider);
    expect(plan.mode, PlanMode.ccr);
    expect(plan.setpointLow, 1.4);
    expect(plan.setpointHigh, 1.4);
    expect(plan.setpointSwitchOff, isTrue);
  });

  testWidgets('an OC handoff changes a previously CCR plan back to OC', (
    tester,
  ) async {
    final container = await pumpCalculator(tester);
    container.read(calcModeProvider.notifier).state = DecoCalculatorMode.ccr;
    await tester.pump();
    await tapAddToPlanner(tester);

    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
    container.read(calcModeProvider.notifier).state = DecoCalculatorMode.oc;
    await tester.pump();
    await tapAddToPlanner(tester);

    expect(container.read(divePlanNotifierProvider).mode, PlanMode.oc);
  });

  testWidgets('CCR setpoint uses Settings at startup and after reset', (
    tester,
  ) async {
    final container = await pumpCalculator(tester, ccrSetpointHigh: 1.4);
    expect(container.read(calcSetpointProvider), 1.4);

    container.read(calcSetpointProvider.notifier).state = 0.8;
    await tester.pump();
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();

    expect(container.read(calcSetpointProvider), 1.4);
  });

  testWidgets('Add to Planner updates an existing tank gas mix', (
    tester,
  ) async {
    final container = await pumpCalculator(tester);
    container
        .read(divePlanNotifierProvider.notifier)
        .addTank(const DiveTank(id: 'back', gasMix: GasMix(o2: 21, he: 35)));
    container.read(calcO2Provider.notifier).state = 32;
    container.read(calcHeProvider.notifier).state = 0;
    await tester.pump();

    await tapAddToPlanner(tester);

    expect(
      container.read(divePlanNotifierProvider).tanks.first.gasMix,
      const GasMix(o2: 32),
    );
  });

  testWidgets(
    'the deco calculator explains itself through a header info icon',
    (tester) async {
      await pumpCalculator(tester);
      await tester.pumpAndSettle();
      expect(find.byType(InfoButton), findsWidgets);
      expect(await openEveryInfoSheet(tester), greaterThan(0));
    },
  );
}
