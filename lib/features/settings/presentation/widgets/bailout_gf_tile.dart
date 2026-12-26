import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/gf_slider_row.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The "GF for bailout" entry of the decompression settings (issue #5924):
/// whether a loop plan's open-circuit bailout is computed at the plan's
/// gradient factors or at a pair of its own, opening [BailoutGfDialog].
class BailoutGfTile extends ConsumerWidget {
  const BailoutGfTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final gf = ref.watch(plannerBailoutGfProvider);

    return ListTile(
      leading: const Icon(Icons.emergency_outlined),
      title: Text(l10n.settings_decompression_bailoutGf_title),
      subtitle: Text(
        gf == null
            ? l10n.settings_decompression_bailoutGf_same
            : l10n.settings_decompression_gfValue(gf.low, gf.high),
      ),
      trailing: const Icon(Icons.edit),
      onTap: () {
        final settings = ref.read(settingsProvider);
        showDialog<void>(
          context: context,
          builder: (_) => BailoutGfDialog(
            initialEnabled: settings.plannerBailoutGfEnabled,
            initialLow: settings.plannerBailoutGfLow,
            initialHigh: settings.plannerBailoutGfHigh,
            onSave: (enabled, low, high) => ref
                .read(settingsProvider.notifier)
                .setPlannerBailoutGradientFactors(
                  enabled: enabled,
                  low: low,
                  high: high,
                ),
          ),
        );
      },
    );
  }
}

/// Picks the bailout's gradient factors: the same as the normal ones, or a
/// pair of its own.
class BailoutGfDialog extends StatefulWidget {
  const BailoutGfDialog({
    super.key,
    required this.initialEnabled,
    required this.initialLow,
    required this.initialHigh,
    required this.onSave,
  });

  final bool initialEnabled;
  final int initialLow;
  final int initialHigh;
  final void Function(bool enabled, int low, int high) onSave;

  @override
  State<BailoutGfDialog> createState() => _BailoutGfDialogState();
}

class _BailoutGfDialogState extends State<BailoutGfDialog> {
  // Keeps the explanation in lines of a readable length on a wide window.
  static const double _maxWidth = 420;

  late bool _enabled = widget.initialEnabled;
  late int _low = widget.initialLow.clamp(GfSliderRow.min, GfSliderRow.max);
  late int _high = widget.initialHigh.clamp(_low, GfSliderRow.max);

  // The low never passes the high, as in GradientFactorDialog.
  void _setLow(int value) => setState(() {
    _low = value;
    if (_high < value) _high = value;
  });

  void _setHigh(int value) => setState(() {
    _high = value;
    if (_low > value) _low = value;
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);

    return AlertDialog(
      title: Text(l10n.settings_decompression_bailoutGf_title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _maxWidth),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.settings_decompression_bailoutGf_info,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: Spacing.s8),
              RadioGroup<bool>(
                groupValue: _enabled,
                onChanged: (value) =>
                    setState(() => _enabled = value ?? _enabled),
                child: Column(
                  children: [
                    RadioListTile<bool>(
                      contentPadding: EdgeInsets.zero,
                      value: false,
                      title: Text(l10n.settings_decompression_bailoutGf_same),
                    ),
                    RadioListTile<bool>(
                      contentPadding: EdgeInsets.zero,
                      value: true,
                      title: Text(l10n.settings_decompression_bailoutGf_own),
                      subtitle: _enabled
                          ? Text(
                              l10n.settings_decompression_gfValue(_low, _high),
                            )
                          : null,
                    ),
                  ],
                ),
              ),
              if (_enabled) ...[
                const SizedBox(height: Spacing.s8),
                GfSliderRow(
                  label: l10n.settings_decompression_dialog_gfLow,
                  value: _low,
                  onChanged: _setLow,
                ),
                GfSliderRow(
                  label: l10n.settings_decompression_dialog_gfHigh,
                  value: _high,
                  onChanged: _setHigh,
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.settings_decompression_dialog_cancel),
        ),
        FilledButton(
          onPressed: () {
            widget.onSave(_enabled, _low, _high);
            Navigator.of(context).pop();
          },
          child: Text(l10n.settings_decompression_dialog_save),
        ),
      ],
    );
  }
}
