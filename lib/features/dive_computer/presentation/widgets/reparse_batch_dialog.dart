import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_batch_service.dart';
import 'package:submersion/features/dive_computer/presentation/providers/reparse_batch_provider.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Re-parses [diveIds] behind a modal progress dialog that ends in a results
/// summary (issue #224). With [computerId], only that computer's sources are
/// re-parsed. Returns once the diver closes the dialog; a failed dive the
/// diver tapped is opened after it closes.
///
/// Only one run goes at a time. A request made while one is going (its
/// dialog taken down by a navigation from outside, say) is not started: the
/// running batch's dialog is shown again, saying so unless the run is that
/// same request (issue #5530).
Future<void> runReparseBatch(
  BuildContext context,
  WidgetRef ref,
  List<String> diveIds, {
  String? computerId,
}) async {
  final notifier = ref.read(reparseBatchProvider.notifier);
  final alreadyRunning = ref.read(reparseBatchProvider) is ReparseBatchRunning;
  // Settled now: the dialog's builder runs again on a rebuild of its route,
  // by when the run may have finished.
  final requestNotStarted =
      alreadyRunning && !notifier.isRunning(diveIds, computerId: computerId);
  if (!alreadyRunning) {
    unawaited(notifier.start(diveIds, computerId: computerId));
  }
  final router = GoRouter.maybeOf(context);
  final openDiveId = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ReparseBatchDialog(requestNotStarted: requestNotStarted),
  );
  notifier.reset();
  if (openDiveId != null) router?.push('/dives/$openDiveId');
}

/// [error] from a re-parse as the diver reads it: the engine's own English
/// errors translated, a parser's message as it came.
String reparseErrorLabel(AppLocalizations l10n, String error) =>
    error == missingDescriptorsError
    ? l10n.reparseBatch_missingDescriptors
    : error;

/// Asks before a batch re-parse of [count] dives. [skipped] counts chosen
/// dives that have no raw data and will be left out. True when confirmed.
Future<bool> confirmBatchReparse(
  BuildContext context, {
  required int count,
  int skipped = 0,
}) async {
  final l10n = context.l10n;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(l10n.reparseBatch_confirmTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.reparseBatch_confirmMessage(count)),
          // A batch asks nothing per dive (issue #4909).
          const SizedBox(height: 12),
          Text(l10n.reparseBatch_confirmHandSetKept),
          // No snapshot records these, so an older edit carries no sign
          // (issue #5528).
          const SizedBox(height: Spacing.s8),
          Text(l10n.reparseBatch_confirmOlderEditsMayChange),
          if (skipped > 0) ...[
            const SizedBox(height: 12),
            Text(l10n.reparseBatch_confirmSkipped(skipped)),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(l10n.common_action_cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(l10n.common_action_reparse),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

/// Progress while [reparseBatchProvider] runs, then the results. Cannot be
/// dismissed until the run has finished.
class ReparseBatchDialog extends ConsumerWidget {
  const ReparseBatchDialog({super.key, this.requestNotStarted = false});

  /// The diver's request found another run going and was not started; the
  /// dialog shows that run, and says so until it is closed.
  final bool requestNotStarted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(reparseBatchProvider);
    return PopScope(
      canPop: state is ReparseBatchFinished,
      child: switch (state) {
        ReparseBatchFinished() => _ResultsDialog(
          state: state,
          requestNotStarted: requestNotStarted,
        ),
        ReparseBatchRunning() => _ProgressDialog(
          state: state,
          requestNotStarted: requestNotStarted,
        ),
        ReparseBatchIdle() => _ProgressDialog(
          state: const ReparseBatchRunning(done: 0, total: 0),
          requestNotStarted: requestNotStarted,
        ),
      },
    );
  }
}

/// Says the diver's request was not started because another run was going.
class _NotStartedNote extends StatelessWidget {
  const _NotStartedNote();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: Spacing.s12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 20, color: theme.colorScheme.primary),
          const SizedBox(width: Spacing.s8),
          Expanded(
            child: Text(
              context.l10n.reparseBatch_alreadyRunning,
              style: theme.textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}

class _ProgressDialog extends ConsumerWidget {
  const _ProgressDialog({required this.state, this.requestNotStarted = false});

  final ReparseBatchRunning state;
  final bool requestNotStarted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final total = state.total;
    return AlertDialog(
      title: Text(l10n.reparseBatch_progressTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LinearProgressIndicator(
            value: total == 0 ? null : state.done / total,
          ),
          const SizedBox(height: 12),
          Text(l10n.reparseBatch_progressCount(state.done, total)),
          if (requestNotStarted) const _NotStartedNote(),
        ],
      ),
      actions: [
        TextButton(
          onPressed: state.cancelling
              ? null
              : () => ref.read(reparseBatchProvider.notifier).cancel(),
          child: Text(
            state.cancelling
                ? l10n.reparseBatch_cancelling
                : l10n.common_action_cancel,
          ),
        ),
      ],
    );
  }
}

class _ResultsDialog extends ConsumerWidget {
  const _ResultsDialog({required this.state, this.requestNotStarted = false});

  final ReparseBatchFinished state;
  final bool requestNotStarted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final result = state.result;
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);

    // A run that stopped on an error was neither finished nor cancelled. It
    // cannot say how many of the dives before the error succeeded, so it
    // reports only the error and what it never reached.
    final runError = state.runError;
    final lines = [
      if (runError == null)
        l10n.reparseBatch_resultSummary(result.succeeded, result.total)
      else
        l10n.diveLog_detail_reparseFailed(runError),
      if (result.failed > 0) l10n.reparseBatch_resultFailed(result.failed),
      if (result.notProcessed > 0)
        runError == null
            ? l10n.reparseBatch_resultNotProcessed(result.notProcessed)
            : l10n.reparseBatch_resultNotReached(result.notProcessed),
      if (result.skipped > 0) l10n.reparseBatch_resultSkipped(result.skipped),
      if (result.profilesPreserved > 0)
        l10n.reparseBatch_resultProfilesPreserved(result.profilesPreserved),
      if (result.handSetKept > 0)
        l10n.reparseBatch_resultHandSetKept(result.handSetKept),
    ];

    return AlertDialog(
      title: Text(switch ((runError, result.cancelled)) {
        (String(), _) => l10n.reparseBatch_resultErrorTitle,
        (null, true) => l10n.reparseBatch_resultCancelledTitle,
        (null, false) => l10n.reparseBatch_resultTitle,
      }),
      // A fixed width lets the failed list scroll; AlertDialog sizes its
      // content intrinsically, which a ListView cannot report.
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final line in lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(line),
              ),
            if (requestNotStarted) const _NotStartedNote(),
            if (state.failedDives.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                l10n.reparseBatch_failedListHeader,
                style: theme.textTheme.titleSmall,
              ),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: state.failedDives.length,
                  itemBuilder: (context, index) => _FailedDiveTile(
                    dive: state.failedDives[index],
                    units: units,
                    l10n: l10n,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.common_action_done),
        ),
      ],
    );
  }
}

class _FailedDiveTile extends StatelessWidget {
  const _FailedDiveTile({
    required this.dive,
    required this.units,
    required this.l10n,
  });

  final ReparseFailedDive dive;
  final UnitFormatter units;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final number = dive.diveNumber;
    final when = units.formatDateTime(dive.date, l10n: l10n);
    final site = dive.siteName;
    final error = reparseErrorLabel(l10n, dive.error);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(Icons.error_outline, color: colorScheme.error),
      title: Text(
        number == null
            ? l10n.reparseBatch_failedDiveUnnumbered
            : l10n.reparseBatch_failedDiveTitle(number),
      ),
      subtitle: Text(
        '${site == null || site.isEmpty ? when : '$when · $site'}\n$error',
      ),
      isThreeLine: true,
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).pop(dive.diveId),
    );
  }
}
