import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Asks for a chart preset's name. Returns it trimmed, or null when the
/// diver cancels; an empty name is refused in the dialog.
Future<String?> showChartPresetNameDialog(
  BuildContext context, {
  required String title,
  required String confirmLabel,
  String initialValue = '',
}) => showDialog<String>(
  context: context,
  builder: (context) => _ChartPresetNameDialog(
    title: title,
    confirmLabel: confirmLabel,
    initialValue: initialValue,
  ),
);

class _ChartPresetNameDialog extends StatefulWidget {
  const _ChartPresetNameDialog({
    required this.title,
    required this.confirmLabel,
    required this.initialValue,
  });

  final String title;
  final String confirmLabel;
  final String initialValue;

  @override
  State<_ChartPresetNameDialog> createState() => _ChartPresetNameDialogState();
}

class _ChartPresetNameDialogState extends State<_ChartPresetNameDialog> {
  late final _controller = TextEditingController(text: widget.initialValue);
  var _refused = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = validChartPresetName(_controller.text);
    if (name == null) {
      setState(() => _refused = true);
      return;
    }
    Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        inputFormatters: [
          LengthLimitingTextInputFormatter(kChartPresetNameMaxLength),
        ],
        decoration: InputDecoration(
          labelText: l10n.settings_chartPresets_nameLabel,
          errorText: _refused ? l10n.settings_chartPresets_nameRequired : null,
        ),
        onChanged: (_) {
          if (_refused) setState(() => _refused = false);
        },
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.common_action_cancel),
        ),
        FilledButton(onPressed: _submit, child: Text(widget.confirmLabel)),
      ],
    );
  }
}
