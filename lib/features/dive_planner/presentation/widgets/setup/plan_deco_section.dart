import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/setup/plan_air_breaks_control.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/setup/plan_last_stop_selector.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/setup/plan_number_field.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    show PlanMode;
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Deco settings for the Setup accordion: gradient factors and the last stop
/// depth; the deco-model radio (Buhlmann / VPM-B / Recreational) lands here
/// in later phases (spec G1/G2).
class PlanDecoSection extends ConsumerWidget {
  const PlanDecoSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final planState = ref.watch(divePlanNotifierProvider);
    final notifier = ref.read(divePlanNotifierProvider.notifier);
    final units = ref.watch(unitFormatterProvider);
    final gfLow = ref.watch(gfLowProvider);
    final gfHigh = ref.watch(gfHighProvider);
    final bailoutGf = ref.watch(plannerBailoutGfProvider);
    final defaultBailoutHigh = bailoutGf?.high ?? planState.gfHigh ?? gfHigh;
    // The solver holds the low to the high (PlanEngineConfig.bailoutGf), so
    // the low box shows and accepts no more than that.
    final bailoutHigh = planState.bailoutGfHigh ?? defaultBailoutHigh;
    int heldToHigh(int low) => math.min(low, bailoutHigh);
    final bailoutLow = planState.bailoutGfLow;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _GfField(
          label: context.l10n.divePlanner_label_gfLow,
          value: planState.gfLow,
          hintValue: gfLow,
          onChanged: (value) =>
              notifier.updateGradientFactors(value, planState.gfHigh),
        ),
        _GfField(
          label: context.l10n.divePlanner_label_gfHigh,
          value: planState.gfHigh,
          hintValue: gfHigh,
          onChanged: (value) =>
              notifier.updateGradientFactors(planState.gfLow, value),
        ),
        // Only a loop plan bails out to open circuit (issue #5924). An unset
        // field follows Settings, which itself may follow the plan's GF.
        if (planState.mode != PlanMode.oc) ...[
          _GfField(
            key: const Key('planBailoutGfLow'),
            label: context.l10n.divePlanner_label_bailoutGfLow,
            value: bailoutLow == null ? null : heldToHigh(bailoutLow),
            hintValue: heldToHigh(bailoutGf?.low ?? planState.gfLow ?? gfLow),
            max: bailoutHigh,
            onChanged: (value) => notifier.updateBailoutGradientFactors(
              value,
              planState.bailoutGfHigh,
            ),
          ),
          _GfField(
            key: const Key('planBailoutGfHigh'),
            label: context.l10n.divePlanner_label_bailoutGfHigh,
            value: planState.bailoutGfHigh,
            hintValue: defaultBailoutHigh,
            onChanged: (value) => notifier.updateBailoutGradientFactors(
              planState.bailoutGfLow,
              value,
            ),
          ),
        ],
        const SizedBox(height: 8),
        PlanLastStopSelector(
          value: planState.lastStopDepth,
          defaultValueMeters: ref.watch(lastStopDepthProvider),
          units: units,
          onChanged: notifier.updateLastStopDepth,
        ),
        const SizedBox(height: 8),
        PlanAirBreaksControl(
          policy: planState.airBreaks,
          explicitlyOff: planState.airBreaksExplicitlyOff,
          defaultPolicy: ref.watch(plannerAirBreakPolicyProvider),
          onChanged: (policy, {required explicitlyOff}) =>
              notifier.setAirBreaks(policy, explicitlyOff: explicitlyOff),
        ),
      ],
    );
  }
}

/// One gradient factor as a whole percentage, on the same two columns as
/// every other planner number box.
class _GfField extends StatelessWidget {
  const _GfField({
    super.key,
    required this.label,
    required this.value,
    required this.hintValue,
    required this.onChanged,
    this.max = _max,
  });

  final String label;

  /// The plan's own override; null = follows [hintValue] (issue #3552).
  final int? value;

  /// The diver's Settings default, shown as the field's placeholder.
  final int hintValue;

  /// Receives the new override, or null when the field is cleared.
  final ValueChanged<int?> onChanged;

  /// The highest percentage the box accepts.
  final int max;

  // Buhlmann gradient factors are a percentage of the M-value line; below 10%
  // the schedule stops being divable and above 100% it is no longer a
  // gradient factor at all.
  static const _min = 10.0;
  static const _max = 100;

  @override
  Widget build(BuildContext context) {
    return PlanNumberField(
      label: label,
      value: value?.toDouble(),
      hintValue: hintValue.toDouble(),
      suffixText: '%',
      isInteger: true,
      min: _min,
      max: math.max(max.toDouble(), _min),
      semanticsLabel: '$label (${value ?? hintValue}%)',
      onChanged: (v) => onChanged(v?.round()),
    );
  }
}
