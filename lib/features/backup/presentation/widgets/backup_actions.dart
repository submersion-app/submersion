import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'package:submersion_saf/submersion_saf.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/backup_bookmark_service.dart';
import 'package:submersion/core/utils/share_anchor.dart';
import 'package:submersion/features/backup/data/services/backup_image_inspection.dart';
import 'package:submersion/features/backup/data/services/backup_note_stamp.dart';
import 'package:submersion/features/backup/domain/entities/backup_record.dart';
import 'package:submersion/features/backup/domain/exceptions/backup_encrypted_exception.dart';
import 'package:submersion/features/backup/presentation/providers/backup_providers.dart';
import 'package:submersion/features/backup/presentation/widgets/backup_note_dialog.dart';
import 'package:submersion/features/backup/presentation/widgets/backup_operation_feedback.dart';
import 'package:submersion/features/backup/presentation/widgets/export_bottom_sheet.dart';
import 'package:submersion/features/backup/presentation/widgets/restore_confirmation_dialog.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/encryption_passphrase_dialog.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// "Back up now": asks for an optional note first; cancelling backs nothing
/// up. The row spins while its backup runs, and the result arrives as a snack
/// bar (issue #5463).
class BackupNowTile extends ConsumerStatefulWidget {
  const BackupNowTile({super.key});

  @override
  ConsumerState<BackupNowTile> createState() => _BackupNowTileState();
}

class _BackupNowTileState extends ConsumerState<BackupNowTile> {
  bool _running = false;

  Future<void> _backUp() async {
    final result = await BackupNoteDialog.show(context);
    if (result == null || !mounted) return;
    setState(() => _running = true);
    final notifier = ref.read(backupOperationProvider.notifier);
    // A scheduled backup may have started while the dialog was open; the
    // diver's own backup, with their note, runs once nothing else does,
    // rather than being dropped, even if they leave the page meanwhile.
    // Subscribed before the first read, so no change can fall between them;
    // each wait below starts in the same synchronous step as its check.
    late BackupOperationState latest;
    final watch = notifier.stream.listen((s) => latest = s);
    latest = ref.read(backupOperationProvider);
    try {
      while (latest.status == BackupOperationStatus.inProgress) {
        await notifier.stream.firstWhere(
          (s) => s.status != BackupOperationStatus.inProgress,
        );
      }
      await notifier.performBackup(note: result.note, pin: result.pin);
    } finally {
      // Not awaited: a broadcast stream's cancel can wait on its controller,
      // and nothing here depends on it.
      unawaited(watch.cancel());
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy =
        ref.watch(backupOperationProvider).status ==
        BackupOperationStatus.inProgress;
    return ListTile(
      leading: const Icon(Icons.backup),
      title: Text(context.l10n.settings_backups_backUpNow),
      trailing: BackupRowSpinner(running: _running),
      enabled: !busy,
      onTap: _backUp,
    );
  }
}

/// "Restore from a file", with today's confirmation and unlock dialogs.
class RestoreFromFileTile extends ConsumerWidget {
  const RestoreFromFileTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A browser cannot swap its database for a file.
    if (!ref.watch(deviceCapabilitiesProvider).backupRestore) {
      return const SizedBox.shrink();
    }
    final busy =
        ref.watch(backupOperationProvider).status ==
        BackupOperationStatus.inProgress;
    return ListTile(
      leading: const Icon(Icons.restore),
      title: Text(context.l10n.settings_backups_restoreFile),
      enabled: !busy,
      onTap: () => restoreFromFile(context, ref),
    );
  }
}

/// Picks a backup file, confirms it and restores it. [pick] stands in for
/// the platform picker in tests.
Future<void> restoreFromFile(
  BuildContext context,
  WidgetRef ref, {
  @visibleForTesting Future<PlatformFile?> Function()? pick,
}) async {
  final PlatformFile? picked;
  try {
    picked = await (pick ?? () => FilePicker.pickFile(type: FileType.any))();
  } on Exception catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not open file picker: $e')));
    }
    return;
  }
  if (picked == null || !context.mounted) return;
  // A browser's picker hands the file over as bytes, with no path. An
  // Android pick can lack a path too, so the platform decides, not the path.
  if (ref.read(deviceCapabilitiesProvider).isBrowser) {
    return _restorePickedBytes(context, ref, picked);
  }

  final filePath = picked.path;
  if (filePath == null) return;

  // Show confirmation dialog with file info
  final file = File(filePath);
  final sizeBytes = await file.length();
  // A plaintext backup carries its note inside; an encrypted one cannot
  // be read before decryption and shows none.
  final note = await readBackupNote(filePath);
  final record = BackupRecord(
    id: 'temp',
    filename: picked.name,
    timestamp: await file.lastModified(),
    sizeBytes: sizeBytes,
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
    offerReplace: ref.read(cloudStorageProviderProvider) != null,
  );
  if (mode == null || !context.mounted) return;
  final notifier = ref.read(backupOperationProvider.notifier);
  await _restoreAskingForPassphrase(
    context,
    (secret) => notifier.restoreFromFilePath(
      filePath,
      mode: mode,
      encryptionSecret: secret,
      restoredFrom: RestoredBackup.fromRecord(record),
    ),
  );
}

/// A browser's restore (issue #4121): the picker read the file into memory,
/// and it gives no file date, so the dialog names the file.
Future<void> _restorePickedBytes(
  BuildContext context,
  WidgetRef ref,
  PlatformFile picked,
) async {
  final bytes = await picked.readAsBytes();
  final record = BackupRecord(
    id: 'temp',
    filename: picked.name,
    timestamp: DateTime.now(),
    sizeBytes: bytes.length,
    location: BackupLocation.local,
    diveCount: 0,
    siteCount: 0,
    note: await readBackupNoteFromImage(bytes),
  );
  if (!context.mounted) return;
  final mode = await RestoreConfirmationDialog.show(
    context,
    record,
    currentSchemaVersion: AppDatabase.currentSchemaVersion,
    offerReplace: ref.read(cloudStorageProviderProvider) != null,
    knownTime: false,
  );
  if (mode == null || !context.mounted) return;
  final notifier = ref.read(backupOperationProvider.notifier);
  await _restoreAskingForPassphrase(
    context,
    (secret) => notifier.restoreFromImage(
      bytes,
      mode: mode,
      encryptionSecret: secret,
      restoredFrom: RestoredBackup.fromRecord(record, knownTime: false),
    ),
  );
}

/// Runs [restore]; an encrypted backup no key here opens asks for its
/// passphrase or recovery code and runs it again with that.
Future<void> _restoreAskingForPassphrase(
  BuildContext context,
  Future<void> Function(String? secret) restore,
) async {
  try {
    await restore(null);
  } on BackupEncryptedException {
    if (!context.mounted) return;
    await showEncryptionPassphraseDialog(
      context,
      title: context.l10n.settings_backupEncryption_restoreUnlockTitle,
      hint: context.l10n.settings_backupEncryption_restoreUnlockHint,
      onSubmit: restore,
    );
  }
}

/// Lets the diver pick a backup folder in the form each platform can keep
/// writing to across launches.
Future<void> pickBackupFolder(BuildContext context, WidgetRef ref) async {
  final BackupFolderPick? picked;
  if (HostPlatform.isIOS) {
    // iOS: capture a security-scoped bookmark directly. A bare file_picker
    // path would lose its scope on the next launch.
    picked = await BackupBookmarkService.pickFolder();
  } else if (HostPlatform.isAndroid) {
    // Android: pick a SAF tree (content:// URI). A file_picker path is
    // unwritable under scoped storage, so persist the URI + its display
    // name and skip the bookmark flow entirely. Native + platform-gated,
    // so the branch body is excluded from coverage; setSafBackupLocation
    // itself is unit-tested separately.
    // coverage:ignore-start
    final folder = await SubmersionSaf.pickFolder();
    if (folder != null) {
      await ref
          .read(backupSettingsProvider.notifier)
          .setSafBackupLocation(folder.uri, folder.displayName);
    }
    return;
    // coverage:ignore-end
  } else {
    final path = await FilePicker.getDirectoryPath(
      dialogTitle: context.l10n.settings_backups_folder,
    );
    picked = path == null
        ? null
        : BackupFolderPick(
            path: path,
            bookmark: BackupBookmarkService.isSupported
                ? await BackupBookmarkService.createBookmark(path)
                : null,
          );
  }
  if (picked != null) {
    await ref
        .read(backupSettingsProvider.notifier)
        .setBackupLocationWithBookmark(picked.path, picked.bookmark);
  }
}

/// "Save a backup file": today's export sheet, with a note, Save to a
/// folder and Share. [context] is the tile's, so the iPad share popover
/// anchors to it. [onRunning] hears true when the file starts being written
/// and false once it is done, after any folder pick, so the row can spin
/// (issue #5463).
void saveBackupFile(
  BuildContext context,
  WidgetRef ref, {
  ValueChanged<bool>? onRunning,
}) {
  final encrypted = ref.read(backupSettingsProvider).backupEncryptionEnabled;
  // Captured now: the export sheet is dismissed before onShare runs, so the
  // anchor has to come from the tile that opened it.
  final anchor = shareAnchorFrom(context);
  ExportBottomSheet.show(
    context,
    onSaveToFile: (note) async {
      // Deliberately a folder pick rather than a Save As sheet.
      // file_picker 12's saveFile requires the entire artifact up front as
      // `bytes`, and a dive library can be far too large to hold in memory,
      // so every branch below streams instead. Mirrors the backup folder
      // picker above, including its Android reasoning.
      final fileName = _defaultFileName(encrypted);
      final notifier = ref.read(backupOperationProvider.notifier);

      if (HostPlatform.isAndroid) {
        // Scoped storage: a file_picker path is unwritable, so take a SAF
        // tree and stream into it.
        // coverage:ignore-start
        final folder = await SubmersionSaf.pickFolder();
        if (folder == null) return;
        await _whileRunning(
          onRunning,
          () => notifier.exportToSafTree(
            treeUri: folder.uri,
            fileName: fileName,
            note: note,
          ),
        );
        return;
        // coverage:ignore-end
      }

      final dir = await FilePicker.getDirectoryPath(
        dialogTitle: context.l10n.settings_backups_saveFile,
      );
      if (dir == null) return;
      await _whileRunning(
        onRunning,
        () => notifier.exportToPath(p.join(dir, fileName), note: note),
      );
    },
    onShare: (note) async {
      // Offered only where there is a share sheet (iOS, macOS, Android), so
      // a Linux test host never reaches it; excluded from coverage like the
      // history row's Share.
      // coverage:ignore-start
      final file = await _whileRunning(
        onRunning,
        () => ref
            .read(backupOperationProvider.notifier)
            .exportForSharing(note: note),
      );
      if (file != null && context.mounted) {
        await SharePlus.instance.share(
          ShareParams(files: [XFile(file.path)], sharePositionOrigin: anchor),
        );
      }
      // coverage:ignore-end
    },
  );
}

/// Runs [work], telling [onRunning] when it starts and when it ends, even
/// when it throws.
Future<T> _whileRunning<T>(
  ValueChanged<bool>? onRunning,
  Future<T> Function() work,
) async {
  onRunning?.call(true);
  try {
    return await work();
  } finally {
    onRunning?.call(false);
  }
}

String _defaultFileName(bool encrypted) {
  final now = DateTime.now();
  final formatted =
      '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  return 'submersion_backup_$formatted.${encrypted ? 'sbe' : 'db'}';
}
