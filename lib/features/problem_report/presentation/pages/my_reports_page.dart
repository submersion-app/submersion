import 'dart:async';

import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/problem_report/domain/sent_report.dart';
import 'package:submersion/features/problem_report/presentation/problem_report_links.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_notifier.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/utils/browser_launch.dart';
import 'package:submersion/shared/utils/link_open.dart';

/// The reports sent from this device and where they stand.
class MyReportsPage extends ConsumerStatefulWidget {
  const MyReportsPage({super.key, this.launch = openInBrowser});

  /// Opens links; replaced in tests.
  final UrlLaunch launch;

  @override
  ConsumerState<MyReportsPage> createState() => _MyReportsPageState();
}

class _MyReportsPageState extends ConsumerState<MyReportsPage> {
  bool _stale = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_refresh()));
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    await ref.read(problemReportNotifierProvider.future);
    if (!mounted) return;
    final current = await ref
        .read(problemReportNotifierProvider.notifier)
        .refreshStatuses();
    if (mounted) setState(() => _stale = !current);
  }

  Future<void> _remove(SentReport report) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: Text(l10n.problemReport_removeTitle),
        content: Text(l10n.problemReport_removeBody(privacyContactEmail)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.common_action_cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.common_action_remove),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _delete(report);
  }

  Future<void> _delete(SentReport report) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final result = await ref
        .read(problemReportNotifierProvider.notifier)
        .remove(report.reportId);
    if (result == RemoveResult.removed || !mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          result == RemoveResult.notSaved
              ? l10n.problemReport_deletionNotSaved
              : l10n.problemReport_removeFailed,
        ),
        persist: false,
        action: SnackBarAction(
          label: l10n.common_action_retry,
          onPressed: () {
            if (mounted) unawaited(_delete(report));
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final sent = ref.watch(problemReportNotifierProvider).value?.data.sent;
    final units = ref.watch(unitFormatterProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.problemReport_myReports)),
      body: switch (sent) {
        null => const Center(child: CircularProgressIndicator()),
        [] => Center(
          child: Padding(
            padding: const EdgeInsets.all(Spacing.s24),
            child: Text(
              l10n.problemReport_myReportsEmpty,
              textAlign: TextAlign.center,
            ),
          ),
        ),
        _ => Column(
          children: [
            if (_stale)
              Padding(
                padding: const EdgeInsets.all(Spacing.s16),
                child: Row(
                  children: [
                    const Icon(Icons.cloud_off_outlined),
                    const SizedBox(width: Spacing.s12),
                    Expanded(child: Text(l10n.problemReport_statusStale)),
                  ],
                ),
              ),
            Expanded(
              child: ListView.builder(
                itemCount: sent.length,
                itemBuilder: (context, index) {
                  final report = sent[index];
                  return ListTile(
                    title: Text(
                      report.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: _ReportFacts(
                      report: report,
                      date: units.formatDate(report.sentAt.toLocal()),
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      tooltip: l10n.common_action_remove,
                      onPressed: () => _remove(report),
                    ),
                    onTap: () => openLinkOrOfferCopy(
                      context,
                      report.issueUrl,
                      launch: widget.launch,
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      },
    );
  }
}

/// The state as an icon and a word, then the issue number and the date.
class _ReportFacts extends StatelessWidget {
  const _ReportFacts({required this.report, required this.date});

  final SentReport report;
  final String date;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final (icon, label, color) = switch (report.state) {
      SentReportState.open => (
        Icons.adjust,
        l10n.problemReport_stateOpen,
        scheme.primary,
      ),
      SentReportState.closed => (
        Icons.check_circle_outline,
        l10n.problemReport_stateClosed,
        scheme.onSurfaceVariant,
      ),
    };
    return Wrap(
      spacing: Spacing.s12,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: Spacing.s4),
            Text(label),
          ],
        ),
        Text('#${report.issueNumber}'),
        Text(date),
      ],
    );
  }
}
