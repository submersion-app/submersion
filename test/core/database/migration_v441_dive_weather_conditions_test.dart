import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v441: dives.weather_conditions, the weather conditions of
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

  test('v441 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(441));
    expect(AppDatabase.migrationVersions, contains(441));
  });

  test('the new column kept the floor', () {
    // The floor moved to 442 with trips without dates (#5287); this rung
    // still did not set it.
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(441));
  });

  test(
    'upgrading from v440 adds a null conditions and keeps the row',
    () async {
      final db = AppDatabase(dbAt(440));
      addTearDown(db.close);
      final row = await storedRow(db);
      expect(row.id, 'd1');
      expect(row.conditions, isNull);
    },
  );

  test('a database already carrying the column keeps its value', () async {
    final db = AppDatabase(dbAt(440, withColumn: true));
    addTearDown(db.close);
    expect((await storedRow(db)).conditions, '["fog"]');
  });
}
