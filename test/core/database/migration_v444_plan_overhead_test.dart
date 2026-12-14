import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v444: dive_plans.overhead_json, the overhead (cave) settings of an
/// open-circuit plan (issue #5534). Additive and nullable, so the sync floor
/// holds. Renumbered from 435, which main passed while it was open.
void main() {
  const stored = '{"v":1,"enabled":true}';

  NativeDatabase dbAt(int version, {bool withColumn = false}) =>
      NativeDatabase.memory(
        setup: (rawDb) {
          rawDb.execute('PRAGMA user_version = $version');
          final extra = withColumn ? ', overhead_json TEXT' : '';
          rawDb.execute(
            'CREATE TABLE dive_plans (id TEXT NOT NULL PRIMARY KEY, '
            'name TEXT NOT NULL$extra)',
          );
          rawDb.execute(
            withColumn
                ? 'INSERT INTO dive_plans (id, name, overhead_json) '
                      "VALUES ('p1', 'Cave', '$stored')"
                : "INSERT INTO dive_plans (id, name) VALUES ('p1', 'Cave')",
          );
        },
      );

  Future<Map<String, Object?>> row(AppDatabase db) async =>
      (await db
              .customSelect(
                "SELECT name, overhead_json FROM dive_plans WHERE id = 'p1'",
              )
              .getSingle())
          .data;

  test('v444 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(444));
    expect(AppDatabase.migrationVersions, contains(444));
    expect(AppDatabase.migrationVersions, isNot(contains(435)));
  });

  test('this rung is additive and did not move the sync floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(444));
  });

  test(
    'upgrading from v442 adds the column, empty, and keeps the row',
    () async {
      final db = AppDatabase(dbAt(442));
      addTearDown(db.close);
      expect(await row(db), {'name': 'Cave', 'overhead_json': null});
    },
  );

  for (final version in [442, 444]) {
    test(
      'a database at v$version already carrying the column keeps its settings',
      () async {
        final db = AppDatabase(dbAt(version, withColumn: true));
        addTearDown(db.close);
        expect(await row(db), {'name': 'Cave', 'overhead_json': stored});
      },
    );
  }
}
