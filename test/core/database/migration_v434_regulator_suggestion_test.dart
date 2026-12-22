import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';

/// v434 adds `diver_settings.suggest_regulator_from_last_dive` (issue
/// #5569): whether choosing a cylinder size fills in the regulator last used
/// with it. Defaulted on with no backfill, so every existing diver keeps the
/// suggestion and the floor holds.
void main() {
  test('v434 is in the migration ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(434));
    expect(AppDatabase.migrationVersions, contains(434));
  });

  test('the new column kept the floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(434));
  });

  test('a fresh database has the column, defaulted on', () async {
    final db = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    addTearDown(db.close);

    final cols = await db
        .customSelect("PRAGMA table_info('diver_settings')")
        .get();
    final column = cols.firstWhere(
      (c) => c.read<String>('name') == 'suggest_regulator_from_last_dive',
    );
    expect(column.read<int>('notnull'), 1);
    expect(column.read<String>('dflt_value'), '1');
  });

  /// The rung and the beforeOpen backstop share one idempotent helper, so
  /// this holds whichever runs first; the ladder entry above pins the rung.
  test('an existing settings row upgrades to on', () async {
    final nativeDb = NativeDatabase.memory(
      setup: (rawDb) {
        rawDb.execute('PRAGMA user_version = 432');
        rawDb.execute('''
          CREATE TABLE diver_settings (
            id TEXT NOT NULL PRIMARY KEY,
            diver_id TEXT NOT NULL,
            created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL)
        ''');
        rawDb.execute(
          "INSERT INTO diver_settings (id, diver_id, created_at, updated_at) "
          "VALUES ('s1', 'd1', 0, 0)",
        );
      },
    );
    final db = AppDatabase(nativeDb);
    addTearDown(db.close);

    final row = await db
        .customSelect(
          'SELECT suggest_regulator_from_last_dive AS v '
          "FROM diver_settings WHERE id = 's1'",
        )
        .getSingle();
    expect(row.read<int>('v'), 1);
  });
}
