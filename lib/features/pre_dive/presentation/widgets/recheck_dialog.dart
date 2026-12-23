import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/elapsed_duration_format.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_session.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Asks whether [step], the last one ticked, was really done after a pause of
/// [elapsed] (issue #6075). True for "Yes, it's done", false for "No, take me
/// back". Neither the barrier nor the back button closes it, so null means the
/// dialog was torn down with its navigator: no answer, nothing to record.
Future<bool?> showRecheckDialog(
  BuildContext context, {
  required PreDiveSessionItem step,
  required Duration elapsed,
}) => showDialog<bool>(
  context: context,
  barrierDismissible: false,
  builder: (context) => _RecheckDialog(step: step, elapsed: elapsed),
);

class _RecheckDialog extends StatelessWidget {
  const _RecheckDialog({required this.step, required this.elapsed});

  final PreDiveSessionItem step;
  final Duration elapsed;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return PopScope(
      canPop: false,
      child: AlertDialog(
        scrollable: true,
        title: Text(l10n.preDive_recheck_title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.preDive_recheck_body(formatElapsed(l10n, elapsed))),
            const SizedBox(height: Spacing.s12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(Spacing.s12),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(Radii.r8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(step.title, style: theme.textTheme.titleMedium),
                  if (step.notes.isNotEmpty)
                    Text(step.notes, style: theme.textTheme.bodyMedium),
                ],
              ),
            ),
            const SizedBox(height: Spacing.s12),
            Text(l10n.preDive_recheck_question),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.preDive_recheck_no),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.preDive_recheck_yes),
          ),
        ],
      ),
    );
  }
}
