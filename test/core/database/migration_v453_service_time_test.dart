import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v453: service_records.service_time_minutes, a service's optional
/// wall-clock time of day (issue #5851). Additive and nullable, so the sync
/// floor holds.
void main() {
  NativeDatabase dbAt(int version, {bool withColumn = false}) =>
      NativeDatabase.memory(
        setup: (rawDb) {
          rawDb.execute('PRAGMA user_version = $version');
          final extra = withColumn ? ', service_time_minutes INTEGER' : '';
          rawDb.execute(
            'CREATE TABLE service_records (id TEXT NOT NULL PRIMARY KEY, '
            'equipment_id TEXT NOT NULL, service_category TEXT NOT NULL, '
            'service_date INTEGER NOT NULL$extra)',
          );
          rawDb.execute(
            withColumn
                ? 'INSERT INTO service_records (id, equipment_id, '
                      'service_category, service_date, service_time_minutes) '
                      "VALUES ('r1', 'e1', 'annual', 1000, 750)"
                : 'INSERT INTO service_records (id, equipment_id, '
                      'service_category, service_date) '
                      "VALUES ('r1', 'e1', 'annual', 1000)",
          );
        },
      );

  Future<Map<String, Object?>> row(AppDatabase db) async =>
      (await db
              .customSelect(
                'SELECT service_date, service_time_minutes '
                "FROM service_records WHERE id = 'r1'",
              )
              .getSingle())
          .data;

  test('v453 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(453));
    expect(AppDatabase.migrationVersions, contains(453));
  });

  test('this rung is additive and did not move the sync floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(453));
  });

  test(
    'upgrading from v447 adds the column, empty, and keeps the row',
    () async {
      final db = AppDatabase(dbAt(447));
      addTearDown(db.close);
      expect(await row(db), {
        'service_date': 1000,
        'service_time_minutes': null,
      });
    },
  );

  for (final version in [447, 452]) {
    test(
      'a database at v$version already carrying the column keeps its time',
      () async {
        final db = AppDatabase(dbAt(version, withColumn: true));
        addTearDown(db.close);
        expect(await row(db), {
          'service_date': 1000,
          'service_time_minutes': 750,
        });
      },
    );
  }

  test(
    'beforeOpen re-adds the column to a current database missing it',
    () async {
      final db = AppDatabase(dbAt(AppDatabase.currentSchemaVersion));
      addTearDown(db.close);
      expect(await row(db), {
        'service_date': 1000,
        'service_time_minutes': null,
      });
    },
  );
}
