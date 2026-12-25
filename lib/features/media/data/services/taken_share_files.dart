import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import 'package:submersion/core/services/logger_service.dart';

const _log = LoggerService('takenShareFiles');

/// Prepared files moved to folders only one save uses.
///
/// Preparing an item always writes to the same path, and a folder picker does
/// not block the app on Linux: the same item can be shared again while one is
/// open. Without this, whichever save finished first would delete the other's
/// file, or save its content (issue #3606).
class TakenShareFiles {
  TakenShareFiles._(this.files, this._folders, this._leftInPlace);

  /// Takes [files], each keeping its name. Synchronous on purpose: taken
  /// right after they are prepared, nothing can write to them in between.
  /// A rename beside the file costs the same for a long clip as for a photo.
  ///
  /// A file that cannot be moved stays where it is, for the save to use or
  /// to report.
  factory TakenShareFiles.take(List<XFile> files) {
    final taken = <XFile>[];
    final folders = <Directory>[];
    final leftInPlace = <File>[];
    for (final file in files) {
      final source = File(file.path);
      Directory? folder;
      try {
        folder = source.parent.createTempSync('save_');
        final moved = source.renameSync(
          p.join(folder.path, p.basename(file.path)),
        );
        folders.add(folder);
        taken.add(XFile(moved.path, name: file.name, mimeType: file.mimeType));
      } on FileSystemException catch (e) {
        _log.warning('Could not move a file to save', error: e);
        _deleteUnused(folder);
        leftInPlace.add(source);
        taken.add(file);
      }
    }
    return TakenShareFiles._(taken, folders, leftInPlace);
  }

  /// The files to save, in the order given.
  final List<XFile> files;
  final List<Directory> _folders;
  final List<File> _leftInPlace;

  /// Deletes the files, once the save is over.
  Future<void> delete() async {
    for (final entity in <FileSystemEntity>[..._folders, ..._leftInPlace]) {
      try {
        if (await entity.exists()) await entity.delete(recursive: true);
      } on FileSystemException catch (e) {
        _log.warning('Could not delete a saved copy', error: e);
      }
    }
  }

  static void _deleteUnused(Directory? folder) {
    try {
      folder?.deleteSync();
    } on FileSystemException catch (e) {
      _log.warning('Could not delete an unused folder', error: e);
    }
  }
}
