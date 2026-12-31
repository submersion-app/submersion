import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_legend_bindings.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_providers.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_session.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/save_chart_view_dialog.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The widest the preset menu grows: the width of the chart options dialog
/// it opens from, so a 40-character name ends in an ellipsis instead of
/// pushing the menu off a phone screen.
const double _menuMaxWidth = 280;

/// The side of the progress mark shown while the preset is being chosen:
/// the height of the row's text, so the row does not grow.
const double _progressExtent = 16;

const _savePick = 'save';
const _managePick = 'manage';
const _presetPickPrefix = 'preset:';

/// The row at the top of the chart options that names the chart preset in
/// effect and opens the preset menu (issue #5504).
///
/// The menu lists the diver's presets in order, Default last, with a check
/// on the one in effect; picking one loads its stored values. On a chart
/// that can write ([ChartPresetSurface.full]) it also offers "Save current
/// view" and "Manage presets". The row is absent where the chart keeps its
/// own lines ([ChartPresetSurface.none]). A view-only browser (issue #4165)
/// picks presets like any other and is not offered the save.
class ChartPresetMenuRow extends ConsumerWidget {
  const ChartPresetMenuRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final surface = ref.watch(chartPresetSurfaceProvider);
    if (surface == ChartPresetSurface.none) return const SizedBox.shrink();

    final l10n = context.l10n;
    final theme = Theme.of(context);
    final legend = ref.watch(profileLegendProvider);
    final named =
        ref.watch(chartPresetsProvider).value ?? const <ChartPreset>[];
    final stored = storedChartPresetValues(
      legend.presetId,
      named,
      ref.watch(defaultChartPresetValuesProvider),
    );
    final defaultName = l10n.settings_chartPresets_defaultName;
    final name = named
        .where((preset) => preset.id == legend.presetId)
        .map((preset) => preset.name)
        .firstWhere((_) => true, orElse: () => defaultName);
    final pending = legend.presetPending;
    // Whether the chart no longer shows what the preset stores.
    final edited =
        !pending && stored != null && legendDiffersFromPreset(legend, stored);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PopupMenuButton<String>(
          key: const ValueKey('chart-preset-row'),
          tooltip: l10n.settings_chartPresets_chart_rowTooltip,
          position: PopupMenuPosition.under,
          constraints: const BoxConstraints(maxWidth: _menuMaxWidth),
          onSelected: (pick) => _onPicked(context, ref, pick),
          itemBuilder: (_) => [
            for (final preset in named)
              _presetItem(preset.id, preset.name, legend.presetId),
            _presetItem(kDefaultChartPresetId, defaultName, legend.presetId),
            if (surface == ChartPresetSurface.full) ...[
              const PopupMenuDivider(),
              if (offersLogbookChanges)
                PopupMenuItem<String>(
                  value: _savePick,
                  // Nothing to save while the chart is masked for the wait.
                  enabled: !pending,
                  child: _ActionLabel(
                    icon: Icons.save_outlined,
                    text: l10n.settings_chartPresets_chart_saveCurrentView,
                  ),
                ),
              PopupMenuItem<String>(
                value: _managePick,
                child: _ActionLabel(
                  icon: Icons.tune,
                  text: l10n.settings_chartPresets_chart_manage,
                ),
              ),
            ],
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Spacing.s16,
              vertical: Spacing.s8,
            ),
            child: Row(
              children: [
                Icon(
                  Icons.layers_outlined,
                  size: Spacing.s20,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: Spacing.s8),
                Expanded(
                  child: Text(
                    pending ? l10n.settings_chartPresets_chart_choosing : name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                if (pending)
                  const SizedBox(
                    width: _progressExtent,
                    height: _progressExtent,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                if (edited)
                  Text(
                    l10n.settings_chartPresets_chart_edited,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                Icon(
                  Icons.arrow_drop_down,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }

  PopupMenuItem<String> _presetItem(String id, String name, String inEffect) =>
      PopupMenuItem<String>(
        value: '$_presetPickPrefix$id',
        child: Row(
          children: [
            SizedBox(
              width: Spacing.s24,
              child: id == inEffect
                  ? const Icon(Icons.check, size: Spacing.s20)
                  : null,
            ),
            const SizedBox(width: Spacing.s8),
            Flexible(
              child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      );

  void _onPicked(BuildContext context, WidgetRef ref, String pick) {
    switch (pick) {
      case _savePick:
        showSaveChartViewDialog(context);
      case _managePick:
        // Capture the router before the pop unmounts this context.
        final router = GoRouter.of(context);
        Navigator.of(context).pop();
        router.push('/settings/chart-presets');
      default:
        ref
            .read(profileLegendProvider.notifier)
            .loadPreset(pick.substring(_presetPickPrefix.length));
    }
  }
}

class _ActionLabel extends StatelessWidget {
  const _ActionLabel({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(
        width: Spacing.s24,
        child: Icon(icon, size: Spacing.s20),
      ),
      const SizedBox(width: Spacing.s8),
      Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis)),
    ],
  );
}
