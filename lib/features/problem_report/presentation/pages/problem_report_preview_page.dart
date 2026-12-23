import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/problem_report/data/problem_report_store.dart';
import 'package:submersion/features/problem_report/data/report_relay_client.dart';
import 'package:submersion/features/problem_report/domain/problem_report_draft.dart';
import 'package:submersion/features/problem_report/domain/report_text_format.dart';
import 'package:submersion/features/problem_report/presentation/problem_report_links.dart';
import 'package:submersion/features/problem_report/presentation/problem_report_paths.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_notifier.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_providers.dart';
import 'package:submersion/features/problem_report/presentation/widgets/public_report_card.dart';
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
  bool _askToAgree = false;
  SendTarget _target = const TargetUndecided();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_begin()));
  }

  Future<void> _begin() async {
    if (!mounted) return;
    final state = await ref.read(problemReportNotifierProvider.future);
    // A send that is running or has ended is shown as it stands.
    if (!mounted || state.phase != SendPhase.idle) return;
    // Reached by a typed address, past the checks of the form.
    final draft = state.data.draft;
    if (draft == null || validateDraft(draft).isNotEmpty) {
      context.canPop() ? context.pop() : context.go(ProblemReportPaths.form);
    }
  }

  void _send(SendTarget target) {
    _target = target;
    unawaited(ref.read(problemReportNotifierProvider.notifier).send(target));
  }

  void _agreeAndSend() {
    if (_agreed) return _send(const TargetUndecided());
    setState(() => _askToAgree = true);
  }

  void _open(Uri url) =>
      unawaited(openLinkOrOfferCopy(context, url, launch: widget.launch));

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(problemReportNotifierProvider).value;
    final environment = ref.watch(reportEnvironmentProvider).value;
    final l10n = context.l10n;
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
                  onOpen: () => _open(report.issueUrl),
                  onDone: () => context.pop(),
                ),
              ],
            ),
          ProblemReportState(phase: SendPhase.sending) => const _Sending(),
          ProblemReportState(phase: SendPhase.choosing) => ReportPageBody(
            children: [
              ..._error(state, onRetry: () => _send(_target)),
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
                ..._error(state, onRetry: _agreeAndSend),
                ..._previewOf(draft, environment),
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
  }) => [
    if (state.error case final error?)
      ReportErrorCard(
        error: error,
        onRetry: onRetry,
        onOpenGithub: () =>
            unawaited(launchReportIssue(context, launch: widget.launch)),
      ),
  ];

  List<Widget> _previewOf(
    ProblemReportDraft draft,
    ReportEnvironment environment,
  ) {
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
      PublicReportCard(report: formatReport(draft, environment)),
      const SizedBox(height: Spacing.s24),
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
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: _agreed,
        title: Text(l10n.problemReport_consent),
        subtitle: _askToAgree && !_agreed
            ? Semantics(
                liveRegion: true,
                child: Text(
                  l10n.problemReport_consentNeeded,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              )
            : null,
        onChanged: (agreed) => setState(() => _agreed = agreed ?? false),
      ),
      const SizedBox(height: Spacing.s8),
      FilledButton(
        onPressed: _agreeAndSend,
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
