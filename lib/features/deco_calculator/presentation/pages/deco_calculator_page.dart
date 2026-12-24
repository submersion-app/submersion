import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/constants/gas_mix_display.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/deco_calculator/presentation/info/deco_calculator_info.dart';
import 'package:submersion/l10n/l10n_extension.dart';

import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/deco_info_panel.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    show PlanMode;
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/deco_calculator/presentation/providers/deco_calculator_providers.dart';
import 'package:submersion/features/deco_calculator/presentation/widgets/depth_slider.dart';
import 'package:submersion/features/deco_calculator/presentation/widgets/environment_inputs.dart';
import 'package:submersion/features/deco_calculator/presentation/widgets/gas_mix_selector.dart';
import 'package:submersion/features/deco_calculator/presentation/widgets/gas_warnings_display.dart';
import 'package:submersion/features/deco_calculator/presentation/widgets/time_slider.dart';
import 'package:submersion/features/planning/presentation/widgets/planning_tool_pane.dart';
import 'package:submersion/shared/widgets/app_bar_text_action.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';
import 'package:submersion/shared/widgets/info_sheet/info_units.dart';

/// Interactive deco calculator page with real-time calculations.
///
/// Provides sliders for depth, time, and gas mix with instant feedback
/// on NDL, ceiling, TTS, and tissue loading.
class DecoCalculatorPage extends ConsumerWidget {
  /// Renders without its own Scaffold and AppBar, for the Planning detail
  /// pane. See [PlanningToolPane].
  final bool embedded;

  const DecoCalculatorPage({super.key, this.embedded = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final decoStatus = ref.watch(calcDecoStatusProvider);

    final actions = [
      IconButton(
        icon: const Icon(Icons.refresh),
        onPressed: () => resetCalculator(ref),
        tooltip: context.l10n.decoCalculator_resetToDefaults,
      ),
      Tooltip(
        message: context.l10n.decoCalculator_createPlanTooltip,
        child: AppBarTextAction(
          label: context.l10n.decoCalculator_addToPlanner,
          onPressed: () => _addToPlan(context, ref),
          icon: const Icon(Icons.edit_calendar),
        ),
      ),
    ];

    final content = SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Input parameters card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  InfoTitleRow(
                    title: Text(
                      context.l10n.decoCalculator_diveParameters,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    label: context.l10n.decoCalculator_title,
                    info: (context) =>
                        decoCalculatorInfo(context.l10n, infoUnits(context)),
                  ),
                  const SizedBox(height: 12),
                  const DepthSlider(),
                  const SizedBox(height: 16),
                  const TimeSlider(),
                  const SizedBox(height: 16),
                  const GasMixSelector(),
                  const SizedBox(height: 16),
                  const EnvironmentInputs(),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          const GasWarningsDisplay(),
          const SizedBox(height: 12),
          DecoInfoPanel(
            status: decoStatus,
            showTissueChart: true,
            showDecoStops: true,
            showHeader: true,
            useCard: true,
          ),
        ],
      ),
    );

    if (embedded) {
      return PlanningToolPane(
        title: context.l10n.decoCalculator_title,
        actions: actions,
        child: content,
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.decoCalculator_title),
        actions: actions,
      ),
      body: content,
    );
  }

  void _addToPlan(BuildContext context, WidgetRef ref) {
    final depth = ref.read(calcDepthProvider);
    final time = ref.read(calcEffectiveTimeProvider);
    final o2 = ref.read(calcO2Provider);
    final he = ref.read(calcHeProvider);
    final gasMix = GasMix(o2: o2, he: he);
    final settings = ref.read(settingsProvider);
    final units = UnitFormatter(settings);

    // Get the planner notifier
    final planNotifier = ref.read(divePlanNotifierProvider.notifier);

    final calculatorMode = ref.read(calcModeProvider);
    planNotifier.updateMode(
      calculatorMode == DecoCalculatorMode.ccr ? PlanMode.ccr : PlanMode.oc,
    );
    if (calculatorMode == DecoCalculatorMode.ccr) {
      final setpoint = ref.read(calcSetpointProvider);
      planNotifier.updateSetpoints(
        low: setpoint,
        high: setpoint,
        switchOff: true,
      );
    }

    final planState = ref.read(divePlanNotifierProvider);

    // Update the first tank's gas mix if there is one
    if (planState.tanks.isNotEmpty) {
      final firstTank = planState.tanks.first;
      planNotifier.updateTank(firstTank.id, firstTank.copyWith(gasMix: gasMix));
    }

    // Carry the calculator's environment so the planner's deco is computed
    // in the conditions the diver just looked at (#4314). A blank altitude
    // is sea level in the calculator, so it clears any altitude the plan
    // had. A chosen water type replaces the plan's water (and any custom
    // salinity); Standard (EN13319) has no planner preset, so it leaves the
    // plan's water as it was.
    planNotifier.updateAltitude(ref.read(calcAltitudeProvider));
    final waterType = ref.read(calcWaterTypeProvider);
    if (waterType != null) {
      planNotifier.updateWaterType(waterType);
    }

    // The calculator descended at the Settings rate, so the plan does too
    // rather than at a rate of its own (#5183).
    planNotifier.updateRates(clearDescent: true);

    // Add the simple plan with calculator values
    planNotifier.addSimplePlan(maxDepth: depth, bottomTimeMinutes: time);

    // Navigate to planner. PUSH (not go) so system back returns to the
    // calculator instead of closing the app (#647).
    context.push('/planning/dive-planner');

    // Show confirmation with user's preferred units
    final displayDepth = units.convertDepth(depth);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.l10n.decoCalculator_createdPlanSnackbar(
            displayDepth.toStringAsFixed(0),
            units.depthSymbol,
            time.toString(),
            gasMix.localizedName(context.l10n),
          ),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }
}
