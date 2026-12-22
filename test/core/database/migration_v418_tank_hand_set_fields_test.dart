import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';

/// v418 adds `dive_tanks.hand_set_fields` (issue #5057): the cylinder values
/// the diver set by hand, which a re-parse keeps. Nullable with no backfill:
/// only edits saved after the update are marked, so every existing cylinder
/// upgrades to none marked and the floor holds.
void main() {
  test('v418 is in the migration ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(418));
    expect(AppDatabase.migrationVersions, contains(418));
  });

  test('the new column kept the floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(418));
  });

  test('a fresh database has the column, nullable', () async {
    final db = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    addTearDown(db.close);

    final cols = await db.customSelect("PRAGMA table_info('dive_tanks')").get();
    final column = cols.firstWhere(
      (c) => c.read<String>('name') == 'hand_set_fields',
    );
    expect(column.read<int>('notnull'), 0);
    expect(column.read<String>('type'), 'TEXT');
  });

  /// The rung and the beforeOpen backstop share one idempotent helper, so
  /// this holds whichever runs first; the ladder entry above pins the rung.
  test('an existing cylinder upgrades to nothing marked', () async {
    final nativeDb = NativeDatabase.memory(
      setup: (rawDb) {
        rawDb.execute('PRAGMA user_version = 417');
        rawDb.execute('''
          CREATE TABLE dives (
            id TEXT NOT NULL PRIMARY KEY,
            dive_date_time INTEGER NOT NULL,
            notes TEXT NOT NULL DEFAULT '',
            created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL)
        ''');
        rawDb.execute('''
          CREATE TABLE dive_tanks (
            id TEXT NOT NULL PRIMARY KEY,
            dive_id TEXT NOT NULL,
            o2_percent REAL NOT NULL DEFAULT 21,
            he_percent REAL NOT NULL DEFAULT 0,
            tank_order INTEGER NOT NULL DEFAULT 0)
        ''');
        rawDb.execute(
          "INSERT INTO dives (id, dive_date_time, created_at, updated_at) "
          "VALUES ('d1', 0, 0, 0)",
        );
        rawDb.execute(
          "INSERT INTO dive_tanks (id, dive_id) VALUES ('t1', 'd1')",
        );
      },
    );
    final db = AppDatabase(nativeDb);
    addTearDown(db.close);

    final row = await db
        .customSelect("SELECT hand_set_fields FROM dive_tanks WHERE id = 't1'")
        .getSingle();
    expect(row.readNullable<String>('hand_set_fields'), isNull);
  });
}
