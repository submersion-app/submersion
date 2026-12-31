import 'package:flutter/material.dart';

import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_switch.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_labels.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/label_with_control.dart';
import 'package:submersion/shared/widgets/view_only_lock.dart';

/// The key of [s]'s switch in the preset editor.
Key chartPresetSwitchKey(ChartPresetSwitch s) =>
    ValueKey('chart-preset-switch-${s.name}');

/// Every switch a chart preset holds, group by group, then its right axis
/// metric (issue #5504). Built from [ChartPresetSwitch.values], so the
/// editor of Default and of a named preset always list the same switches in
/// the same order. In a view-only browser each row is shown and locked
/// (issue #4165).
class ChartPresetSwitchGroups extends StatelessWidget {
  const ChartPresetSwitchGroups({
    super.key,
    required this.values,
    required this.onSwitchChanged,
    required this.onRightAxisChanged,
  });

  final ChartPresetValues values;
  final void Function(ChartPresetSwitch s, bool on) onSwitchChanged;
  final ValueChanged<ProfileRightAxisMetric> onRightAxisChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final group in ChartPresetGroup.values) ...[
          ChartPresetSectionHeader(chartPresetGroupTitle(l10n, group)),
          for (final s in ChartPresetSwitch.values)
            if (s.group == group)
              ViewOnlyLock(
                child: SwitchListTile(
                  key: chartPresetSwitchKey(s),
                  title: Text(s.label(l10n)),
                  subtitle: switch (s.subtitle(l10n)) {
                    final text? => Text(text),
                    null => null,
                  },
                  value: values[s],
                  onChanged: (on) => onSwitchChanged(s, on),
                ),
              ),
          if (group == ChartPresetGroup.markers)
            ViewOnlyLock(
              child: ListTile(
                title: LabelWithControl(
                  label: Text(l10n.settings_appearance_rightYAxisMetric),
                  control: DropdownButton<ProfileRightAxisMetric>(
                    key: const ValueKey('chart-preset-right-axis'),
                    value: values.rightAxisMetric,
                    underline: const SizedBox(),
                    onChanged: (metric) {
                      if (metric != null) onRightAxisChanged(metric);
                    },
                    items: [
                      for (final metric in ProfileRightAxisMetric.values)
                        DropdownMenuItem(
                          value: metric,
                          child: Text(
                            profileRightAxisMetricLabel(l10n, metric),
                          ),
                        ),
                    ],
                  ),
                ),
                subtitle: Text(
                  l10n.settings_appearance_rightYAxisMetric_subtitle,
                ),
              ),
            ),
        ],
      ],
    );
  }
}

/// A group heading in the preset editor.
class ChartPresetSectionHeader extends StatelessWidget {
  const ChartPresetSectionHeader(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s16,
        Spacing.s16,
        Spacing.s16,
        Spacing.s8,
      ),
      child: Text(
        title,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}
