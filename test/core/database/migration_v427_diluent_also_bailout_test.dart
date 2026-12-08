import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v427: dive_plan_tanks.diluent_also_bailout, a plan's diluent
/// cylinder that is also the bailout (issue #5499). Additive, defaulting to
/// off, so the sync floor holds.
void main() {
  NativeDatabase dbAt(int version, {bool withColumn = false}) =>
      NativeDatabase.memory(
        setup: (rawDb) {
          rawDb.execute('PRAGMA user_version = $version');
          final extra = withColumn
              ? ', diluent_also_bailout INTEGER NOT NULL DEFAULT 0'
              : '';
          rawDb.execute(
            'CREATE TABLE dive_plan_tanks (id TEXT NOT NULL PRIMARY KEY, '
            'plan_id TEXT NOT NULL, role TEXT NOT NULL$extra)',
          );
          rawDb.execute(
            withColumn
                ? 'INSERT INTO dive_plan_tanks (id, plan_id, role, '
                      'diluent_also_bailout) '
                      "VALUES ('t1', 'p1', 'diluent', 1)"
                : 'INSERT INTO dive_plan_tanks (id, plan_id, role) '
                      "VALUES ('t1', 'p1', 'diluent')",
          );
        },
      );

  Future<Map<String, Object?>> stored(AppDatabase db) async =>
      (await db
              .customSelect(
                'SELECT role, diluent_also_bailout FROM dive_plan_tanks '
                "WHERE id = 't1'",
              )
              .getSingle())
          .data;

  test('v427 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(427));
    expect(AppDatabase.migrationVersions, contains(427));
  });

  test('this rung is additive and did not move the sync floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(427));
  });

  test('upgrading from v426 adds the flag, off, and keeps the row', () async {
    final db = AppDatabase(dbAt(426));
    addTearDown(db.close);
    expect(await stored(db), {'role': 'diluent', 'diluent_also_bailout': 0});
  });

  // The rung re-runs on a database that already gained the column, and the
  // beforeOpen backstop runs on every open: neither may reset the flag.
  for (final version in [426, 427]) {
    test(
      'a database at v$version already carrying the column keeps the flag',
      () async {
        final db = AppDatabase(dbAt(version, withColumn: true));
        addTearDown(db.close);
        expect(await stored(db), {
          'role': 'diluent',
          'diluent_also_bailout': 1,
        });
      },
    );
  }
}
