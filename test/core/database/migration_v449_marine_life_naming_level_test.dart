import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v449: diver_settings gains marine_life_naming_level, how readily
/// marine life identification suggests a species (issue #5844). It was a
/// per-device preference, so two synced devices counted different species to
/// review. Nullable with no backfill: null means the diver has never chosen,
/// and reads as the default level. Numbered 449: main holds 447 (#5795) and
/// open work (#5836) claims 448.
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

  // The clock the level syncs under (SyncFactGroups.diverSettingsNamingLevel).
  Future<String?> levelClock(AppDatabase db) async =>
      (await db
              .customSelect(
                'SELECT marine_life_naming_level_hlc FROM diver_settings',
              )
              .getSingle())
          .read<String?>('marine_life_naming_level_hlc');

  test('v449 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(449));
    expect(AppDatabase.migrationVersions, contains(449));
    expect(
      AppDatabase.migrationStepCount(448),
      AppDatabase.migrationStepCount(449) + 1,
    );
  });

  test('the column is additive and did not move the sync floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(449));
  });

  test('upgrading from v447 adds the level and its clock, unset', () async {
    final db = AppDatabase(dbAt(447));
    addTearDown(db.close);
    expect(await level(db), isNull);
    expect(await levelClock(db), isNull);
  });

  test('beforeOpen heals a database already at v449 that lacks them', () async {
    final db = AppDatabase(dbAt(449));
    addTearDown(db.close);
    expect(await level(db), isNull);
    expect(await levelClock(db), isNull);
  });

  for (final version in [447, 449]) {
    test(
      'a database at v$version already carrying the column keeps its level',
      () async {
        final db = AppDatabase(dbAt(version, withColumn: true));
        addTearDown(db.close);
        expect(await level(db), 'surer');
        // A database a build without the clock wrote gains it, unset.
        expect(await levelClock(db), isNull);
      },
    );
  }
}
