import 'package:flutter/material.dart';

import 'package:submersion/core/utils/byte_format.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Asks before removing [count] offline copies of [bytes] from this device
/// (issue #5443). True when the diver confirms.
///
/// The body says the copies stay in [store], so it is plain nothing is lost:
/// only this device's copy goes.
Future<bool> confirmRemoveOfflineCopies(
  BuildContext context, {
  required String title,
  required int count,
  required int bytes,
  required String store,
}) async {
  final l10n = context.l10n;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(
        l10n.settings_offline_removeBody(count, formatBytes(bytes), store),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.common_action_cancel),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.settings_offline_removeAction),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}
