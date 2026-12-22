import 'package:flutter/material.dart';

import 'package:submersion/l10n/l10n_extension.dart';

/// Offers to fix a computer's past dives with its sidemount stand-in
/// setting (issue #5484): [count] says how many would change. None says so
/// and asks nothing; otherwise Fix runs [apply] and reports what it changed.
/// Answers whether it changed any dive.
Future<bool> offerStandInSweep(
  BuildContext context, {
  required Future<int> Function() count,
  required Future<int> Function() apply,
}) async {
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  final n = await count();
  if (!context.mounted) return false;
  if (n == 0) {
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.diveComputer_standIn_noneToFix)),
    );
    return false;
  }
  final fix = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(l10n.diveComputer_standIn_offerTitle),
      content: Text(l10n.diveComputer_standIn_offerBody(n)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.diveComputer_standIn_notNow),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.diveComputer_standIn_fix),
        ),
      ],
    ),
  );
  if (fix != true) return false;
  final changed = await apply();
  messenger.showSnackBar(
    SnackBar(content: Text(l10n.diveComputer_standIn_fixed(changed))),
  );
  return changed > 0;
}
