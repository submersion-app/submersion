import 'package:flutter/material.dart';

import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Asks for a new buddy group's name (issue #5814). The trimmed name, or
/// null when cancelled or left blank. The dialog owns its text controller,
/// so it outlives the route's closing animation.
Future<String?> showBuddyGroupNameDialog(BuildContext context) async {
  final name = await showDialog<String>(
    context: context,
    builder: (_) => const _BuddyGroupNameDialog(),
  );
  final trimmed = name?.trim() ?? '';
  return trimmed.isEmpty ? null : trimmed;
}

class _BuddyGroupNameDialog extends StatefulWidget {
  const _BuddyGroupNameDialog();

  @override
  State<_BuddyGroupNameDialog> createState() => _BuddyGroupNameDialogState();
}

class _BuddyGroupNameDialogState extends State<_BuddyGroupNameDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.buddies_groups_new),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: buddyGroupNameMaxLength,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(labelText: l10n.buddies_groups_name),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.common_action_cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(l10n.common_action_save),
        ),
      ],
    );
  }
}
