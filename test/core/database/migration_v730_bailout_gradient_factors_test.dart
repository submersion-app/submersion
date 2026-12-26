import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v730: the bailout's gradient factors on `diver_settings` and
/// `dive_plans` (issue #5924). No backfill, so the sync floor holds.
void main() {
  NativeDatabase dbAt(
    int version, {
    bool withColumns = false,
  }) => NativeDatabase.memory(
    setup: (rawDb) {
      rawDb.execute('PRAGMA user_version = $version');
      rawDb.execute(
        'CREATE TABLE diver_settings (id TEXT NOT NULL PRIMARY KEY, '
        'diver_id TEXT NOT NULL${withColumns ? ', '
                  'planner_bailout_gf_enabled INTEGER NOT NULL DEFAULT 0, '
                  'planner_bailout_gf_low INTEGER NOT NULL DEFAULT 100, '
                  'planner_bailout_gf_high INTEGER NOT NULL DEFAULT 100' : ''})',
      );
      rawDb.execute(
        'CREATE TABLE dive_plans (id TEXT NOT NULL PRIMARY KEY, '
        'name TEXT NOT NULL${withColumns ? ', bailout_gf_low INTEGER, '
                  'bailout_gf_high INTEGER' : ''})',
      );
      rawDb.execute(
        withColumns
            ? "INSERT INTO diver_settings VALUES ('s1', 'd1', 1, 80, 90)"
            : "INSERT INTO diver_settings VALUES ('s1', 'd1')",
      );
      rawDb.execute(
        withColumns
            ? "INSERT INTO dive_plans VALUES ('p1', 'Plan', 85, 95)"
            : "INSERT INTO dive_plans VALUES ('p1', 'Plan')",
      );
    },
  );

  Future<List<Object?>> stored(AppDatabase db) async {
    final settings = await db
        .customSelect(
          'SELECT planner_bailout_gf_enabled, planner_bailout_gf_low, '
          'planner_bailout_gf_high FROM diver_settings',
        )
        .getSingle();
    final plan = await db
        .customSelect('SELECT bailout_gf_low, bailout_gf_high FROM dive_plans')
        .getSingle();
    return [...settings.data.values, ...plan.data.values];
  }

  test('v730 is in the ladder and keeps the floor', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(730));
    expect(AppDatabase.migrationVersions, contains(730));
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(730));
  });

  test('upgrading from v700 leaves every bailout on the normal GF', () async {
    final db = AppDatabase(dbAt(700));
    addTearDown(db.close);
    expect(await stored(db), [0, 100, 100, null, null]);
  });

  test('a database already carrying the columns keeps its values', () async {
    final db = AppDatabase(dbAt(700, withColumns: true));
    addTearDown(db.close);
    expect(await stored(db), [1, 80, 90, 85, 95]);
  });
}
