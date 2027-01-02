import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';

/// A button of a [DownloadCutoffPrompt].
typedef DownloadCutoffAction = ({String label, VoidCallback onPressed});

/// Asks before a download whether to fetch every dive on the computer or only
/// the more recent ones, with the date in a row that opens the date picker.
class DownloadCutoffPrompt extends StatelessWidget {
  const DownloadCutoffPrompt({
    super.key,
    required this.title,
    required this.body,
    required this.dateText,
    required this.onPickDate,
    required this.primary,
    required this.secondary,
  });

  final String title;
  final String body;
  final String dateText;
  final VoidCallback onPickDate;
  final DownloadCutoffAction primary;
  final DownloadCutoffAction secondary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Spacing.s24),
        child: Column(
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(Spacing.s16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title, style: theme.textTheme.titleMedium),
                    const SizedBox(height: Spacing.s8),
                    Text(body, style: theme.textTheme.bodyMedium),
                    const SizedBox(height: Spacing.s8),
                    ListTile(
                      key: const Key('cutoff-date-row'),
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.calendar_today),
                      title: Text(dateText),
                      onTap: onPickDate,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: Spacing.s24),
            FilledButton(
              onPressed: primary.onPressed,
              child: Text(primary.label),
            ),
            const SizedBox(height: Spacing.s8),
            OutlinedButton(
              onPressed: secondary.onPressed,
              child: Text(secondary.label),
            ),
          ],
        ),
      ),
    );
  }
}
