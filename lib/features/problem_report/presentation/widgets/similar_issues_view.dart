import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/problem_report/data/report_relay_client.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Offers issues that may describe the same problem, before anything is
/// published.
class SimilarIssuesView extends StatelessWidget {
  const SimilarIssuesView({
    super.key,
    required this.issues,
    required this.isUnpublished,
    required this.onOpen,
    required this.onChoose,
  });

  final List<SimilarIssue> issues;

  /// Whether the report is certain not to be public. A send whose answer was
  /// lost leaves that open.
  final bool isUnpublished;
  final ValueChanged<SimilarIssue> onOpen;
  final ValueChanged<SendTarget> onChoose;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(l10n.problemReport_similarTitle, style: text.titleLarge),
        ),
        if (isUnpublished) ...[
          const SizedBox(height: Spacing.s8),
          Text(l10n.problemReport_similarNote, style: text.bodyMedium),
        ],
        const SizedBox(height: Spacing.s16),
        for (final issue in issues)
          Card(
            margin: const EdgeInsets.only(bottom: Spacing.s12),
            child: Padding(
              padding: const EdgeInsets.all(Spacing.s12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '#${issue.number} ${issue.title}',
                    style: text.titleSmall,
                  ),
                  const SizedBox(height: Spacing.s4),
                  OverflowBar(
                    alignment: MainAxisAlignment.end,
                    overflowAlignment: OverflowBarAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => onOpen(issue),
                        child: Text(l10n.problemReport_similarOpen),
                      ),
                      TextButton(
                        onPressed: () => onChoose(TargetComment(issue.number)),
                        child: Text(l10n.problemReport_similarMine),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        FilledButton(
          onPressed: () => onChoose(const TargetNewIssue()),
          child: Text(l10n.problemReport_sendAsNew),
        ),
      ],
    );
  }
}
