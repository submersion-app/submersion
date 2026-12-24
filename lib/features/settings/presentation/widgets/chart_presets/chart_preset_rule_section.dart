import 'package:flutter/material.dart';

import 'package:submersion/core/constants/app_enums.dart' show DiveMode;
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/features/settings/presentation/widgets/chart_presets/chart_preset_rule_summary.dart';
import 'package:submersion/features/settings/presentation/widgets/chart_presets/chart_preset_switch_groups.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/view_only_lock.dart';

/// "Use automatically" in the preset editor (issue #5504): the dive modes,
/// helium and deco conditions of a preset's rule, each written as it is
/// picked, and a sentence saying what the rule does.
///
/// A rule a newer version wrote cannot be shown: a notice says so, nothing
/// is selected, and the first condition picked here starts a new rule in
/// its place.
class ChartPresetRuleSection extends StatelessWidget {
  const ChartPresetRuleSection({
    super.key,
    required this.rule,
    required this.onChanged,
  });

  final ChartPresetRule rule;
  final ValueChanged<ChartPresetRule> onChanged;

  /// The rule the chips edit: the stored one, or an empty one in place of a
  /// rule this version cannot read.
  ChartPresetRule get _editable =>
      rule.unreadable ? ChartPresetRule.none : rule;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final editable = _editable;
    final conditions = chartPresetRuleConditions(l10n, editable);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChartPresetSectionHeader(
          l10n.settings_chartPresets_editor_useAutomatically,
        ),
        if (rule.unreadable)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Spacing.s16,
              0,
              Spacing.s16,
              Spacing.s8,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline, color: theme.colorScheme.primary),
                const SizedBox(width: Spacing.s8),
                Expanded(
                  child: Text(
                    l10n.settings_chartPresets_editor_ruleUnreadableNotice,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          ),
        _Condition(
          label: l10n.diveLog_diveMode_title,
          chips: [
            for (final mode in DiveMode.values)
              FilterChip(
                label: Text(chartPresetModeLabel(l10n, mode)),
                selected: editable.modes.contains(mode),
                onSelected: (selected) => onChanged(
                  editable.copyWith(
                    modes: {
                      for (final other in DiveMode.values)
                        if (other == mode
                            ? selected
                            : editable.modes.contains(other))
                          other,
                    },
                  ),
                ),
              ),
          ],
        ),
        _Condition(
          label: l10n.settings_chartPresets_editor_helium,
          chips: [
            for (final helium in HeliumCondition.values)
              ChoiceChip(
                label: Text(chartPresetHeliumLabel(l10n, helium)),
                selected: editable.helium == helium,
                onSelected: (_) => onChanged(editable.copyWith(helium: helium)),
              ),
          ],
        ),
        _Condition(
          label: l10n.settings_chartPresets_editor_deco,
          chips: [
            for (final deco in DecoCondition.values)
              ChoiceChip(
                label: Text(chartPresetDecoLabel(l10n, deco)),
                selected: editable.deco == deco,
                onSelected: (_) => onChanged(editable.copyWith(deco: deco)),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Spacing.s16,
            Spacing.s4,
            Spacing.s16,
            Spacing.s8,
          ),
          child: Text(
            conditions.isEmpty
                ? l10n.settings_chartPresets_editor_ruleNone
                : l10n.settings_chartPresets_editor_ruleSentence(
                    conditions.join(l10n.settings_chartPresets_listSeparator),
                  ),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

/// One condition of a rule: its name, then its choices, which wrap onto
/// more lines on a narrow screen.
class _Condition extends StatelessWidget {
  const _Condition({required this.label, required this.chips});

  final String label;
  final List<Widget> chips;

  @override
  Widget build(BuildContext context) {
    // Shown and locked in a view-only browser (issue #4165).
    return ViewOnlyLock(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Spacing.s16,
          Spacing.s4,
          Spacing.s16,
          Spacing.s4,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: Spacing.s4),
            Wrap(spacing: Spacing.s8, runSpacing: Spacing.s4, children: chips),
          ],
        ),
      ),
    );
  }
}
