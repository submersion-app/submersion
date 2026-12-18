import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v447: diver_settings gains marine_life_naming_level, how readily
/// marine life identification suggests a species (issue #5844). It was a
/// per-device preference, so two synced devices counted different species to
/// review. Nullable with no backfill: null means the diver has never chosen,
/// and reads as the default level.
void main() {
  NativeDatabase dbAt(int version, {bool withColumn = false}) =>
      NativeDatabase.memory(
        setup: (rawDb) {
          rawDb.execute('PRAGMA user_version = $version');
          final extra = withColumn ? ', marine_life_naming_level TEXT' : '';
          rawDb.execute(
            'CREATE TABLE diver_settings (id TEXT NOT NULL PRIMARY KEY, '
            'diver_id TEXT NOT NULL$extra)',
          );
          rawDb.execute(
            withColumn
                ? 'INSERT INTO diver_settings '
                      '(id, diver_id, marine_life_naming_level) '
                      "VALUES ('s1', 'd1', 'surer')"
                : "INSERT INTO diver_settings (id, diver_id) "
                      "VALUES ('s1', 'd1')",
          );
        },
      );

  Future<String?> level(AppDatabase db) async =>
      (await db
              .customSelect(
                'SELECT marine_life_naming_level FROM diver_settings',
              )
              .getSingle())
          .read<String?>('marine_life_naming_level');

  test('v447 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(447));
    expect(AppDatabase.migrationVersions, contains(447));
    expect(
      AppDatabase.migrationStepCount(446),
      AppDatabase.migrationStepCount(447) + 1,
    );
  });

  test('the column is additive and did not move the sync floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(447));
  });

  test('upgrading from v446 adds the column, unset', () async {
    final db = AppDatabase(dbAt(446));
    addTearDown(db.close);
    expect(await level(db), isNull);
  });

  test('beforeOpen heals a database already at v447 that lacks it', () async {
    final db = AppDatabase(dbAt(447));
    addTearDown(db.close);
    expect(await level(db), isNull);
  });

  for (final version in [446, 447]) {
    test(
      'a database at v$version already carrying the column keeps its level',
      () async {
        final db = AppDatabase(dbAt(version, withColumn: true));
        addTearDown(db.close);
        expect(await level(db), 'surer');
      },
    );
  }
}
