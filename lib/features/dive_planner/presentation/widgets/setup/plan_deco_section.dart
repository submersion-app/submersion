import 'package:flutter/material.dart';

import 'package:submersion/core/deco/bailout_gradient_factors.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/setup/plan_air_breaks_control.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/setup/plan_last_stop_selector.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/setup/plan_number_field.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    show PlanMode;
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/bailout_gf_raised_note.dart';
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
    final bailoutGf = ref.watch(
      settingsProvider.select((s) => s.plannerOwnBailoutGf),
    );
    // The boxes show only what the solver uses (PlanEngineConfig.bailoutGf):
    // no less than the plan's own GF low, and a low no higher than the high.
    final planLow = planState.gfLow ?? gfLow;
    final planHigh = planState.gfHigh ?? gfHigh;
    final ownLow = planState.bailoutGfLow ?? bailoutGf?.low;
    final ownHigh = planState.bailoutGfHigh ?? bailoutGf?.high;
    final heldBailout = resolvedBailoutGf(
      low: ownLow,
      high: ownHigh,
      normalLow: planLow,
      normalHigh: planHigh,
    );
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
            value: planState.bailoutGfLow == null ? null : heldBailout.low,
            hintValue: heldBailout.low,
            min: planLow,
            // A low above the high takes it along, as in BailoutGfDialog.
            // Stopping at the high would cap it at the plan's own GF high
            // while the bailout's is still empty.
            onChanged: (value) => notifier.updateBailoutGradientFactors(
              value,
              value != null && value > heldBailout.high
                  ? value
                  : planState.bailoutGfHigh,
            ),
          ),
          _GfField(
            key: const Key('planBailoutGfHigh'),
            label: context.l10n.divePlanner_label_bailoutGfHigh,
            value: planState.bailoutGfHigh == null ? null : heldBailout.high,
            hintValue: heldBailout.high,
            min: planLow,
            onChanged: (value) => notifier.updateBailoutGradientFactors(
              planState.bailoutGfLow,
              value,
            ),
          ),
          Text(
            context.l10n.settings_decompression_bailoutGf_lowest(planLow),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          // Nothing is raised while the bailout follows the plan's own pair.
          if (ownLow != null || ownHigh != null)
            BailoutGfRaisedNote(
              asked: (low: ownLow ?? planLow, high: ownHigh ?? planHigh),
              normalLow: planLow,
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
    this.min = _min,
  });

  final String label;

  /// The plan's own override; null = follows [hintValue] (issue #3552).
  final int? value;

  /// The diver's Settings default, shown as the field's placeholder.
  final int hintValue;

  /// Receives the new override, or null when the field is cleared.
  final ValueChanged<int?> onChanged;

  /// The lowest percentage the box accepts.
  final int min;

  // Buhlmann gradient factors are a percentage of the M-value line; below 10%
  // the schedule stops being divable and above 100% it is no longer a
  // gradient factor at all.
  static const _min = 10;
  static const _max = 100.0;

  @override
  Widget build(BuildContext context) {
    return PlanNumberField(
      label: label,
      value: value?.toDouble(),
      hintValue: hintValue.toDouble(),
      suffixText: '%',
      isInteger: true,
      min: min.toDouble(),
      max: _max,
      semanticsLabel: '$label (${value ?? hintValue}%)',
      onChanged: (v) => onChanged(v?.round()),
    );
  }
}
