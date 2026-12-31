import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v428: dive_plans.annotations_json, notes pinned to points of a
/// plan's profile (issue #3533). Additive and nullable, so the sync floor
/// holds.
void main() {
  const stored = '[{"id":"a","t":60,"d":6,"tag":"T"}]';

  NativeDatabase dbAt(int version, {bool withColumn = false}) =>
      NativeDatabase.memory(
        setup: (rawDb) {
          rawDb.execute('PRAGMA user_version = $version');
          final extra = withColumn ? ', annotations_json TEXT' : '';
          rawDb.execute(
            'CREATE TABLE dive_plans (id TEXT NOT NULL PRIMARY KEY, '
            'name TEXT NOT NULL$extra)',
          );
          rawDb.execute(
            withColumn
                ? 'INSERT INTO dive_plans (id, name, annotations_json) '
                      "VALUES ('p1', 'Cave', '$stored')"
                : "INSERT INTO dive_plans (id, name) VALUES ('p1', 'Cave')",
          );
        },
      );

  Future<Map<String, Object?>> row(AppDatabase db) async =>
      (await db
              .customSelect(
                "SELECT name, annotations_json FROM dive_plans WHERE id = 'p1'",
              )
              .getSingle())
          .data;

  test('v428 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(428));
    expect(AppDatabase.migrationVersions, contains(428));
  });

  test('this rung is additive and did not move the sync floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(428));
  });

  test(
    'upgrading from v427 adds the column, empty, and keeps the row',
    () async {
      final db = AppDatabase(dbAt(427));
      addTearDown(db.close);
      expect(await row(db), {'name': 'Cave', 'annotations_json': null});
    },
  );

  for (final version in [427, 428]) {
    test(
      'a database at v$version already carrying the column keeps its notes',
      () async {
        final db = AppDatabase(dbAt(version, withColumn: true));
        addTearDown(db.close);
        expect(await row(db), {'name': 'Cave', 'annotations_json': stored});
      },
    );
  }
}
