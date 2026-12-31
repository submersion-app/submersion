import 'dart:io';

import 'package:sqlite3/common.dart';

import 'package:submersion/core/platform/sqlite/raw_sqlite.dart';

/// Runs [action] while no other engine or process runs one on the lock file
/// at [path], or throws a [FileSystemException] after waiting [limit] for it.
///
/// The turn is a SQLite transaction. That one keeps apart two engines of one
/// process, which `RandomAccessFile.lock` does not on macOS and Linux, and it
/// is over when its owner is done or gone and never before, however long that
/// takes: a run held up in the middle (a laptop asleep, a breakpoint) still
/// has it afterwards. The file stays and holds nothing.
Future<T> inFileTurn<T>(
  String path,
  Future<T> Function() action, {
  required Duration limit,
}) async {
  final waited = Stopwatch()..start();
  final lock = _open(path);
  try {
    while (!_begin(lock, path)) {
      if (waited.elapsed >= limit) {
        throw FileSystemException('Another run did not give it back', path);
      }
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    return await action();
  } finally {
    // Ends the transaction as well.
    lock.close();
  }
}

CommonDatabase _open(String path) {
  try {
    return RawSqlite.open(path);
  } on SqliteException catch (e) {
    throw FileSystemException('Could not open it: ${e.message}', path);
  }
}

bool _begin(CommonDatabase lock, String path) {
  try {
    // No journal beside the file: nothing is ever written to it.
    lock
      ..execute('PRAGMA journal_mode = MEMORY')
      ..execute('BEGIN EXCLUSIVE');
    return true;
  } on SqliteException catch (e) {
    if (e.resultCode == SqlError.SQLITE_BUSY) return false;
    throw FileSystemException('Could not lock it: ${e.message}', path);
  }
}
