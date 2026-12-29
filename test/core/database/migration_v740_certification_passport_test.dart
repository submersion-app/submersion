import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';

/// v740 adds `certifications.show_in_passport`: whether the diver passport
/// shows a card. Defaulted on with no backfill, so every existing card stays
/// in the passport and the floor holds.
void main() {
  test('v740 is in the migration ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(740));
    expect(AppDatabase.migrationVersions, contains(740));
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(740));
  });

  test('a fresh database has the column, defaulted on', () async {
    final db = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    addTearDown(db.close);

    final cols = await db
        .customSelect("PRAGMA table_info('certifications')")
        .get();
    final column = cols.firstWhere(
      (c) => c.read<String>('name') == 'show_in_passport',
    );
    expect(column.read<int>('notnull'), 1);
    expect(column.read<String>('dflt_value'), '1');
  });

  test('an existing certification upgrades to shown', () async {
    final nativeDb = NativeDatabase.memory(
      setup: (rawDb) {
        rawDb.execute('PRAGMA user_version = 520');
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
          "SELECT show_in_passport AS v FROM certifications WHERE id = 'c1'",
        )
        .getSingle();
    expect(row.read<int>('v'), 1);
  });
}
