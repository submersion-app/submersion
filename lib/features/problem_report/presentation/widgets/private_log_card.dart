import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/byte_format.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/problem_report/domain/debug_log_snapshot.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Tells what the debug log for the maintainers holds, or why none is sent.
class PrivateLogCard extends StatelessWidget {
  const PrivateLogCard({
    super.key,
    required this.log,
    required this.units,
    required this.onRead,
    required this.onLeaveOut,
  });

  final AsyncValue<DebugLogSnapshot> log;
  final UnitFormatter units;
  final VoidCallback onRead;
  final VoidCallback onLeaveOut;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final note = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final snapshot = log.current;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (log.isLoading)
              Row(
                children: [
                  const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: Spacing.s12),
                  Expanded(child: Text(l10n.problemReport_logPreparing)),
                ],
              )
            else if (snapshot == null)
              _Missing(text: l10n.problemReport_logFailed)
            else if (snapshot.isEmpty)
              _Missing(text: l10n.problemReport_logEmpty)
            else ...[
              Text(l10n.problemReport_logNote, style: note),
              const SizedBox(height: Spacing.s12),
              Text(_facts(l10n, snapshot), style: theme.textTheme.bodyMedium),
              const SizedBox(height: Spacing.s12),
              Text(l10n.problemReport_logCheck, style: note),
              const SizedBox(height: Spacing.s8),
              OverflowBar(
                alignment: MainAxisAlignment.end,
                overflowAlignment: OverflowBarAlignment.end,
                spacing: Spacing.s8,
                children: [
                  TextButton(
                    onPressed: onLeaveOut,
                    child: Text(l10n.problemReport_logSendWithout),
                  ),
                  OutlinedButton(
                    onPressed: onRead,
                    child: Text(l10n.problemReport_logRead),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _facts(AppLocalizations l10n, DebugLogSnapshot snapshot) {
    String format(DateTime time) => units.formatDateTime(time, l10n: l10n);
    final (first, last) = (snapshot.first, snapshot.last);
    return [
      l10n.problemReport_logLines(snapshot.lineCount),
      formatBytes(snapshot.bytes),
      if (first != null && last != null)
        format(first) == format(last)
            ? format(first)
            : l10n.problemReport_logSpan(format(first), format(last)),
    ].join('\n');
  }
}

class _Missing extends StatelessWidget {
  const _Missing({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(
        Icons.info_outline,
        size: 20,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      const SizedBox(width: Spacing.s12),
      Expanded(child: Text(text)),
    ],
  );
}
