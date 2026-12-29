import 'dart:io';

import 'package:submersion/core/platform/file_lock_io.dart';
import 'package:submersion/core/platform/host_platform.dart';

/// A folder of files that no longer matter once the app has ended, which
/// every running copy of the app writes to: on a computer the app can be
/// opened twice.
///
/// Each copy holds a shared lock on a file beside the folder for as long as
/// it uses it. Only a copy that can have the lock to itself is alone, and
/// only that one empties the folder. The system drops a lock when its process
/// ends, so what a crash left is still cleared. The lock's file stays:
/// removing it could take the lock from a copy that is just opening it.
///
/// A phone runs one copy, which needs no lock, and a folder whose file system
/// has none is treated the same way.
class SharedScratchFolder {
  /// This copy's lock, while it has one.
  RandomAccessFile? _lock;

  /// Starts using the folder at [path], emptied first unless another copy
  /// uses it.
  Future<void> join(String path) async {
    final lock = await _open(path);
    final answer = lock == null
        ? FileLockAnswer.unsupported
        : await tryFileLock(lock);
    if (answer != FileLockAnswer.heldElsewhere) await _empty(path);
    if (lock == null) return;
    if (answer == FileLockAnswer.unsupported) {
      await lock.close();
      return;
    }
    try {
      // Let go before it is shared: Windows does not turn one into the other.
      if (answer == FileLockAnswer.taken) await lock.unlock();
      // Waits while another copy that is starting empties the folder.
      await lock.lock(FileLock.blockingShared);
      _lock = lock;
    } on FileSystemException {
      await lock.close();
    }
  }

  /// Ends the use of the folder at [path], removed unless another copy uses
  /// it. Returns whether it was: if not, this copy's own files are the
  /// caller's to delete.
  Future<bool> leave(String path) async {
    final lock = _lock;
    _lock = null;
    if (lock == null) {
      await _empty(path);
      return true;
    }
    try {
      await lock.unlock();
      final alone = await tryFileLock(lock) != FileLockAnswer.heldElsewhere;
      if (alone) await _empty(path);
      return alone;
    } on FileSystemException {
      return false;
    } finally {
      await lock.close();
    }
  }

  static Future<RandomAccessFile?> _open(String path) async {
    if (HostPlatform.isIOS || HostPlatform.isAndroid) return null;
    try {
      final file = File('$path.lock');
      await file.parent.create(recursive: true);
      return await file.open(mode: FileMode.append);
    } on FileSystemException {
      return null;
    }
  }

  static Future<void> _empty(String path) async {
    try {
      final folder = Directory(path);
      if (await folder.exists()) await folder.delete(recursive: true);
    } on FileSystemException {
      // Cleared the next time the app starts.
    }
  }
}
