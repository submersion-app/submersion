import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/problem_report/data/problem_report_store.dart';
import 'package:submersion/features/problem_report/data/report_relay_client.dart';
import 'package:submersion/features/problem_report/domain/debug_log_snapshot.dart';
import 'package:submersion/features/problem_report/domain/problem_report_draft.dart';
import 'package:submersion/features/problem_report/domain/report_text_format.dart';
import 'package:submersion/features/problem_report/presentation/problem_report_links.dart';
import 'package:submersion/features/problem_report/presentation/problem_report_paths.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_notifier.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_providers.dart';
import 'package:submersion/features/problem_report/presentation/widgets/private_log_card.dart';
import 'package:submersion/features/problem_report/presentation/widgets/public_report_card.dart';
import 'package:submersion/features/problem_report/presentation/widgets/report_consent_box.dart';
import 'package:submersion/features/problem_report/presentation/widgets/report_error_card.dart';
import 'package:submersion/features/problem_report/presentation/widgets/report_page_body.dart';
import 'package:submersion/features/problem_report/presentation/widgets/report_sent_view.dart';
import 'package:submersion/features/problem_report/presentation/widgets/similar_issues_view.dart';
import 'package:submersion/features/settings/presentation/about_links.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/utils/browser_launch.dart';
import 'package:submersion/shared/utils/link_open.dart';

/// Shows what becomes public, asks for agreement and sends. Until the diver
/// has agreed, nothing they wrote leaves the device.
class ProblemReportPreviewPage extends ConsumerStatefulWidget {
  const ProblemReportPreviewPage({super.key, this.launch = openInBrowser});

  /// Opens links; replaced in tests.
  final UrlLaunch launch;

  @override
  ConsumerState<ProblemReportPreviewPage> createState() =>
      _ProblemReportPreviewPageState();
}

class _ProblemReportPreviewPageState
    extends ConsumerState<ProblemReportPreviewPage> {
  /// Belongs to this visit: going back to edit asks again.
  bool _agreed = false;
  bool _agreedToLog = false;
  bool _askToAgree = false;

  /// Whether the debug log is the one of this visit.
  bool _isLogCurrent = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_begin()));
  }

  Future<void> _begin() async {
    if (!mounted) return;
    final state = await ref.read(problemReportNotifierProvider.future);
    if (!mounted) return;
    // A send that is running or has ended is shown as it stands, with the log
    // the diver agreed to. Any other visit reads the log anew, also one that
    // did not come from the form.
    final isIdle = state.phase == SendPhase.idle;
    if (isIdle) ref.invalidate(debugLogSnapshotProvider);
    setState(() => _isLogCurrent = true);
    if (!isIdle) return;
    // Reached by a typed address, past the checks of the form.
    final draft = state.data.draft;
    if (draft == null || validateDraft(draft).isNotEmpty) {
      final isOnTop = ModalRoute.of(context)?.isCurrent ?? true;
      isOnTop && context.canPop()
          ? context.pop()
          : context.go(ProblemReportPaths.form);
    }
  }

  void _send(SendTarget target) =>
      unawaited(ref.read(problemReportNotifierProvider.notifier).send(target));

  void _agreeAndSend({required bool hasLog}) {
    if (_agreed && (_agreedToLog || !hasLog)) {
      return _send(const TargetUndecided());
    }
    setState(() => _askToAgree = true);
  }

  /// For a report whose send with the log failed.
  void _sendWithoutLog() => unawaited(
    ref.read(problemReportNotifierProvider.notifier).sendWithoutLog(),
  );

  void _leaveLogOut(ProblemReportDraft draft) => ref
      .read(problemReportNotifierProvider.notifier)
      .edit(draft.copyWith(includeLog: false));

  void _open(Uri url) =>
      unawaited(openLinkOrOfferCopy(context, url, launch: widget.launch));

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(problemReportNotifierProvider).value;
    final environment = ref.watch(reportEnvironmentProvider).value;
    final l10n = context.l10n;
    final draft = state?.data.draft;
    final log =
        draft != null && draft.wantsLog && ref.watch(isLogOfferedProvider)
        ? _isLogCurrent
              ? ref.watch(debugLogSnapshotProvider)
              : const AsyncLoading<DebugLogSnapshot>()
        : null;
    final hasLog = !(log?.current?.isEmpty ?? true);
    final sending = state?.phase == SendPhase.sending;
    final title = switch (state?.phase) {
      SendPhase.choosing || SendPhase.published => l10n.problemReport_title,
      _ => l10n.problemReport_preview,
    };
    return PopScope(
      // Leaving mid-send would let the diver edit a text that is going out.
      canPop: !sending,
      child: Scaffold(
        appBar: AppBar(title: Text(title)),
        body: switch (state) {
          ProblemReportState(
            phase: SendPhase.published,
            published: final report?,
          ) =>
            ReportPageBody(
              children: [
                ReportSentView(
                  report: report,
                  isEarlierVersion: state.data.draft != null,
                  isLogMissing: state.logNotSent,
                  onOpen: () => _open(report.issueUrl),
                  onDone: () => context.pop(),
                ),
              ],
            ),
          ProblemReportState(phase: SendPhase.sending) => const _Sending(),
          ProblemReportState(phase: SendPhase.choosing) => ReportPageBody(
            children: [
              ..._error(
                state,
                onRetry: () => _send(state.target),
                onSendWithoutLog: hasLog ? _sendWithoutLog : null,
              ),
              SimilarIssuesView(
                issues: state.similar,
                isUnpublished: state.data.draft?.unconfirmed.isEmpty ?? true,
                onOpen: (issue) => _open(issue.url),
                onChoose: _send,
              ),
            ],
          ),
          ProblemReportState(data: ProblemReportData(draft: final draft?))
              when environment != null =>
            ReportPageBody(
              children: [
                ..._error(
                  state,
                  onRetry: () => _agreeAndSend(hasLog: hasLog),
                  onSendWithoutLog: !hasLog
                      ? null
                      // Another visit's error may still be showing.
                      : _agreed
                      ? _sendWithoutLog
                      : () => _leaveLogOut(draft),
                ),
                ..._previewOf(draft, environment, log: log, hasLog: hasLog),
              ],
            ),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ),
    );
  }

  List<Widget> _error(
    ProblemReportState state, {
    required VoidCallback onRetry,
    required VoidCallback? onSendWithoutLog,
  }) => [
    if (state.error case final error?)
      ReportErrorCard(
        error: error,
        onRetry: onRetry,
        onSendWithoutLog: onSendWithoutLog,
        onOpenGithub: () =>
            unawaited(launchReportIssue(context, launch: widget.launch)),
      ),
  ];

  List<Widget> _previewOf(
    ProblemReportDraft draft,
    ReportEnvironment environment, {
    required AsyncValue<DebugLogSnapshot>? log,
    required bool hasLog,
  }) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final note = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return [
      Text(l10n.problemReport_publicTitle, style: theme.textTheme.titleMedium),
      const SizedBox(height: Spacing.s4),
      Text(l10n.problemReport_publicNote, style: note),
      const SizedBox(height: Spacing.s8),
      PublicReportCard(
        report: formatReport(draft, environment, hasLog: hasLog),
      ),
      const SizedBox(height: Spacing.s24),
      if (log != null) ...[
        Text(l10n.problemReport_logTitle, style: theme.textTheme.titleMedium),
        const SizedBox(height: Spacing.s8),
        PrivateLogCard(
          log: log,
          units: ref.watch(unitFormatterProvider),
          onRead: () => unawaited(context.push(ProblemReportPaths.log)),
          onLeaveOut: () => _leaveLogOut(draft),
        ),
        const SizedBox(height: Spacing.s24),
      ],
      Text(l10n.problemReport_privateTitle, style: theme.textTheme.titleMedium),
      const SizedBox(height: Spacing.s4),
      Text(l10n.problemReport_privateNote, style: note),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton(
          onPressed: () => _open(privacyPolicyUrl),
          child: Text(l10n.problemReport_privacyPolicy),
        ),
      ),
      Text(l10n.problemReport_ageNote, style: note),
      const SizedBox(height: Spacing.s8),
      ReportConsentBox(
        text: l10n.problemReport_consent,
        value: _agreed,
        isMissing: _askToAgree,
        onChanged: (agreed) => setState(() => _agreed = agreed),
      ),
      if (hasLog)
        ReportConsentBox(
          text: l10n.problemReport_logConsent,
          value: _agreedToLog,
          isMissing: _askToAgree,
          onChanged: (agreed) => setState(() => _agreedToLog = agreed),
        ),
      const SizedBox(height: Spacing.s8),
      FilledButton(
        // What goes out has to be on screen first.
        onPressed: log?.isLoading ?? false
            ? null
            : () => _agreeAndSend(hasLog: hasLog),
        child: Text(l10n.problemReport_send),
      ),
    ];
  }
}

class _Sending extends StatelessWidget {
  const _Sending();

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const CircularProgressIndicator(),
        const SizedBox(height: Spacing.s16),
        Semantics(
          liveRegion: true,
          child: Text(context.l10n.problemReport_sending),
        ),
      ],
    ),
  );
}
