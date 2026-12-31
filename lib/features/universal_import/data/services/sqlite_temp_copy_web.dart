import 'dart:typed_data';

import 'package:sqlite3/common.dart';

import 'package:submersion/core/database/database_image_header.dart';
import 'package:submersion/core/database/scratch_database.dart';

/// Opens [bytes] read-only from the page's memory and runs [body].
///
/// A logbook saved in WAL mode, as macOS apps save theirs, is read as if it
/// were not: the memory file system has no shared memory for WAL to use. The
/// log is a separate file the user did not pick, so nothing more is lost here
/// than on a phone or computer.
///
/// [prefix] names the native copy's folder and means nothing here. [body]
/// must be synchronous: the database is closed as soon as it returns.
Future<T> withTempSqliteCopy<T>(
  Uint8List bytes, {
  required String prefix,
  required T Function(CommonDatabase db) body,
}) => readScratchImage(withRollbackJournal(bytes), (db) {
  final result = body(db);
  assert(result is! Future, 'body must not be async; the db closes first');
  return result;
});
