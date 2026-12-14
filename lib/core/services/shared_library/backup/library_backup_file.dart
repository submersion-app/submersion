import 'dart:io';
import 'dart:typed_data';

import 'package:submersion/core/services/shared_library/backup/library_backup_archive.dart';

/// The most a backup file may take on disk: every member stored, not
/// deflated, at the archive's whole cap, plus room for the ZIP's own
/// headers. Anything larger could never pass [LibraryBackupArchive.read].
const maxLibraryBackupFileBytes =
    LibraryBackupArchive.maxBytes + 64 * 1024 * 1024;

/// The bytes of the backup file at [path], for [LibraryBackupArchive.read].
///
/// Throws [BackupRefusedError] (`tooLarge`) before reading a file over
/// [maxBytes], so a file picked as a backup is never loaded whole just to
/// be refused (issue #5759).
Future<Uint8List> readLibraryBackupFile(
  String path, {
  int maxBytes = maxLibraryBackupFileBytes,
}) async {
  // One open file, read for the length measured: a file still growing
  // (a sync client writing it) is never read past the cap.
  final file = await File(path).open();
  try {
    final length = await file.length();
    if (length > maxBytes) throw const BackupRefusedError('tooLarge');
    return await file.read(length);
  } finally {
    await file.close();
  }
}
