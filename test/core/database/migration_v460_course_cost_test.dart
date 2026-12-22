import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v460: courses.cost and courses.cost_currency (issue #5912), what
/// the diver paid for a course and its ISO currency code. Nullable, no
/// backfill, so the sync floor holds.
void main() {
  NativeDatabase dbAt(int version, {bool withColumns = false}) =>
      NativeDatabase.memory(
        setup: (rawDb) {
          rawDb.execute('PRAGMA user_version = $version');
          rawDb.execute(
            'CREATE TABLE courses (id TEXT NOT NULL PRIMARY KEY, '
            'diver_id TEXT NOT NULL, name TEXT NOT NULL, '
            'agency TEXT NOT NULL, start_date INTEGER NOT NULL, '
            "notes TEXT NOT NULL DEFAULT '', created_at INTEGER NOT NULL, "
            'updated_at INTEGER NOT NULL'
            "${withColumns ? ', cost REAL, cost_currency TEXT' : ''})",
          );
          rawDb.execute(
            withColumns
                ? 'INSERT INTO courses (id, diver_id, name, agency, '
                      'start_date, created_at, updated_at, cost, '
                      'cost_currency) '
                      "VALUES ('k1', 'd1', 'Rescue', 'padi', 1, 1, 1, 450.5, "
                      "'EUR')"
                : 'INSERT INTO courses (id, diver_id, name, agency, '
                      'start_date, created_at, updated_at) '
                      "VALUES ('k1', 'd1', 'Rescue', 'padi', 1, 1, 1)",
          );
        },
      );

  Future<Map<String, Object?>> storedRow(AppDatabase db) async {
    final row = await db
        .customSelect('SELECT id, cost, cost_currency FROM courses')
        .getSingle();
    return row.data;
  }

  test('v460 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(460));
    expect(AppDatabase.migrationVersions, contains(460));
  });

  test('the new columns kept the floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(460));
  });

  test('upgrading from v459 adds null columns and keeps the row', () async {
    final db = AppDatabase(dbAt(459));
    addTearDown(db.close);
    final row = await storedRow(db);
    expect(row['id'], 'k1');
    expect(row['cost'], isNull);
    expect(row['cost_currency'], isNull);
  });

  test('a database already carrying the columns keeps its values', () async {
    final db = AppDatabase(dbAt(459, withColumns: true));
    addTearDown(db.close);
    final row = await storedRow(db);
    expect(row['cost'], 450.5);
    expect(row['cost_currency'], 'EUR');
  });
}
