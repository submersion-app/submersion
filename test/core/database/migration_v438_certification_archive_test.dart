import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';

/// v438 adds `certifications.is_archived` (issue #5601): a card the diver
/// keeps as a record that no longer warns or counts. Defaulted off with no
/// backfill, so every existing card stays active and the floor holds.
void main() {
  test('v438 is in the migration ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(438));
    expect(AppDatabase.migrationVersions, contains(438));
  });

  test('the new column kept the floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(438));
  });

  test('a fresh database has the column, defaulted off', () async {
    final db = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    addTearDown(db.close);

    final cols = await db
        .customSelect("PRAGMA table_info('certifications')")
        .get();
    final column = cols.firstWhere(
      (c) => c.read<String>('name') == 'is_archived',
    );
    expect(column.read<int>('notnull'), 1);
    expect(column.read<String>('dflt_value'), '0');
  });

  /// The rung and the beforeOpen backstop share one idempotent helper, so
  /// this holds whichever runs first; the ladder entry above pins the rung.
  test('an existing certification upgrades to active', () async {
    final nativeDb = NativeDatabase.memory(
      setup: (rawDb) {
        rawDb.execute('PRAGMA user_version = 436');
        rawDb.execute('''
          CREATE TABLE certifications (
            id TEXT NOT NULL PRIMARY KEY,
            name TEXT NOT NULL, agency TEXT NOT NULL,
            notes TEXT NOT NULL DEFAULT '',
            created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL)
        ''');
        rawDb.execute(
          "INSERT INTO certifications (id, name, agency, created_at, "
          "updated_at) VALUES ('c1', 'Open Water', 'padi', 0, 0)",
        );
      },
    );
    final db = AppDatabase(nativeDb);
    addTearDown(db.close);

    final row = await db
        .customSelect(
          "SELECT is_archived AS v FROM certifications WHERE id = 'c1'",
        )
        .getSingle();
    expect(row.read<int>('v'), 0);
  });
}
