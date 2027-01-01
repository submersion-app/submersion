import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v820: dive_computers gains is_backup (issue #6410), whether a merge
/// leaves out the cylinders only this computer lists. No existing computer
/// becomes a backup.
void main() {
  NativeDatabase dbAt(
    int version, {
    bool withColumn = false,
  }) => NativeDatabase.memory(
    setup: (rawDb) {
      rawDb.execute('PRAGMA user_version = $version');
      rawDb.execute(
        'CREATE TABLE dive_computers ('
        'id TEXT NOT NULL PRIMARY KEY, diver_id TEXT, '
        'name TEXT NOT NULL, dive_count INTEGER NOT NULL DEFAULT 0, '
        'is_favorite INTEGER NOT NULL DEFAULT 0, '
        "notes TEXT NOT NULL DEFAULT '', "
        'created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, '
        'hlc TEXT${withColumn ? ', is_backup INTEGER NOT NULL DEFAULT 0' : ''})',
      );
      rawDb.execute(
        'INSERT INTO dive_computers (id, name, created_at, updated_at) '
        "VALUES ('c1', 'My Perdix', 1, 1)",
      );
    },
  );

  test('v820 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(820));
    expect(AppDatabase.migrationVersions, contains(820));
    expect(
      AppDatabase.migrationStepCount(819),
      AppDatabase.migrationStepCount(820) + 1,
    );
  });

  test('the column is additive and did not move the sync floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(820));
  });

  test('upgrading from v790 marks no computer as a backup', () async {
    final db = AppDatabase(dbAt(790));
    addTearDown(db.close);
    final row = await db
        .customSelect('SELECT name, is_backup FROM dive_computers')
        .getSingle();
    expect(row.read<String>('name'), 'My Perdix');
    expect(row.read<bool>('is_backup'), isFalse);
  });

  test('a database already carrying the column is left alone', () async {
    final db = AppDatabase(dbAt(790, withColumn: true));
    addTearDown(db.close);
    final columns =
        (await db.customSelect("PRAGMA table_info('dive_computers')").get())
            .map((c) => c.read<String>('name'))
            .where((n) => n == 'is_backup');
    expect(columns, hasLength(1));
  });

  test('the backstop restores the column at v820', () async {
    final db = AppDatabase(dbAt(AppDatabase.currentSchemaVersion));
    addTearDown(db.close);
    final row = await db
        .customSelect('SELECT is_backup FROM dive_computers')
        .getSingle();
    expect(row.read<bool>('is_backup'), isFalse);
  });
}
