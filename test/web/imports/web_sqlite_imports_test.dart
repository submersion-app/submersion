@TestOn('browser')
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/common.dart';

import 'package:submersion/core/database/background_database_connection.dart';
import 'package:submersion/core/database/scratch_database.dart';
import 'package:submersion/features/universal_import/data/parsers/divemate_ddb_parser.dart';
import 'package:submersion/features/universal_import/data/parsers/divinglog_sqlite_parser.dart';
import 'package:submersion/features/universal_import/data/parsers/macdive_sqlite_parser.dart';
import 'package:submersion/features/universal_import/data/parsers/shearwater_cloud_parser.dart';
import 'package:submersion/features/universal_import/data/services/divemate_schema.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_db_reader.dart';
import 'package:submersion/features/universal_import/data/services/macdive_db_reader.dart';
import 'package:submersion/features/universal_import/data/services/shearwater_db_reader.dart';
import 'package:submersion/features/universal_import/data/services/sqlite_temp_copy.dart';

import '../../fixtures/sqlite_logbooks/divemate_logbook.dart';
import '../../fixtures/sqlite_logbooks/divinglog_logbook.dart';
import '../../fixtures/sqlite_logbooks/expectations.dart';
import '../../fixtures/sqlite_logbooks/macdive_logbook.dart';
import '../../fixtures/sqlite_logbooks/shearwater_logbook.dart';
import '../web_test_assets.dart';

/// Other apps' databases read in a page's memory (issue #4165), held to the
/// expectations sqlite_logbook_imports_test.dart holds an installed app to.
void main() {
  final previousAssetBase = BackgroundDatabaseConnection.assetBase;
  setUpAll(() {
    BackgroundDatabaseConnection.assetBase = kWebTestAssetBase;
  });
  tearDownAll(() {
    BackgroundDatabaseConnection.assetBase = previousAssetBase;
  });

  Future<Uint8List> image(void Function(CommonDatabase db) fill) =>
      withScratchDatabase((db) async => fill(db));

  test('Shearwater Cloud', () async {
    final bytes = await image(
      (db) => fillShearwaterLogbook(db, dives: shearwaterDives),
    );

    final tables = await ShearwaterDbReader.probeSqliteTableNames(bytes);
    expect(ShearwaterDbReader.matchesTables(tables), isTrue);
    expectShearwaterLogbook(await ShearwaterCloudParser().parse(bytes));
  });

  test('MacDive, saved in WAL mode as macOS apps save theirs', () async {
    final bytes = await image(fillMacDiveLogbook);
    // Bytes 18 and 19 of a SQLite header are 2 for a database in WAL mode.
    bytes[18] = 2;
    bytes[19] = 2;

    final tables = await ShearwaterDbReader.probeSqliteTableNames(bytes);
    expect(MacDiveDbReader.matchesTables(tables), isTrue);
    expectMacDiveLogbook(await const MacDiveSqliteParser().parse(bytes));
    expect(bytes[18], 2, reason: "the picked file's bytes are not changed");
  });

  test('Diving Log', () async {
    final bytes = await image(fillDivingLogLogbook);

    final tables = await ShearwaterDbReader.probeSqliteTableNames(bytes);
    expect(DivingLogDbReader.matchesTables(tables), isTrue);
    expect(await DiveMateSchema.isDiveMateDb(bytes), isFalse);
    expectDivingLogLogbook(await const DivingLogSqliteParser().parse(bytes));
  });

  test('DiveMate', () async {
    final bytes = await image(fillDiveMateLogbook);

    expect(await DiveMateSchema.isDiveMateDb(bytes), isTrue);
    expectDiveMateLogbook(await const DiveMateDdbParser().parse(bytes));
  });

  test('a file cut short inside its header matches no app', () async {
    final whole = await image(fillMacDiveLogbook);

    expect(
      await ShearwaterDbReader.probeSqliteTableNames(
        Uint8List.sublistView(whole, 0, 16),
      ),
      isEmpty,
    );
  });

  test('a damaged database fails rather than reading as empty', () async {
    final whole = await image(fillMacDiveLogbook);
    final damaged = Uint8List.fromList(whole)
      ..fillRange(100, whole.length, 0xff);

    await expectLater(
      withTempSqliteCopy(
        damaged,
        prefix: 'damaged_',
        body: (db) => db.select('SELECT name FROM sqlite_master').length,
      ),
      throwsA(isA<SqliteException>()),
    );
  });
}
