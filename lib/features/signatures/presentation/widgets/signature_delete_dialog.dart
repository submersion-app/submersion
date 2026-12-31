import 'package:flutter/material.dart';

import 'package:submersion/l10n/l10n_extension.dart';

/// Asks whether to delete [signerName]'s signature, and calls [onDelete] on
/// a yes.
Future<void> confirmDeleteSignature(
  BuildContext context, {
  required String signerName,
  required VoidCallback onDelete,
}) {
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(context.l10n.signatures_deleteDialog_title),
      content: Text(context.l10n.signatures_deleteDialog_message(signerName)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.common_action_cancel),
        ),
        FilledButton(
          onPressed: () {
            Navigator.of(context).pop();
            onDelete();
          },
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
          child: Text(context.l10n.common_action_delete),
        ),
      ],
    ),
  );
}
