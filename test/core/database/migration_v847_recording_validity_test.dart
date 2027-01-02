import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';

NativeDatabase _dbAt846() {
  return NativeDatabase.memory(
    setup: (rawDb) {
      rawDb.execute('PRAGMA user_version = 846');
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
  test('v847 adds recording validity and defaults old rows to valid', () async {
    final db = AppDatabase(_dbAt846());
    addTearDown(db.close);

    final row = await db
        .customSelect(
          'SELECT recording_validity FROM dives WHERE id = \'legacy\'',
        )
        .getSingle();
    expect(row.read<String>('recording_validity'), 'valid');
    expect(AppDatabase.migrationVersions, contains(847));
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

  test('upgrades a populated on-disk v840 database and persists v847', () async {
    final directory = await Directory.systemTemp.createTemp('submersion-v847-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/database.sqlite');
    final seeded = NativeDatabase(
      file,
      setup: (rawDb) {
        registerAppSqlFunctions(rawDb);
        rawDb.execute('PRAGMA user_version = 840');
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
          "INSERT INTO dives (id, dive_date_time) VALUES ('populated', 42)",
        );
      },
    );
    final db = AppDatabase(seeded);
    final row = await db
        .customSelect(
          'SELECT dive_date_time, recording_validity FROM dives '
          "WHERE id = 'populated'",
        )
        .getSingle();
    expect(row.read<int>('dive_date_time'), 42);
    expect(row.read<String>('recording_validity'), 'valid');
    await db.close();

    final reopened = AppDatabase(
      NativeDatabase(file, setup: registerAppSqlFunctions),
    );
    addTearDown(reopened.close);
    final version = await reopened
        .customSelect('PRAGMA user_version')
        .getSingle();
    expect(version.read<int>('user_version'), 847);
    final persisted = await reopened
        .customSelect(
          'SELECT dive_date_time, recording_validity FROM dives '
          "WHERE id = 'populated'",
        )
        .getSingle();
    expect(persisted.read<int>('dive_date_time'), 42);
    expect(persisted.read<String>('recording_validity'), 'valid');
  });
}
