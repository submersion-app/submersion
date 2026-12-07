import 'package:flutter/material.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/log_failure.dart';
import 'package:submersion/core/utils/share_anchor.dart';
import 'package:submersion/features/backup/domain/entities/backup_record.dart';
import 'package:submersion/features/backup/domain/exceptions/backup_encrypted_exception.dart';
import 'package:submersion/features/backup/presentation/providers/backup_history_view_provider.dart';
import 'package:submersion/features/backup/presentation/providers/backup_providers.dart';
import 'package:submersion/features/backup/presentation/widgets/backup_calendar_view.dart';
import 'package:submersion/features/backup/presentation/widgets/backup_copy_actions.dart';
import 'package:submersion/features/backup/presentation/widgets/backup_history_tile.dart';
import 'package:submersion/features/backup/presentation/widgets/backup_operation_feedback.dart';
import 'package:submersion/features/backup/presentation/widgets/restore_confirmation_dialog.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/encryption_passphrase_dialog.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Every backup this device knows of, with pin, Restore, Share (or Save a
/// copy, issue #3650) and Delete (spec section 8.2).
class BackupHistorySection extends ConsumerWidget {
  const BackupHistorySection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final historyAsync = ref.watch(backupHistoryProvider);
    final origins = ref.watch(backupOriginResolverProvider);
    // Share waits while another backup operation runs, as Back up now does:
    // two full-size file jobs never overlap.
    final busy = ref.watch(isBackupInProgressProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(
            context.l10n.backup_section_history,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
        ),
        historyAsync.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (error, _) => Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              context.l10n.backup_history_error(error.toString()),
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
          data: (history) {
            if (history.isEmpty) {
              return Padding(
                padding: const EdgeInsets.all(32),
                child: Center(
                  child: Text(
                    context.l10n.backup_history_empty,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              );
            }
            // One row for both views, so the calendar's rows act and warn
            // exactly as the list's do (issue #5398).
            Widget row(BackupRecord record) => BackupHistoryTile(
              record: record,
              origin: origins.originOf(record.filename),
              leadingIcon: _locationIcon(record),
              onPinToggle: () => _togglePin(context, ref, record),
              onRestore: () => _restore(context, ref, record),
              onShare: busy
                  ? null
                  : (rowContext) =>
                        showBackupCopySheet(rowContext, ref, record),
              onDelete: () => _delete(context, ref, record),
              shareSheetAvailable: platformHasShareSheet,
            );
            final view = ref.watch(backupHistoryViewProvider);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Spacing.s16,
                    0,
                    Spacing.s16,
                    Spacing.s8,
                  ),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: SegmentedButton<BackupHistoryView>(
                      segments: [
                        ButtonSegment(
                          value: BackupHistoryView.list,
                          icon: const Icon(Icons.view_list),
                          label: Text(context.l10n.backup_history_view_list),
                        ),
                        ButtonSegment(
                          value: BackupHistoryView.calendar,
                          icon: const Icon(Icons.calendar_month),
                          label: Text(
                            context.l10n.backup_history_view_calendar,
                          ),
                        ),
                      ],
                      selected: {view},
                      showSelectedIcon: false,
                      onSelectionChanged: (picked) => logFailure(
                        ref
                            .read(backupHistoryViewProvider.notifier)
                            .select(picked.single),
                        BackupHistorySection,
                        'save history view',
                      ),
                    ),
                  ),
                ),
                switch (view) {
                  BackupHistoryView.list => Column(
                    children: [for (final record in history) row(record)],
                  ),
                  BackupHistoryView.calendar => BackupCalendarView(
                    history: history,
                    rowBuilder: row,
                  ),
                },
              ],
            );
          },
        ),
      ],
    );
  }

  Future<void> _togglePin(
    BuildContext context,
    WidgetRef ref,
    BackupRecord record,
  ) async {
    final service = ref.read(backupServiceProvider);
    try {
      if (record.pinned) {
        await service.unpinBackup(record.id);
      } else {
        // Adopts a cloud backup the history had no record of.
        await service.pinRecord(record);
      }
      ref.invalidate(backupHistoryProvider);
    } catch (e, stackTrace) {
      debugPrint('Failed to update pin state: $e\n$stackTrace');
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.backup_history_pinError)),
      );
    }
  }

  Future<void> _restore(
    BuildContext context,
    WidgetRef ref,
    BackupRecord record,
  ) async {
    final mode = await RestoreConfirmationDialog.show(
      context,
      record,
      currentSchemaVersion: AppDatabase.currentSchemaVersion,
      offerReplace: ref.read(cloudStorageProviderProvider) != null,
    );
    if (mode == null) return;
    try {
      await ref
          .read(backupOperationProvider.notifier)
          .restoreFromBackup(record, mode: mode);
    } on BackupEncryptedException {
      if (!context.mounted) return;
      await showEncryptionPassphraseDialog(
        context,
        title: context.l10n.settings_backupEncryption_restoreUnlockTitle,
        hint: context.l10n.settings_backupEncryption_restoreUnlockHint,
        onSubmit: (secret) => ref
            .read(backupOperationProvider.notifier)
            .restoreFromBackup(record, mode: mode, encryptionSecret: secret),
      );
    }
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    BackupRecord record,
  ) async {
    final notifier = ref.read(backupOperationProvider.notifier);
    final busy = ref.read(backupRecordInProgressProvider.notifier);
    // A cloud-only row may be another device's only copy (issue #3214).
    final mayBeShared = await ref
        .read(backupServiceProvider)
        .mayBeAnotherDevicesCopy(record);
    if (!context.mounted) return;
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.backup_delete_dialog_title),
        content: Text(
          mayBeShared
              ? l10n.backup_delete_dialog_content_otherDevice
              : l10n.backup_delete_dialog_content,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.backup_delete_dialog_cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            child: Text(l10n.backup_delete_dialog_delete),
          ),
        ],
      ),
    );
    if (confirmed ?? false) {
      await runForBackupRecord(
        busy,
        record.id,
        () => notifier.deleteBackup(record),
      );
    }
  }
}

/// [BackupRecord.location] covers the main copy only; extra copies (issue
/// #3782) put a backup off this device too.
IconData _locationIcon(BackupRecord record) => switch (record.location) {
  BackupLocation.local when record.extraCloudCopies.isNotEmpty =>
    Icons.cloud_done,
  BackupLocation.local => Icons.phone_android,
  BackupLocation.cloud => Icons.cloud,
  BackupLocation.both => Icons.cloud_done,
};
