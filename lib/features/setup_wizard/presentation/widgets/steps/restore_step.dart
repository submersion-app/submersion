import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/backup/data/services/backup_note_stamp.dart';
import 'package:submersion/features/backup/domain/entities/backup_record.dart';
import 'package:submersion/features/backup/domain/exceptions/backup_encrypted_exception.dart';
import 'package:submersion/features/backup/presentation/providers/backup_providers.dart';
import 'package:submersion/features/backup/presentation/widgets/restore_confirmation_dialog.dart';
import 'package:submersion/features/settings/presentation/widgets/encryption_passphrase_dialog.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A chosen backup file: its absolute path and display name.
typedef PickedBackupFile = ({String path, String name});

/// Restores a backup file; exits the wizard via the existing
/// RestoreCompletePage -> restartApp() flow.
class RestoreStep extends ConsumerWidget {
  /// [pickBackupFile] is injectable so the restore flow can be exercised
  /// without a real platform file picker; it defaults to file_picker.
  const RestoreStep({super.key, this.pickBackupFile = _pickViaFilePicker});

  final Future<PickedBackupFile?> Function() pickBackupFile;

  static Future<PickedBackupFile?> _pickViaFilePicker() async {
    final file = await FilePicker.pickFile(type: FileType.any);
    if (file == null) return null;
    final path = file.path;
    return path == null ? null : (path: path, name: file.name);
  }

  Future<void> _pickAndRestore(BuildContext context, WidgetRef ref) async {
    final PickedBackupFile? picked;
    try {
      picked = await pickBackupFile();
    } on Exception catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
      }
      return;
    }
    if (picked == null || !context.mounted) return;

    final file = File(picked.path);
    // A plaintext backup carries its note inside; an encrypted one cannot
    // be read before decryption and shows none.
    final note = await readBackupNote(picked.path);
    final record = BackupRecord(
      id: 'setup-wizard',
      filename: picked.name,
      timestamp: await file.lastModified(),
      sizeBytes: await file.length(),
      location: BackupLocation.local,
      diveCount: 0,
      siteCount: 0,
      note: note,
    );
    if (!context.mounted) return;

    final mode = await RestoreConfirmationDialog.show(
      context,
      record,
      currentSchemaVersion: AppDatabase.currentSchemaVersion,
    );
    if (mode == null) return;

    final path = picked.path;
    final restoredFrom = RestoredBackup.fromRecord(record);
    try {
      await ref
          .read(backupOperationProvider.notifier)
          .restoreFromFilePath(path, mode: mode, restoredFrom: restoredFrom);
    } on BackupEncryptedException {
      // Encrypted (.sbe) backups need a passphrase or recovery code. Without
      // this the exception escaped as an unhandled async error and the restore
      // silently did nothing. Prompt, then retry with the secret.
      if (!context.mounted) return;
      await showEncryptionPassphraseDialog(
        context,
        title: context.l10n.settings_backupEncryption_restoreUnlockTitle,
        hint: context.l10n.settings_backupEncryption_restoreUnlockHint,
        onSubmit: (secret) => ref
            .read(backupOperationProvider.notifier)
            .restoreFromFilePath(
              path,
              mode: mode,
              encryptionSecret: secret,
              restoredFrom: restoredFrom,
            ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final operation = ref.watch(backupOperationProvider);

    // Restore completion (RestoreCompletePage + restartApp) is handled app-wide
    // in SubmersionApp, so the hand-off happens even if this wizard step is
    // disposed before the restore finishes.
    final inProgress = operation.status == BackupOperationStatus.inProgress;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            l10n.setup_restore_title,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 24),
          if (inProgress) ...[
            const CircularProgressIndicator(),
            const SizedBox(height: 12),
            Text(operation.message ?? l10n.setup_restore_inProgress),
          ] else ...[
            if (operation.status == BackupOperationStatus.error &&
                operation.message != null) ...[
              Text(
                operation.message!,
                style: TextStyle(color: theme.colorScheme.error),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
            ],
            FilledButton.icon(
              onPressed: () => _pickAndRestore(context, ref),
              icon: const Icon(Icons.folder_open),
              label: Text(l10n.setup_restore_pick),
            ),
          ],
        ],
      ),
    );
  }
}
