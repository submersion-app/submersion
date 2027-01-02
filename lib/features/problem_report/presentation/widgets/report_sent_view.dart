import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/theme/status_colors.dart';
import 'package:submersion/features/problem_report/domain/sent_report.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Confirms a published report and links to it.
class ReportSentView extends StatelessWidget {
  const ReportSentView({
    super.key,
    required this.report,
    required this.isEarlierVersion,
    required this.isLogMissing,
    required this.onOpen,
    required this.onDone,
  });

  final SentReport report;

  /// Whether the diver has changed the text since [report] went out. The new
  /// text was not sent and is still a draft.
  final bool isEarlierVersion;

  /// Whether the debug log was to go along, but [report] had arrived without.
  final bool isLogMissing;
  final VoidCallback onOpen;
  final VoidCallback onDone;

  void _copy(BuildContext context) {
    Clipboard.setData(ClipboardData(text: report.issueUrl.toString()));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.l10n.problemReport_linkCopied)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: Spacing.s24),
        Icon(
          Icons.check_circle_outline,
          size: 48,
          color: StatusColors.of(context).ok.accent,
        ),
        const SizedBox(height: Spacing.s16),
        Semantics(
          liveRegion: true,
          child: Text(
            isEarlierVersion
                ? l10n.problemReport_earlierTitle
                : l10n.problemReport_sentTitle,
            textAlign: TextAlign.center,
            style: text.titleLarge,
          ),
        ),
        const SizedBox(height: Spacing.s8),
        Text(
          isEarlierVersion
              ? l10n.problemReport_earlierNote(report.issueNumber)
              : report.isComment
              ? l10n.problemReport_sentComment(report.issueNumber)
              : l10n.problemReport_sentNew(report.issueNumber),
          textAlign: TextAlign.center,
          style: text.bodyMedium,
        ),
        if (report.hasLog || isLogMissing) ...[
          const SizedBox(height: Spacing.s8),
          Text(
            report.hasLog
                ? l10n.problemReport_logSent
                : l10n.problemReport_logNotSent,
            textAlign: TextAlign.center,
            style: text.bodyMedium,
          ),
        ],
        const SizedBox(height: Spacing.s24),
        OutlinedButton.icon(
          icon: const Icon(Icons.open_in_new),
          label: Text(l10n.problemReport_openOnGithub),
          onPressed: onOpen,
        ),
        const SizedBox(height: Spacing.s8),
        OutlinedButton.icon(
          icon: const Icon(Icons.copy),
          label: Text(l10n.common_action_copyLink),
          onPressed: () => _copy(context),
        ),
        const SizedBox(height: Spacing.s8),
        FilledButton(onPressed: onDone, child: Text(l10n.problemReport_done)),
      ],
    );
  }
}
