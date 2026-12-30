import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/problem_report/domain/problem_report_draft.dart';
import 'package:submersion/features/problem_report/domain/sent_report.dart';
import 'package:submersion/features/problem_report/presentation/problem_report_links.dart';
import 'package:submersion/features/problem_report/presentation/problem_report_paths.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_notifier.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/utils/browser_launch.dart';
import 'package:submersion/shared/utils/link_open.dart';

/// The reports sent from this device and where they stand, with those whose
/// answer never came on top.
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

  Future<void> _remove(String reportId, {required String warning}) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: Text(l10n.problemReport_removeTitle),
        content: Text(warning),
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
    await _delete(reportId);
  }

  Future<void> _delete(String reportId) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final result = await ref
        .read(problemReportNotifierProvider.notifier)
        .remove(reportId);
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
            if (mounted) unawaited(_delete(reportId));
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = ref.watch(problemReportNotifierProvider).value;
    final sent = state?.data.sent ?? const [];
    final unanswered = state?.unanswered ?? const [];
    final units = ref.watch(unitFormatterProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.problemReport_myReports)),
      body: switch (state) {
        null => const Center(child: CircularProgressIndicator()),
        // One on its way is listed once its answer is in.
        ProblemReportState(phase: SendPhase.sending)
            when sent.isEmpty && unanswered.isEmpty =>
          const Center(child: CircularProgressIndicator()),
        _ when sent.isEmpty && unanswered.isEmpty => Center(
          child: Padding(
            padding: const EdgeInsets.all(Spacing.s24),
            child: Text(
              l10n.problemReport_myReportsEmpty,
              textAlign: TextAlign.center,
            ),
          ),
        ),
        ProblemReportState(:final data) => Column(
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
                itemCount: unanswered.length + sent.length,
                itemBuilder: (context, index) => index < unanswered.length
                    ? _unansweredTile(
                        unanswered[index],
                        isDraft:
                            unanswered[index].reportId == data.draft?.reportId,
                      )
                    : _sentTile(sent[index - unanswered.length], units),
              ),
            ),
          ],
        ),
      },
    );
  }

  /// Has no link: nobody knows yet whether there is an issue. One that is
  /// still a draft leads to the form, which can send it again or discard it.
  Widget _unansweredTile(UnsettledReport report, {required bool isDraft}) {
    void openForm() => unawaited(context.push(ProblemReportPaths.form));
    return ListTile(
      title: _title(report.title),
      subtitle: const _UnconfirmedNote(),
      trailing: isDraft
          ? IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: context.l10n.common_action_edit,
              onPressed: openForm,
            )
          : _removeButton(
              report.reportId,
              warning: _warning(
                context.l10n.problemReport_removeUnconfirmedBody(
                  privacyContactEmail,
                ),
                hasLog: report.sends.any((send) => send.hasLog),
              ),
            ),
      onTap: isDraft ? openForm : null,
    );
  }

  Widget _sentTile(SentReport report, UnitFormatter units) => ListTile(
    title: _title(report.title),
    subtitle: _ReportFacts(
      report: report,
      date: units.formatDate(report.sentAt.toLocal()),
    ),
    trailing: _removeButton(
      report.reportId,
      warning: _warning(
        context.l10n.problemReport_removeBody(privacyContactEmail),
        hasLog: report.isLogStored(DateTime.now()),
      ),
    ),
    onTap: () =>
        openLinkOrOfferCopy(context, report.issueUrl, launch: widget.launch),
  );

  String _warning(String text, {required bool hasLog}) =>
      hasLog ? '$text\n\n${context.l10n.problemReport_removeLogNote}' : text;

  Widget _title(String title) =>
      Text(title, maxLines: 2, overflow: TextOverflow.ellipsis);

  Widget _removeButton(String reportId, {required String warning}) =>
      IconButton(
        icon: const Icon(Icons.delete_outline),
        tooltip: context.l10n.common_action_remove,
        onPressed: () => _remove(reportId, warning: warning),
      );
}

/// Says that a report may or may not be public.
class _UnconfirmedNote extends StatelessWidget {
  const _UnconfirmedNote();

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(
        Icons.help_outline,
        size: 16,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      const SizedBox(width: Spacing.s4),
      Expanded(child: Text(context.l10n.problemReport_stateUnconfirmed)),
    ],
  );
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
        if (report.isLogStored(DateTime.now()))
          Text(l10n.problemReport_logSentPrivately),
      ],
    );
  }
}
