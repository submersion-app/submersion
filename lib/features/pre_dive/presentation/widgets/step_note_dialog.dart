import 'package:flutter/material.dart';

import 'package:submersion/features/pre_dive/domain/entities/pre_dive_session.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Free-text note entry, used for Add note and for Flag.
class StepNoteDialog extends StatefulWidget {
  final PreDiveSessionItem item;

  const StepNoteDialog({super.key, required this.item});

  @override
  State<StepNoteDialog> createState() => _StepNoteDialogState();
}

class _StepNoteDialogState extends State<StepNoteDialog> {
  late final TextEditingController _noteController;

  @override
  void initState() {
    super.initState();
    _noteController = TextEditingController(text: widget.item.note);
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(widget.item.title),
      content: TextField(
        controller: _noteController,
        autofocus: true,
        decoration: InputDecoration(labelText: l10n.preDive_runner_addNote),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.common_action_cancel),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(context).pop(_noteController.text.trim()),
          child: Text(l10n.common_action_ok),
        ),
      ],
    );
  }
}
