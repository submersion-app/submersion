import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';

NativeDatabase _dbAt802() {
  return NativeDatabase.memory(
    setup: (rawDb) {
      rawDb.execute('PRAGMA user_version = 802');
      rawDb.execute('''
        CREATE TABLE dives (
          id TEXT NOT NULL PRIMARY KEY,
          dive_date_time INTEGER NOT NULL,
          excluded_from_stats INTEGER NOT NULL DEFAULT 0,
          excluded_from_gas_stats INTEGER NOT NULL DEFAULT 0,
          is_planned INTEGER NOT NULL DEFAULT 0,
          is_draft INTEGER NOT NULL DEFAULT 0
        )
      ''');
      rawDb.execute(
        "INSERT INTO dives (id, dive_date_time) VALUES ('legacy', 0)",
      );
    },
  );
}

void main() {
  test('v803 adds recording validity and defaults old rows to valid', () async {
    final db = AppDatabase(_dbAt802());
    addTearDown(db.close);

    final row = await db
        .customSelect(
          'SELECT recording_validity FROM dives WHERE id = \'legacy\'',
        )
        .getSingle();
    expect(row.read<String>('recording_validity'), 'valid');
    expect(AppDatabase.migrationVersions, contains(803));
  });

  test('fresh databases also expose recording validity', () async {
    final db = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    addTearDown(db.close);

    final cols = await db.customSelect("PRAGMA table_info('dives')").get();
    expect(
      cols.map((row) => row.read<String>('name')),
      contains('recording_validity'),
    );
  });
}
