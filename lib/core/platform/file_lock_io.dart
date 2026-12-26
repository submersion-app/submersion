import 'dart:io';

/// What asking the system for a file lock came to.
enum FileLockAnswer {
  /// This process has it, until its handle is closed or it ends, a crash
  /// included.
  taken,

  /// Another process has it.
  heldElsewhere,

  /// The file system has no locks, so there is none to wait for.
  unsupported,
}

/// What the systems answer when another process has the lock: `EAGAIN` (11 on
/// Linux, 35 on macOS), `EACCES` (13) and Windows' "lock violation" (33).
const _lockedElsewhere = {11, 13, 33, 35};

/// Takes the exclusive lock on [handle], unless another process has one on the
/// same file.
Future<FileLockAnswer> tryFileLock(RandomAccessFile handle) async {
  try {
    await handle.lock();
    return FileLockAnswer.taken;
  } on FileSystemException catch (e) {
    return _lockedElsewhere.contains(e.osError?.errorCode)
        ? FileLockAnswer.heldElsewhere
        : FileLockAnswer.unsupported;
  }
}
