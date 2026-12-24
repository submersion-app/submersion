import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_legend_bindings.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_providers.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_settings_bindings.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// "Save current view" (issue #5504): saves what the chart shows as a new
/// preset, or over an existing one, and makes it the preset in effect.
///
/// The whole chart is saved, including the switches the chart options hide
/// because the dive on screen has no data for them, so saving from a
/// recreational dive does not switch off a trimix preset's helium lines.
/// Nothing on the chart is reset by the save.
Future<void> showSaveChartViewDialog(BuildContext context) {
  // The dialog builds above any ProviderScope around the chart; it saves
  // the chart state the chart shows, scoped or not.
  final container = ProviderScope.containerOf(context, listen: false);
  return showDialog<void>(
    context: context,
    builder: (_) => UncontrolledProviderScope(
      container: container,
      child: const _SaveChartViewDialog(),
    ),
  );
}

class _SaveChartViewDialog extends ConsumerStatefulWidget {
  const _SaveChartViewDialog();

  @override
  ConsumerState<_SaveChartViewDialog> createState() =>
      _SaveChartViewDialogState();
}

class _SaveChartViewDialogState extends ConsumerState<_SaveChartViewDialog> {
  final _name = TextEditingController();
  var _replace = false;
  var _nameRefused = false;
  var _saving = false;

  /// The preset to replace: the one in effect until the diver picks another.
  late String _targetId = ref.read(profileLegendProvider).presetId;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save(List<ChartPreset> named) async {
    final legend = ref.read(profileLegendProvider.notifier);
    final values = chartPresetValuesOfLegend(
      ref.read(profileLegendProvider),
      fallbackAxis: ref.read(settingsProvider).defaultRightAxisMetric,
    );
    final repository = ref.read(chartPresetRepositoryProvider);
    final target = named.where((preset) => preset.id == _targetId).firstOrNull;
    final String savedId;
    if (!_replace) {
      final name = validChartPresetName(_name.text);
      if (name == null) {
        setState(() => _nameRefused = true);
        return;
      }
      setState(() => _saving = true);
      final diverId = await ref.read(validatedCurrentDiverIdProvider.future);
      if (diverId == null) {
        if (mounted) Navigator.of(context).pop();
        return;
      }
      final created = await repository.create(
        diverId: diverId,
        name: name,
        values: values,
      );
      savedId = created.id;
    } else if (target == null) {
      // Default, which is the diver's settings: one write for all of it.
      setState(() => _saving = true);
      await ref
          .read(settingsProvider.notifier)
          .updateChartDefaults(
            (settings) => settingsWithChartPresetValues(settings, values),
          );
      savedId = kDefaultChartPresetId;
    } else {
      setState(() => _saving = true);
      // The target keeps its name, its rule and any keys a newer version
      // wrote into its config.
      await repository.updateConfig(
        target.id,
        values,
        target.rule,
        raw: target.rawConfig,
      );
      savedId = target.id;
    }
    // The list holds the saved preset before the chart state names it.
    ref.invalidate(chartPresetsProvider);
    await ref.read(chartPresetsProvider.future);
    legend.markSavedAs(savedId);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final named =
        ref.watch(chartPresetsProvider).value ?? const <ChartPreset>[];
    final targetId = named.any((preset) => preset.id == _targetId)
        ? _targetId
        : kDefaultChartPresetId;
    return AlertDialog(
      title: Text(l10n.settings_chartPresets_chart_saveCurrentView),
      contentPadding: const EdgeInsets.fromLTRB(
        Spacing.s8,
        Spacing.s16,
        Spacing.s8,
        0,
      ),
      content: SingleChildScrollView(
        child: RadioGroup<bool>(
          groupValue: _replace,
          onChanged: (replace) => setState(() => _replace = replace ?? false),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              RadioListTile<bool>(
                value: false,
                title: Text(l10n.settings_chartPresets_chart_saveAsNew),
              ),
              if (!_replace)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
                  child: TextField(
                    controller: _name,
                    autofocus: true,
                    textCapitalization: TextCapitalization.sentences,
                    inputFormatters: [
                      LengthLimitingTextInputFormatter(
                        kChartPresetNameMaxLength,
                      ),
                    ],
                    decoration: InputDecoration(
                      labelText: l10n.settings_chartPresets_nameLabel,
                      errorText: _nameRefused
                          ? l10n.settings_chartPresets_nameRequired
                          : null,
                    ),
                    onChanged: (_) {
                      if (_nameRefused) setState(() => _nameRefused = false);
                    },
                    onSubmitted: (_) => _save(named),
                  ),
                ),
              RadioListTile<bool>(
                value: true,
                title: Text(l10n.settings_chartPresets_chart_saveReplace),
              ),
              if (_replace)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
                  child: DropdownButton<String>(
                    isExpanded: true,
                    value: targetId,
                    onChanged: (id) {
                      if (id != null) setState(() => _targetId = id);
                    },
                    items: [
                      for (final preset in named)
                        DropdownMenuItem(
                          value: preset.id,
                          child: Text(
                            preset.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      DropdownMenuItem(
                        value: kDefaultChartPresetId,
                        child: Text(l10n.settings_chartPresets_defaultName),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.common_action_cancel),
        ),
        FilledButton(
          onPressed: _saving ? null : () => _save(named),
          child: Text(l10n.common_action_save),
        ),
      ],
    );
  }
}
