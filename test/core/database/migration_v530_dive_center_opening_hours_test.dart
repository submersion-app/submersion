import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v530: dive_centers.opening_hours (issue #4667), when a center is
/// open, as JSON. Nullable, no backfill, so the sync floor holds.
void main() {
  NativeDatabase dbAt(int version, {bool withColumn = false}) =>
      NativeDatabase.memory(
        setup: (rawDb) {
          rawDb.execute('PRAGMA user_version = $version');
          rawDb.execute(
            'CREATE TABLE dive_centers (id TEXT NOT NULL PRIMARY KEY, '
            'name TEXT NOT NULL, fill_opens_at INTEGER, '
            'fill_closes_at INTEGER, created_at INTEGER NOT NULL, '
            'updated_at INTEGER NOT NULL'
            "${withColumn ? ', opening_hours TEXT' : ''})",
          );
          rawDb.execute(
            'INSERT INTO dive_centers (id, name, fill_opens_at, '
            'fill_closes_at, created_at, updated_at) '
            "VALUES ('c1', 'Reef Divers', 480, 1020, 1, 1)",
          );
          if (withColumn) {
            rawDb.execute(
              "UPDATE dive_centers SET opening_hours = '{\"v\":1}'",
            );
          }
        },
      );

  Future<Map<String, Object?>> storedRow(AppDatabase db) async =>
      (await db
              .customSelect(
                'SELECT id, fill_opens_at, fill_closes_at, opening_hours '
                'FROM dive_centers',
              )
              .getSingle())
          .data;

  test('v530 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(530));
    expect(AppDatabase.migrationVersions, contains(530));
  });

  test('the new column kept the floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(530));
  });

  test('upgrading adds a null column and keeps the fill hours', () async {
    final db = AppDatabase(dbAt(465));
    addTearDown(db.close);
    expect(await storedRow(db), {
      'id': 'c1',
      'fill_opens_at': 480,
      'fill_closes_at': 1020,
      'opening_hours': null,
    });
  });

  test('a database already carrying the column keeps its hours', () async {
    final db = AppDatabase(dbAt(465, withColumn: true));
    addTearDown(db.close);
    expect((await storedRow(db))['opening_hours'], '{"v":1}');
  });
}
