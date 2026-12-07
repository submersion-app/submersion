import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v416 (issue #1713): `equipment_service_status.soonest_due_date`,
/// the earliest dated clock of each item, which the "due within N days"
/// filter reads. A local cache column, nullable, no backfill: the engine
/// rewrites the cache, so the floor holds.
void main() {
  NativeDatabase dbAt(int version, {bool withColumn = false}) =>
      NativeDatabase.memory(
        setup: (rawDb) {
          rawDb.execute('PRAGMA user_version = $version');
          rawDb.execute(
            'CREATE TABLE equipment (id TEXT NOT NULL PRIMARY KEY, '
            'name TEXT NOT NULL)',
          );
          rawDb.execute("INSERT INTO equipment (id, name) VALUES ('e1', 'r')");
          final extra = withColumn ? ', soonest_due_date INTEGER' : '';
          rawDb.execute(
            'CREATE TABLE equipment_service_status (equipment_id TEXT NOT '
            'NULL PRIMARY KEY REFERENCES equipment (id) ON DELETE CASCADE, '
            'severity TEXT NOT NULL, due_date INTEGER, computed_at INTEGER '
            'NOT NULL$extra)',
          );
          rawDb.execute(
            withColumn
                ? 'INSERT INTO equipment_service_status (equipment_id, '
                      "severity, computed_at, soonest_due_date) VALUES ('e1', "
                      "'dueSoon', 1, 42)"
                : 'INSERT INTO equipment_service_status (equipment_id, '
                      "severity, computed_at) VALUES ('e1', 'dueSoon', 1)",
          );
        },
      );

  Future<Map<String, Object?>> stored(AppDatabase db) async =>
      (await db
              .customSelect(
                'SELECT severity, soonest_due_date '
                'FROM equipment_service_status',
              )
              .getSingle())
          .data;

  test('v416 is in the ladder and keeps the floor', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(416));
    expect(AppDatabase.migrationVersions, contains(416));
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(416));
  });

  test('upgrading from v415 adds a null soonest_due_date', () async {
    final db = AppDatabase(dbAt(415));
    addTearDown(db.close);
    expect(await stored(db), {'severity': 'dueSoon', 'soonest_due_date': null});
  });

  test('a database already carrying the column keeps its value', () async {
    final db = AppDatabase(dbAt(415, withColumn: true));
    addTearDown(db.close);
    expect(await stored(db), {'severity': 'dueSoon', 'soonest_due_date': 42});
  });
}
