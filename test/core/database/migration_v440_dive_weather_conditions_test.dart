import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v440: dives.weather_conditions, the weather conditions of
/// a dive (issue #5578). Nullable, no backfill, so the sync floor holds.
void main() {
  NativeDatabase dbAt(int version, {bool withColumn = false}) =>
      NativeDatabase.memory(
        setup: (rawDb) {
          rawDb.execute('PRAGMA user_version = $version');
          rawDb.execute(
            'CREATE TABLE dives (id TEXT NOT NULL PRIMARY KEY'
            "${withColumn ? ', weather_conditions TEXT' : ''})",
          );
          rawDb.execute(
            withColumn
                ? 'INSERT INTO dives (id, weather_conditions) '
                      "VALUES ('d1', '[\"fog\"]')"
                : "INSERT INTO dives (id) VALUES ('d1')",
          );
        },
      );

  Future<({String id, String? conditions})> storedRow(AppDatabase db) async {
    final row = await db
        .customSelect('SELECT id, weather_conditions FROM dives')
        .getSingle();
    return (
      id: row.read<String>('id'),
      conditions: row.readNullable<String>('weather_conditions'),
    );
  }

  test('v440 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(440));
    expect(AppDatabase.migrationVersions, contains(440));
  });

  test('the new column kept the floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, lessThan(440));
  });

  test(
    'upgrading from v439 adds a null conditions and keeps the row',
    () async {
      final db = AppDatabase(dbAt(439));
      addTearDown(db.close);
      final row = await storedRow(db);
      expect(row.id, 'd1');
      expect(row.conditions, isNull);
    },
  );

  test('a database already carrying the column keeps its value', () async {
    final db = AppDatabase(dbAt(439, withColumn: true));
    addTearDown(db.close);
    expect((await storedRow(db)).conditions, '["fog"]');
  });
}
