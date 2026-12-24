import 'package:flutter/material.dart';

import 'package:submersion/features/pre_dive/domain/entities/pre_dive_session.dart';
import 'package:submersion/features/pre_dive/presentation/helpers/reading_range_text.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Makes the diver decide about a reading outside its range. True for "Keep
/// and flag"; false for "Fix it" or a dismissal, which goes back to the entry.
Future<bool> showOutOfRangeDialog(
  BuildContext context, {
  required PreDiveSessionItem probe,
}) async {
  final keep = await showDialog<bool>(
    context: context,
    builder: (context) {
      final l10n = context.l10n;
      return AlertDialog(
        scrollable: true,
        icon: Icon(
          Icons.warning_amber_rounded,
          color: Theme.of(context).colorScheme.error,
        ),
        title: Text(l10n.preDive_outOfRange_title),
        content: Text(outOfRangeMessage(l10n, probe)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.preDive_outOfRange_keep),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.preDive_outOfRange_fix),
          ),
        ],
      );
    },
  );
  return keep ?? false;
}
