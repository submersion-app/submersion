import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v447: buddies.name_suffix, an optional label shown after a buddy's
/// name (issue #5795). Additive and nullable, so the sync floor holds.
void main() {
  NativeDatabase dbAt(int version, {bool withColumn = false}) =>
      NativeDatabase.memory(
        setup: (rawDb) {
          rawDb.execute('PRAGMA user_version = $version');
          final extra = withColumn ? ', name_suffix TEXT' : '';
          rawDb.execute(
            'CREATE TABLE buddies (id TEXT NOT NULL PRIMARY KEY, '
            'name TEXT NOT NULL$extra)',
          );
          rawDb.execute(
            withColumn
                ? 'INSERT INTO buddies (id, name, name_suffix) '
                      "VALUES ('b1', 'Test Buddy', 'Egypt')"
                : "INSERT INTO buddies (id, name) VALUES ('b1', 'Test Buddy')",
          );
        },
      );

  Future<Map<String, Object?>> row(AppDatabase db) async =>
      (await db
              .customSelect(
                "SELECT name, name_suffix FROM buddies WHERE id = 'b1'",
              )
              .getSingle())
          .data;

  test('v447 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(447));
    expect(AppDatabase.migrationVersions, contains(447));
  });

  test('this rung is additive and did not move the sync floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(447));
  });

  test(
    'upgrading from v446 adds the column, empty, and keeps the row',
    () async {
      final db = AppDatabase(dbAt(446));
      addTearDown(db.close);
      expect(await row(db), {'name': 'Test Buddy', 'name_suffix': null});
    },
  );

  for (final version in [446, 447]) {
    test(
      'a database at v$version already carrying the column keeps its suffix',
      () async {
        final db = AppDatabase(dbAt(version, withColumn: true));
        addTearDown(db.close);
        expect(await row(db), {'name': 'Test Buddy', 'name_suffix': 'Egypt'});
      },
    );
  }

  test(
    'beforeOpen re-adds the column to a current database missing it',
    () async {
      final db = AppDatabase(dbAt(AppDatabase.currentSchemaVersion));
      addTearDown(db.close);
      expect(await row(db), {'name': 'Test Buddy', 'name_suffix': null});
    },
  );
}
