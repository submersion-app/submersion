import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../../../../fixtures/sqlite_logbooks/shearwater_logbook.dart';

export '../../../../fixtures/sqlite_logbooks/shearwater_logbook.dart';

/// Creates a minimal Shearwater Cloud SQLite database as bytes.
///
/// This allows tests to run without the real fixture file (which is not
/// committed to git). The resulting bytes can be passed directly to
/// [ShearwaterDbReader.isShearwaterCloudDb] and [readDives].
Uint8List createShearwaterTestDb({
  List<ShearwaterTestDive> dives = const [],
  bool includeDiveDetails = true,
  bool includeLogData = true,
  bool includeDiveLogs = false,
  bool includeDiveLogRecords = false,
  bool includeGf99Column = true,
}) {
  // A directory of its own per fixture: a name built from the clock collides
  // with a fixture built in the same millisecond by another test process.
  final tempDir = Directory.systemTemp.createTempSync('sw_test_');
  try {
    final path = p.join(tempDir.path, 'fixture.db');
    final db = sqlite3.open(path);
    try {
      fillShearwaterLogbook(
        db,
        dives: dives,
        includeDiveDetails: includeDiveDetails,
        includeLogData: includeLogData,
        includeDiveLogs: includeDiveLogs,
        includeDiveLogRecords: includeDiveLogRecords,
        includeGf99Column: includeGf99Column,
      );
    } finally {
      db.close();
    }
    return File(path).readAsBytesSync();
  } finally {
    try {
      tempDir.deleteSync(recursive: true);
    } on FileSystemException {
      // Best-effort: never hide the fixture's own error behind cleanup.
    }
  }
}
