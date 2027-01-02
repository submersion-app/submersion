import 'dart:async';

import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/change_log/data/services/change_log_operation_undo.dart';
import 'package:submersion/features/dive_computer/data/services/backup_cylinder_sweep.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// How long the Undo of a removal stays on screen.
const _undoWindow = Duration(seconds: 10);

/// Shows how many extra cylinders [computerId] added and removes them once
/// confirmed (issue #6410), with one Undo for the whole run. Answers whether
/// it removed any.
Future<bool> removeBackupCylinders(
  BuildContext context, {
  required BackupCylinderSweep sweep,
  required String computerId,
  Future<bool> Function(String? operationId) undo = undoChangeLogOperation,
}) async {
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  final plan = await sweep.plan(computerId);
  if (!context.mounted) return false;
  if (plan.isEmpty) {
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.diveComputer_backup_noneFound)),
    );
    return false;
  }
  final result = await showDialog<BackupCylinderResult>(
    context: context,
    // The run must not lose its summary and its Undo to a stray tap.
    barrierDismissible: false,
    builder: (context) => _BackupCylinderDialog(plan: plan, sweep: sweep),
  );
  if (result == null) return false;
  final removed = result.cylinders > 0;
  messenger.showSnackBar(
    SnackBar(
      duration: _undoWindow,
      persist: false,
      showCloseIcon: true,
      content: Text(
        [
          if (removed)
            l10n.diveComputer_backup_removed(
              _count(l10n, (
                cylinders: result.cylinders,
                dives: result.diveIds.length,
              )),
            ),
          if (result.failedDives > 0)
            l10n.dataQuality_bulk_failed(result.failedDives),
          if (!removed && result.failedDives == 0)
            l10n.diveComputer_backup_noneFound,
        ].join('. '),
      ),
      action: !removed
          ? null
          : SnackBarAction(
              label: l10n.diveLog_bulkDelete_undo,
              onPressed: () => unawaited(() async {
                final whole = await undo(result.operationId);
                sweep.announce(result.diveIds);
                if (whole) return;
                messenger.showSnackBar(
                  SnackBar(content: Text(l10n.diveComputer_backup_undoPartial)),
                );
              }()),
            ),
    ),
  );
  return removed;
}

String _count(AppLocalizations l10n, ({int cylinders, int dives}) count) =>
    l10n.diveComputer_backup_count(count.cylinders, count.dives);

class _BackupCylinderDialog extends StatefulWidget {
  const _BackupCylinderDialog({required this.plan, required this.sweep});

  final BackupCylinderPlan plan;
  final BackupCylinderSweep sweep;

  @override
  State<_BackupCylinderDialog> createState() => _BackupCylinderDialogState();
}

class _BackupCylinderDialogState extends State<_BackupCylinderDialog> {
  bool _includeReadings = false;
  double? _progress;

  Map<String, List<String>> get _selection =>
      widget.plan.selected(includeReadings: _includeReadings);

  Future<void> _run() async {
    final selection = _selection;
    setState(() => _progress = 0);
    BackupCylinderResult result;
    try {
      result = await widget.sweep.remove(
        widget.plan,
        includeReadings: _includeReadings,
        onProgress: (done, total) {
          if (mounted) {
            setState(() => _progress = total == 0 ? 1 : done / total);
          }
        },
      );
    } catch (_) {
      // The dialog cannot be closed while it runs, so a run that throws
      // closes it itself, reporting every dive as failed.
      result = (
        cylinders: 0,
        diveIds: const <String>[],
        failedDives: selection.length,
        operationId: null,
      );
    }
    if (mounted) Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final plan = widget.plan;
    final running = _progress != null;
    return PopScope(
      canPop: !running,
      child: AlertDialog(
        title: Text(l10n.diveComputer_backup_removeTitle),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.diveComputer_backup_removeBody),
              const SizedBox(height: Spacing.s12),
              if (plan.unused.isNotEmpty)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(l10n.diveComputer_backup_unused),
                  subtitle: Text(_count(l10n, countCylinders(plan.unused))),
                ),
              if (plan.withReadings.isNotEmpty)
                CheckboxListTile(
                  key: const ValueKey('backup_include_readings'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(l10n.diveComputer_backup_withReadings),
                  subtitle: Text(
                    l10n.diveComputer_backup_withReadingsNote(
                      _count(l10n, countCylinders(plan.withReadings)),
                    ),
                  ),
                  value: _includeReadings,
                  onChanged: running
                      ? null
                      : (value) =>
                            setState(() => _includeReadings = value ?? false),
                ),
              if (running) ...[
                const SizedBox(height: Spacing.s12),
                LinearProgressIndicator(value: _progress),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: running ? null : () => Navigator.of(context).pop(),
            child: Text(l10n.common_action_cancel),
          ),
          FilledButton(
            key: const ValueKey('backup_remove_confirm'),
            onPressed: running || _selection.isEmpty ? null : _run,
            child: Text(l10n.diveComputer_backup_remove),
          ),
        ],
      ),
    );
  }
}
