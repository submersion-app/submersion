import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/theme/status_colors.dart';
import 'package:submersion/features/problem_report/data/report_relay_client.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Says why a report was not sent and what can be done about it.
class ReportErrorCard extends StatelessWidget {
  const ReportErrorCard({
    super.key,
    required this.error,
    required this.onRetry,
    required this.onOpenGithub,
    this.onSendWithoutLog,
  });

  final RelayException error;
  final VoidCallback onRetry;
  final VoidCallback onOpenGithub;

  /// Null when no debug log was to go along.
  final VoidCallback? onSendWithoutLog;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = StatusColors.of(context).alert;
    final canRetry = switch (error.error) {
      RelayError.notSaved ||
      RelayError.githubUnavailable ||
      RelayError.offline ||
      RelayError.unexpected => true,
      RelayError.invalid ||
      RelayError.rateLimited ||
      RelayError.blocked ||
      RelayError.logRefused ||
      RelayError.textMismatch ||
      RelayError.targetClosed => false,
    };
    final style = TextButton.styleFrom(foregroundColor: colors.onContainer);
    return Semantics(
      liveRegion: true,
      child: Card(
        color: colors.container,
        margin: const EdgeInsets.only(bottom: Spacing.s16),
        child: Padding(
          padding: const EdgeInsets.all(Spacing.s12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.error_outline, color: colors.onContainer),
                  const SizedBox(width: Spacing.s12),
                  Expanded(
                    child: Text(
                      _message(l10n),
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: colors.onContainer,
                      ),
                    ),
                  ),
                ],
              ),
              OverflowBar(
                alignment: MainAxisAlignment.end,
                overflowAlignment: OverflowBarAlignment.end,
                children: [
                  TextButton(
                    style: style,
                    onPressed: onOpenGithub,
                    child: Text(l10n.problemReport_useGithub),
                  ),
                  if (onSendWithoutLog != null &&
                      (canRetry || error.error == RelayError.logRefused))
                    TextButton(
                      style: style,
                      onPressed: onSendWithoutLog,
                      child: Text(l10n.problemReport_logSendWithout),
                    ),
                  if (canRetry)
                    TextButton(
                      style: style,
                      onPressed: onRetry,
                      child: Text(l10n.common_action_retry),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _message(AppLocalizations l10n) => switch (error.error) {
    RelayError.invalid when error.field == 'githubUsername' =>
      l10n.problemReport_errorUsernameUnknown,
    RelayError.invalid => l10n.problemReport_failInvalid,
    RelayError.rateLimited => l10n.problemReport_failRateLimited,
    RelayError.blocked => l10n.problemReport_failBlocked,
    RelayError.textMismatch => l10n.problemReport_failTextMismatch,
    RelayError.logRefused => l10n.problemReport_failLogRefused,
    RelayError.targetClosed => l10n.problemReport_failTargetClosed,
    RelayError.githubUnavailable => l10n.problemReport_failGithub,
    RelayError.notSaved => l10n.problemReport_failNotSaved,
    RelayError.offline => l10n.problemReport_failOffline,
    RelayError.unexpected => l10n.problemReport_failUnexpected,
  };
}
