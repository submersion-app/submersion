import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/shared/widgets/record_editing/record_operation_gate.dart';
import 'package:submersion/features/dive_computer/presentation/editing/dive_computer_settings_sitting.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_computer/domain/services/download_connection_selection.dart';
import 'package:submersion/features/dive_computer/domain/services/known_computer_reacquisition.dart';
import 'package:submersion/features/dive_computer/presentation/navigation/connect_computer_location.dart';
import 'package:submersion/features/dive_computer/presentation/providers/dive_computer_connection_providers.dart';
import 'package:submersion/features/dive_computer/presentation/providers/reparse_providers.dart';
import 'package:submersion/features/dive_computer/presentation/widgets/reparse_batch_dialog.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/dive_log/presentation/navigation/open_dive_list.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

final _log = LoggerService.forClass(DiveComputerActionsCard);

/// Download, view, re-import and re-parse, on a dive computer's Equipment
/// page (issue #3676).
class DiveComputerActionsCard extends ConsumerWidget {
  const DiveComputerActionsCard({
    super.key,
    required this.computer,
    this.operations,
  });

  final DiveComputer computer;

  /// On the computer's gear item page (issue #4527, phase 3):
  /// re-parse all is a whole-record operation. Downloads work locked.
  final DiveComputerOperations? operations;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A record that only came from a file has nothing to download from yet
    // (issue #6331). While the connections load, or fail to, the download
    // stays: its page explains what is missing. A Garmin's page reads the
    // watch itself, so it always has one.
    final connections = ref
        .watch(diveComputerConnectionsProvider(computer.id))
        .valueOrNull;
    final needsConnecting =
        connections != null &&
        !isGarminComputer(computer) &&
        !hasDirectConnection(computer, connections);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (needsConnecting) ...[
              FilledButton.icon(
                onPressed: () =>
                    context.push(connectComputerLocation(computer.id)),
                icon: const Icon(Icons.bluetooth_searching),
                label: Text(context.l10n.diveComputer_action_connect),
              ),
              const SizedBox(height: Spacing.s12),
              OutlinedButton.icon(
                onPressed: () => context.push('/transfer/import-wizard'),
                icon: const Icon(Icons.upload_file),
                label: Text(context.l10n.importWizard_dc_importFromFile),
              ),
            ] else
              FilledButton.icon(
                onPressed: () =>
                    context.push('/dive-computers/${computer.id}/download'),
                icon: const Icon(Icons.download),
                label: Text(
                  context.l10n.diveComputer_detail_downloadDivesButton,
                ),
              ),
            const SizedBox(height: Spacing.s12),
            // Filters on the computer id, not its serial number: keying it on
            // the serial dead-ended on every computer whose firmware never
            // reported one (issue #1064).
            OutlinedButton.icon(
              onPressed: () => openDiveList(
                context,
                ref,
                DiveFilterState(computerId: computer.id),
              ),
              icon: const Icon(Icons.list),
              label: Text(context.l10n.diveComputer_detail_viewDivesButton),
            ),
            // Only a real marker makes a full re-import different from a
            // normal download (issue #5820).
            if (computer.resumeMarker != null) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => _confirmReimportAll(context),
                icon: const Icon(Icons.refresh),
                label: Text(context.l10n.diveComputer_detail_reimportAllButton),
              ),
            ],
            _RawDataActions(computer: computer, operations: operations),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmReimportAll(BuildContext context) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.diveComputer_detail_reimportDialogTitle),
        content: Text(
          l10n.diveComputer_detail_reimportDialogBody(computer.displayName),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.common_action_cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.common_action_continue),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      context.push('/dive-computers/${computer.id}/download?forceFull=true');
    }
  }
}

/// Re-parse all and discard raw data, shown only while the computer has
/// stored raw dive data.
class _RawDataActions extends ConsumerWidget {
  const _RawDataActions({required this.computer, this.operations});

  final DiveComputer computer;
  final DiveComputerOperations? operations;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final counts = ref.watch(rawDataCountProvider(computer.id));
    return counts.when(
      data: (c) {
        if (c.withRawData == 0) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 12),
            RecordOperationButton(
              reason: operations?.reason,
              onPressed: () => runDiveComputerOperation(
                operations,
                () => _confirmReparseAll(context, ref, c),
                're-parse all',
              ),
              builder: (onPressed) => OutlinedButton.icon(
                key: const ValueKey('dive_computer_reparse_all'),
                onPressed: onPressed,
                icon: const Icon(Icons.refresh),
                label: Text(context.l10n.diveComputer_detail_reparseAllButton),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                c.withoutRawData > 0
                    ? context.l10n
                          .diveComputer_detail_reparseRawDataCountWithout(
                            c.withRawData,
                            c.withoutRawData,
                          )
                    : context.l10n.diveComputer_detail_reparseRawDataCount(
                        c.withRawData,
                      ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        );
      },
      loading: () => const SizedBox.shrink(),
      error: (err, stack) => const SizedBox.shrink(),
    );
  }

  /// Asks, then re-parses every dive of the computer; whether it did.
  Future<bool> _confirmReparseAll(
    BuildContext context,
    WidgetRef ref,
    ({int withRawData, int withoutRawData}) counts,
  ) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.diveComputer_detail_reparseAllTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.diveComputer_detail_reparseAllMessage(counts.withRawData),
            ),
            // A batch asks nothing per dive (issue #4909).
            const SizedBox(height: 12),
            Text(l10n.reparseBatch_confirmHandSetKept),
            // No snapshot records these, so an older edit carries no sign
            // (issue #5528).
            const SizedBox(height: Spacing.s8),
            Text(l10n.reparseBatch_confirmOlderEditsMayChange),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.common_action_cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.common_action_reparse),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return false;
    return _executeReparseAll(context, ref);
  }

  /// Runs through the shared progress and results dialog (issue #224),
  /// re-parsing only this computer's sources on a dive combined with another
  /// computer's. Whether a batch ran.
  Future<bool> _executeReparseAll(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final failed = context.l10n.common_error_tryAgain;
    final List<String> diveIds;
    try {
      diveIds = await ref
          .read(reparseBatchServiceProvider)
          .diveIdsForComputer(computer.id);
    } catch (e, stackTrace) {
      _log.error(
        'Could not list the dives to re-parse for ${computer.id}',
        error: e,
        stackTrace: stackTrace,
      );
      messenger.showSnackBar(SnackBar(content: Text(failed)));
      return false;
    }
    if (diveIds.isEmpty || !context.mounted) return false;
    await runReparseBatch(context, ref, diveIds, computerId: computer.id);
    return true;
  }
}
