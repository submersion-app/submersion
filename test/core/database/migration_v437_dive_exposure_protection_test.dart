import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v437: dives.exposure_protection, the exposure protection worn on
/// a dive (issue #5144). Nullable, no backfill, so the sync floor holds.
void main() {
  NativeDatabase dbAt(int version, {bool withColumn = false}) =>
      NativeDatabase.memory(
        setup: (rawDb) {
          rawDb.execute('PRAGMA user_version = $version');
          rawDb.execute(
            'CREATE TABLE dives (id TEXT NOT NULL PRIMARY KEY'
            "${withColumn ? ', exposure_protection TEXT' : ''})",
          );
          rawDb.execute(
            withColumn
                ? 'INSERT INTO dives (id, exposure_protection) '
                      "VALUES ('d1', 'semiDry')"
                : "INSERT INTO dives (id) VALUES ('d1')",
          );
        },
      );

  Future<({String id, String? protection})> storedRow(AppDatabase db) async {
    final row = await db
        .customSelect('SELECT id, exposure_protection FROM dives')
        .getSingle();
    return (
      id: row.read<String>('id'),
      protection: row.readNullable<String>('exposure_protection'),
    );
  }

  test('v437 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(437));
    expect(AppDatabase.migrationVersions, contains(437));
  });

  test('the new column kept the floor', () {
    // The floor moved to 442 with trips without dates (#5287); this rung
    // still did not move it.
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(437));
  });

  test(
    'upgrading from v436 adds a null protection and keeps the row',
    () async {
      final db = AppDatabase(dbAt(436));
      addTearDown(db.close);
      final row = await storedRow(db);
      expect(row.id, 'd1');
      expect(row.protection, isNull);
    },
  );

  test('a database already carrying the column keeps its value', () async {
    final db = AppDatabase(dbAt(436, withColumn: true));
    addTearDown(db.close);
    expect((await storedRow(db)).protection, 'semiDry');
  });
}
