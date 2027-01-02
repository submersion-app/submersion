import 'package:flutter/material.dart';

import 'package:submersion/l10n/l10n_extension.dart';

/// Terminal view for a download that found no dives the log does not
/// already hold, or none since the date a re-import was limited to.
class DcNoNewDivesView extends StatelessWidget {
  const DcNoNewDivesView({super.key, required this.onDone, this.fromDate});

  final VoidCallback onDone;

  /// The formatted date of a re-import limited to one (issue #6420), whose
  /// empty result does not mean the log holds every dive.
  final String? fromDate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = context.l10n;
    final fromDate = this.fromDate;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colorScheme.primaryContainer,
              ),
              child: Icon(
                Icons.check_circle_outline,
                size: 64,
                color: colorScheme.primary,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              fromDate == null
                  ? l10n.importWizard_dc_noNewDives
                  : l10n.importWizard_dc_noDivesFromDate(fromDate),
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              fromDate == null
                  ? l10n.importWizard_dc_noNewDivesBody
                  : l10n.importWizard_dc_noDivesFromDateBody,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 32),
            FilledButton(
              onPressed: onDone,
              child: Text(l10n.universalImport_action_done),
            ),
          ],
        ),
      ),
    );
  }
}
