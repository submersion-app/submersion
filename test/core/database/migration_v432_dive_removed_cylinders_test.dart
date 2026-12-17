import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';

/// v432 adds `dives.removed_cylinders` (issue #5520): the cylinders the
/// diver removed, so a resync or re-parse does not add them back. Nullable
/// with no backfill: a dive's first resync or re-parse after the update
/// records what it finds, so every existing dive upgrades to no record and
/// the floor holds.
void main() {
  test('v432 is in the migration ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(432));
    expect(AppDatabase.migrationVersions, contains(432));
  });

  test('the new column kept the floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(432));
  });

  test('a fresh database has the column, nullable', () async {
    final db = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    addTearDown(db.close);

    final cols = await db.customSelect("PRAGMA table_info('dives')").get();
    final column = cols.firstWhere(
      (c) => c.read<String>('name') == 'removed_cylinders',
    );
    expect(column.read<int>('notnull'), 0);
    expect(column.read<String>('type'), 'TEXT');
  });

  /// The rung and the beforeOpen backstop share one idempotent helper, so
  /// this holds whichever runs first; the ladder entry above pins the rung.
  test('an existing dive upgrades to no record', () async {
    final nativeDb = NativeDatabase.memory(
      setup: (rawDb) {
        rawDb.execute('PRAGMA user_version = 430');
        rawDb.execute('''
          CREATE TABLE dives (
            id TEXT NOT NULL PRIMARY KEY,
            dive_date_time INTEGER NOT NULL,
            notes TEXT NOT NULL DEFAULT '',
            created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL)
        ''');
        rawDb.execute(
          "INSERT INTO dives (id, dive_date_time, created_at, updated_at) "
          "VALUES ('d1', 0, 0, 0)",
        );
      },
    );
    final db = AppDatabase(nativeDb);
    addTearDown(db.close);

    final row = await db
        .customSelect("SELECT removed_cylinders FROM dives WHERE id = 'd1'")
        .getSingle();
    expect(row.readNullable<String>('removed_cylinders'), isNull);
  });
}
