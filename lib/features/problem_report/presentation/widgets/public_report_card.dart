import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/problem_report/domain/report_text_format.dart';

/// The report as anyone will read it on GitHub.
///
/// The headings are English in every language, as they are there.
class PublicReportCard extends StatelessWidget {
  const PublicReportCard({super.key, required this.report});

  final PublicReport report;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(report.title, style: theme.textTheme.titleMedium),
            for (final (:heading, :text) in report.sections) ...[
              const SizedBox(height: Spacing.s12),
              Text(heading, style: theme.textTheme.labelLarge),
              const SizedBox(height: Spacing.s4),
              Text(text, style: theme.textTheme.bodyMedium),
            ],
            const SizedBox(height: Spacing.s12),
            Text(
              report.footer,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
