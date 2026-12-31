import 'package:flutter/material.dart';

import 'package:submersion/core/utils/switch_depth_format.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/setup/plan_choice_wrap.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/setup/plan_number_field.dart';
import 'package:submersion/features/planner/domain/services/dive_plan_state_mapper.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart'
    show ccrSwitchHolds;
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart'
    show resolvedPlanEngineConfigProvider;
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/presentation/widgets/ccr_ascent_stages_control.dart';
import 'package:submersion/features/planner/presentation/widgets/ccr_setpoint_control.dart';
import 'package:submersion/features/planner/presentation/widgets/ccr_switch_depth_control.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Setpoint controls for a CCR plan: low and high setpoint (bar), the
/// depth below which the high setpoint is in force, and the setpoints the
/// loop rises to on the ascent (issue #5923).
///
/// Each is a Default/Custom (switch depth: Default/Off/Custom) choice, like
/// the other overridable Setup controls (issue #3793). Default follows the
/// diver's Settings and shows that value; Custom writes the plan's own,
/// starting from the Settings value. The controls stack, which keeps every
/// label and choice readable at any width.
class CcrSettingsSection extends ConsumerWidget {
  const CcrSettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(divePlanNotifierProvider);
    final notifier = ref.read(divePlanNotifierProvider.notifier);
    final units = ref.watch(unitFormatterProvider);
    final settingsLow = ref.watch(ccrSetpointLowProvider);
    final settingsHigh = ref.watch(ccrSetpointHighProvider);
    final settingsDepth = ref.watch(ccrSetpointSwitchDepthProvider);
    final settingsStages = ref.watch(ccrAscentSetpointStagesProvider);

    final List<PlanSegment> holds = state.setpointSwitchAtBottom
        ? ccrSwitchHolds(
            divePlanFromState(state),
            ref.watch(resolvedPlanEngineConfigProvider),
          )
        : const [];
    // Full width, so the controls start at the accordion's left edge rather
    // than being centred by a parent that shrink-wraps them on a phone.
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CcrSetpointControl(
            title: l10n.plannerCanvas_ccr_setpointLow,
            value: state.setpointLow,
            defaultValue: settingsLow,
            onDefault: () => notifier.updateSetpoints(clearLow: true),
            onCustom: (v) => notifier.updateSetpoints(low: v),
          ),
          const SizedBox(height: 12),
          CcrSetpointControl(
            title: l10n.plannerCanvas_ccr_setpointHigh,
            value: state.setpointHigh,
            defaultValue: settingsHigh,
            onDefault: () => notifier.updateSetpoints(clearHigh: true),
            onCustom: (v) => notifier.updateSetpoints(high: v),
          ),
          const SizedBox(height: 12),
          CcrSwitchDepthControl(
            title: l10n.plannerCanvas_ccr_switchDepth,
            depth: state.setpointSwitchDepth,
            switchOff: state.setpointSwitchOff,
            switchAtBottom: state.setpointSwitchAtBottom,
            defaultDepth: settingsDepth,
            units: units,
            onDefault: () => notifier.updateSetpoints(
              clearSwitchDepth: true,
              switchOff: false,
              switchAtBottom: false,
            ),
            onOff: () => notifier.updateSetpoints(
              switchOff: true,
              switchAtBottom: false,
            ),
            onBottom: () => notifier.updateSetpoints(
              switchAtBottom: true,
              switchOff: false,
            ),
            onCustom: (meters) => notifier.updateSetpoints(
              switchDepth: meters,
              switchOff: false,
              switchAtBottom: false,
            ),
          ),
          const SizedBox(height: Spacing.s12),
          if (state.setpointSwitchAtBottom && !state.setpointSwitchOff) ...[
            if (holds.isNotEmpty) ...[
              PlanChoiceWrap<String>(
                options: [
                  ('', l10n.divePlanner_label_default),
                  for (final hold in holds)
                    (
                      hold.id,
                      '#${hold.order + 1} · ${formatSwitchDepth(units, hold.targetDepth)}',
                    ),
                ],
                selected:
                    holds.any((h) => h.id == state.setpointSwitchSegmentId)
                    ? state.setpointSwitchSegmentId!
                    : '',
                onChanged: (id) => notifier.updateSetpoints(
                  switchSegmentId: id,
                  clearSwitchSegment: id.isEmpty,
                ),
              ),
              const SizedBox(height: Spacing.s12),
            ],
            PlanNumberField(
              key: const ValueKey('ccr-return-depth'),
              label: l10n.diveLog_detail_sacSegments_phaseAscent,
              semanticsLabel:
                  '${l10n.diveLog_detail_sacSegments_phaseAscent} · ${l10n.plannerCanvas_ccr_switchDepth}',
              value: state.setpointSwitchDepth == null
                  ? null
                  : units.convertDepth(state.setpointSwitchDepth!),
              hintValue: units.convertDepth(settingsDepth),
              suffixText: units.depthSymbol,
              decimals: 1,
              min: 0,
              max: units.convertDepth(100),
              onChanged: (depth) => notifier.updateSetpoints(
                switchDepth: depth == null ? null : units.depthToMeters(depth),
                clearSwitchDepth: depth == null,
              ),
            ),
            TextButton(
              onPressed: () => notifier.updateSetpoints(clearSwitchDepth: true),
              child: Text(
                '${l10n.divePlanner_label_default} · ${formatSwitchDepth(units, settingsDepth)}',
              ),
            ),
            const SizedBox(height: Spacing.s12),
          ],
          CcrAscentStagesControl(
            stages: state.ascentSetpointStages,
            defaultStages: settingsStages,
            units: units,
            onChanged: notifier.updateAscentSetpointStages,
          ),
        ],
      ),
    );
  }
}
