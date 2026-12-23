import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/problem_report/domain/problem_report_draft.dart';
import 'package:submersion/features/problem_report/presentation/problem_report_paths.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_notifier.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_providers.dart';
import 'package:submersion/features/problem_report/presentation/widgets/report_page_body.dart';
import 'package:submersion/features/problem_report/presentation/widgets/report_steps_field.dart';
import 'package:submersion/features/settings/presentation/about_links.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/utils/browser_launch.dart';

/// Reports a bug or asks for a change without a GitHub account (#5979).
///
/// Everything typed is kept as a draft on this device. Nothing is sent from
/// here: that takes the diver's agreement on the preview.
class ProblemReportPage extends ConsumerWidget {
  const ProblemReportPage({super.key, this.launch = openInBrowser});

  /// Opens links; replaced in tests.
  final UrlLaunch launch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(problemReportNotifierProvider);
    return switch (state) {
      AsyncData(:final value) => _ReportForm(
        initial: value.data.draft ?? ProblemReportDraft.create(),
        launch: launch,
      ),
      _ => Scaffold(
        appBar: AppBar(title: Text(context.l10n.problemReport_title)),
        body: const Center(child: CircularProgressIndicator()),
      ),
    };
  }
}

class _ReportForm extends ConsumerStatefulWidget {
  const _ReportForm({required this.initial, required this.launch});

  /// Read once: from then on the form is the source of the draft.
  final ProblemReportDraft initial;
  final UrlLaunch launch;

  @override
  ConsumerState<_ReportForm> createState() => _ReportFormState();
}

class _ReportFormState extends ConsumerState<_ReportForm> {
  late ProblemReportDraft _draft = widget.initial;
  late final _title = TextEditingController(text: _draft.title);
  late final _description = TextEditingController(text: _draft.description);
  late final _expected = TextEditingController(text: _draft.expected);
  late final _github = TextEditingController(text: _draft.githubUsername);
  late final ProblemReportNotifier _notifier;
  late final AppLifecycleListener _lifecycle;

  /// Errors appear only once the diver has asked for the preview.
  bool _showErrors = false;

  @override
  void initState() {
    super.initState();
    _notifier = ref.read(problemReportNotifierProvider.notifier);
    _lifecycle = AppLifecycleListener(onInactive: _notifier.flush);
  }

  @override
  void dispose() {
    unawaited(_notifier.flush());
    _lifecycle.dispose();
    for (final controller in [_title, _description, _expected, _github]) {
      controller.dispose();
    }
    super.dispose();
  }

  /// Applies [change] to the draft as the notifier holds it, which may know
  /// more about an earlier send than this page does.
  void _edit(ProblemReportDraft Function(ProblemReportDraft draft) change) {
    final stored = ref.read(problemReportNotifierProvider).value?.data.draft;
    setState(() => _draft = change(stored ?? _draft));
    _notifier.edit(_draft);
  }

  Future<void> _preview() async {
    if (validateDraft(_draft).isNotEmpty) {
      setState(() => _showErrors = true);
      return;
    }
    await _notifier.flush();
    if (!mounted) return;
    await context.push(ProblemReportPaths.preview);
    if (!mounted) return;
    final phase = ref.read(problemReportNotifierProvider).value?.phase;
    // The report is out, so there is nothing left to edit here.
    if (phase == SendPhase.published && context.canPop()) context.pop();
  }

  Future<void> _discard() async {
    final l10n = context.l10n;
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.problemReport_discardTitle),
        content: Text(l10n.problemReport_discardBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.common_action_cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.problemReport_discard),
          ),
        ],
      ),
    );
    if (discard != true) return;
    await _notifier.discard();
    if (mounted && context.canPop()) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final isBug = _draft.kind == ReportKind.bug;
    final errors = _showErrors
        ? validateDraft(_draft)
        : const <ReportField, FieldProblem>{};
    return PopScope(
      onPopInvokedWithResult: (_, _) => unawaited(_notifier.flush()),
      child: Scaffold(
        appBar: AppBar(
          title: Text(l10n.problemReport_title),
          actions: [
            PopupMenuButton<VoidCallback>(
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: () =>
                      launchReportIssue(context, launch: widget.launch),
                  child: Text(l10n.problemReport_useGithub),
                ),
                if (!_draft.isEmpty)
                  PopupMenuItem(
                    value: _discard,
                    child: Text(l10n.problemReport_discard),
                  ),
              ],
            ),
          ],
        ),
        body: ReportPageBody(
          children: [
            SegmentedButton<ReportKind>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: ReportKind.bug,
                  label: Text(l10n.problemReport_kindBug),
                ),
                ButtonSegment(
                  value: ReportKind.change,
                  label: Text(l10n.problemReport_kindChange),
                ),
              ],
              selected: {_draft.kind},
              onSelectionChanged: (kinds) =>
                  _edit((draft) => draft.copyWith(kind: kinds.single)),
            ),
            const SizedBox(height: Spacing.s16),
            _Field(
              controller: _title,
              label: l10n.problemReport_fieldTitle,
              hint: l10n.problemReport_hintTitle,
              error: _message(l10n, errors, ReportField.title),
              onChanged: (text) =>
                  _edit((draft) => draft.copyWith(title: text)),
            ),
            _Field(
              controller: _description,
              label: isBug
                  ? l10n.problemReport_fieldWhatHappened
                  : l10n.problemReport_fieldWhatWanted,
              helper: l10n.problemReport_hintDescription,
              error: _message(l10n, errors, ReportField.description),
              lines: 4,
              onChanged: (text) =>
                  _edit((draft) => draft.copyWith(description: text)),
            ),
            if (isBug) ...[
              ReportStepsField(
                initialSteps: _draft.steps,
                showErrors: _showErrors,
                onChanged: (steps) =>
                    _edit((draft) => draft.copyWith(steps: steps)),
              ),
              const SizedBox(height: Spacing.s16),
              _Field(
                controller: _expected,
                label: l10n.problemReport_fieldExpected,
                error: _message(l10n, errors, ReportField.expected),
                lines: 2,
                onChanged: (text) =>
                    _edit((draft) => draft.copyWith(expected: text)),
              ),
            ],
            _Field(
              controller: _github,
              label: l10n.problemReport_fieldGithub,
              helper: l10n.problemReport_helpGithub,
              error: _message(l10n, errors, ReportField.githubUsername),
              isName: true,
              onChanged: (text) =>
                  _edit((draft) => draft.copyWith(githubUsername: text)),
            ),
            FilledButton(
              onPressed: _preview,
              child: Text(l10n.problemReport_preview),
            ),
            if (!_draft.isEmpty) ...[
              const SizedBox(height: Spacing.s8),
              Text(
                l10n.problemReport_draftSaved,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String? _message(
    AppLocalizations l10n,
    Map<ReportField, FieldProblem> errors,
    ReportField field,
  ) => switch (errors[field]) {
    null => null,
    FieldProblem.missing => l10n.problemReport_errorRequired,
    FieldProblem.badFormat => l10n.problemReport_errorUsername,
    FieldProblem.tooLong => l10n.problemReport_errorTooLong(switch (field) {
      ReportField.title => ReportLimits.title,
      ReportField.description => ReportLimits.description,
      ReportField.steps => ReportLimits.step,
      ReportField.expected => ReportLimits.expected,
      ReportField.githubUsername => 39,
    }),
  };
}

class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.label,
    required this.onChanged,
    this.hint,
    this.helper,
    this.error,
    this.lines = 1,
    this.isName = false,
  });

  final TextEditingController controller;
  final String label;
  final ValueChanged<String> onChanged;
  final String? hint;
  final String? helper;
  final String? error;

  /// Height when empty; the field grows with its text.
  final int lines;

  /// Whether the text is an account name, which autocorrect would spoil.
  final bool isName;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Spacing.s16),
    child: TextField(
      controller: controller,
      minLines: lines,
      maxLines: isName ? 1 : lines + 8,
      autocorrect: !isName,
      enableSuggestions: !isName,
      textCapitalization: isName
          ? TextCapitalization.none
          : TextCapitalization.sentences,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        hintMaxLines: 2,
        helperText: helper,
        helperMaxLines: 4,
        errorText: error,
        errorMaxLines: 4,
        alignLabelWithHint: true,
        border: const OutlineInputBorder(),
      ),
      onChanged: onChanged,
    ),
  );
}
