import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import 'package:submersion/features/universal_import/data/parsers/divemate_ddb_parser.dart';
import 'package:submersion/features/universal_import/data/parsers/divinglog_sqlite_parser.dart';
import 'package:submersion/features/universal_import/data/parsers/macdive_sqlite_parser.dart';
import 'package:submersion/features/universal_import/data/parsers/shearwater_cloud_parser.dart';

import '../../../../fixtures/sqlite_logbooks/divemate_logbook.dart';
import '../../../../fixtures/sqlite_logbooks/divinglog_logbook.dart';
import '../../../../fixtures/sqlite_logbooks/expectations.dart';
import '../../../../fixtures/sqlite_logbooks/macdive_logbook.dart';
import '../../../../fixtures/sqlite_logbooks/shearwater_logbook.dart';

/// The installed apps' half of test/web/imports/web_sqlite_imports_test.dart:
/// the same logbooks, held to the same expectations.
void main() {
  Uint8List image(void Function(Database db) fill) {
    final dir = Directory.systemTemp.createTempSync('sqlite_logbooks_');
    try {
      final path = p.join(dir.path, 'logbook.db');
      final db = sqlite3.open(path);
      try {
        fill(db);
      } finally {
        db.close();
      }
      return File(path).readAsBytesSync();
    } finally {
      dir.deleteSync(recursive: true);
    }
  }

  test('Shearwater Cloud', () async {
    expectShearwaterLogbook(
      await ShearwaterCloudParser().parse(
        image((db) => fillShearwaterLogbook(db, dives: shearwaterDives)),
      ),
    );
  });

  test('MacDive', () async {
    expectMacDiveLogbook(
      await const MacDiveSqliteParser().parse(image(fillMacDiveLogbook)),
    );
  });

  test('Diving Log', () async {
    expectDivingLogLogbook(
      await const DivingLogSqliteParser().parse(image(fillDivingLogLogbook)),
    );
  });

  test('DiveMate', () async {
    expectDiveMateLogbook(
      await const DiveMateDdbParser().parse(image(fillDiveMateLogbook)),
    );
  });
}
