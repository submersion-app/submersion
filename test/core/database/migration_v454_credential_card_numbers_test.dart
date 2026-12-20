import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v454: certifications.credential_card_numbers (issue #5734), the
/// card numbers of a card's extra credentials as a JSON object keyed by
/// agency id. Nullable, no backfill, so the sync floor holds.
void main() {
  NativeDatabase dbAt(int version, {bool withColumn = false}) =>
      NativeDatabase.memory(
        setup: (rawDb) {
          rawDb.execute('PRAGMA user_version = $version');
          rawDb.execute(
            'CREATE TABLE certifications (id TEXT NOT NULL PRIMARY KEY, '
            'name TEXT NOT NULL, agency TEXT NOT NULL, '
            'additional_credentials TEXT'
            "${withColumn ? ', credential_card_numbers TEXT' : ''})",
          );
          rawDb.execute(
            withColumn
                ? 'INSERT INTO certifications (id, name, agency, '
                      'credential_card_numbers) '
                      "VALUES ('c1', 'DTSA*', 'vdst', "
                      '\'{"cmas":"GER/F00-1"}\')'
                : 'INSERT INTO certifications (id, name, agency) '
                      "VALUES ('c1', 'DTSA*', 'vdst')",
          );
        },
      );

  Future<Map<String, Object?>> storedRow(AppDatabase db) async {
    final row = await db
        .customSelect('SELECT id, credential_card_numbers FROM certifications')
        .getSingle();
    return row.data;
  }

  test('v454 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(454));
    expect(AppDatabase.migrationVersions, contains(454));
  });

  test('the new column kept the floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(454));
  });

  test('upgrading from v443 adds a null column and keeps the row', () async {
    final db = AppDatabase(dbAt(443));
    addTearDown(db.close);
    final row = await storedRow(db);
    expect(row['id'], 'c1');
    expect(row['credential_card_numbers'], isNull);
  });

  test('a database already carrying the column keeps its value', () async {
    final db = AppDatabase(dbAt(443, withColumn: true));
    addTearDown(db.close);
    final row = await storedRow(db);
    expect(row['credential_card_numbers'], '{"cmas":"GER/F00-1"}');
  });
}
