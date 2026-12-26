import 'package:flutter/material.dart';

import 'package:submersion/core/deco/entities/setpoint_stage.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/setup/plan_choice_wrap.dart';
import 'package:submersion/features/planner/presentation/widgets/ccr_ascent_stages_editor.dart';
import 'package:submersion/l10n/l10n_extension.dart';

enum _StagesChoice { default_, off, custom }

/// Default/Off/Custom control for a CCR plan's ascent setpoint stages (issue
/// #5923), shaped like the switch depth's: "Default" follows the diver's
/// Settings and lists them, "Off" gives this plan none whatever Settings
/// hold, and "Custom" edits the plan's own, starting from the Settings ones
/// (or one row when Settings have none).
class CcrAscentStagesControl extends StatelessWidget {
  const CcrAscentStagesControl({
    super.key,
    required this.stages,
    required this.defaultStages,
    required this.units,
    required this.onChanged,
  });

  /// This plan's own stages: null follows Settings, empty is Off.
  final List<SetpointStage>? stages;

  /// The diver's Settings stages.
  final List<SetpointStage> defaultStages;

  final UnitFormatter units;

  /// Receives the plan's new stages: null for Default, empty for Off.
  final ValueChanged<List<SetpointStage>?> onChanged;

  _StagesChoice get _choice {
    final own = stages;
    if (own == null) return _StagesChoice.default_;
    return own.isEmpty ? _StagesChoice.off : _StagesChoice.custom;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final choice = _choice;
    final hintStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.hintColor,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.ccrAscentStages_title, style: theme.textTheme.bodyMedium),
        const SizedBox(height: Spacing.s6),
        PlanChoiceWrap<_StagesChoice>(
          options: [
            (_StagesChoice.default_, l10n.divePlanner_label_default),
            (_StagesChoice.off, l10n.divePlanner_label_off),
            (_StagesChoice.custom, l10n.divePlanner_label_airBreaksCustom),
          ],
          selected: choice,
          onChanged: (picked) {
            if (picked == choice) return;
            switch (picked) {
              case _StagesChoice.default_:
                onChanged(null);
              case _StagesChoice.off:
                onChanged(const []);
              case _StagesChoice.custom:
                onChanged(
                  defaultStages.isEmpty
                      ? [CcrAscentStagesEditor.nextStage(const [])]
                      : defaultStages,
                );
            }
          },
        ),
        const SizedBox(height: Spacing.s8),
        switch (choice) {
          _StagesChoice.default_ => Text(
            formatAscentStages(l10n, units, defaultStages),
            style: hintStyle,
          ),
          _StagesChoice.off => Text(
            l10n.ccrAscentStages_offNote,
            style: hintStyle,
          ),
          _StagesChoice.custom => CcrAscentStagesEditor(
            stages: stages!,
            units: units,
            onChanged: onChanged,
          ),
        },
      ],
    );
  }
}
