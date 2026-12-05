import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v415: the seamarks and NOAA chart overlay switches every map shows
/// (issue #5356): `map_seamarks` and `map_noaa_charts`. Defaulted off, no
/// backfill, so the sync floor holds.
void main() {
  NativeDatabase dbAt(int version, {bool withColumns = false}) =>
      NativeDatabase.memory(
        setup: (rawDb) {
          rawDb.execute('PRAGMA user_version = $version');
          final extra = withColumns
              ? ', map_seamarks INTEGER NOT NULL DEFAULT 0, '
                    'map_noaa_charts INTEGER NOT NULL DEFAULT 0'
              : '';
          rawDb.execute(
            'CREATE TABLE diver_settings (id TEXT NOT NULL PRIMARY KEY, '
            'diver_id TEXT NOT NULL$extra)',
          );
          rawDb.execute(
            withColumns
                ? 'INSERT INTO diver_settings (id, diver_id, map_seamarks, '
                      "map_noaa_charts) VALUES ('s1', 'd1', 1, 1)"
                : "INSERT INTO diver_settings (id, diver_id) "
                      "VALUES ('s1', 'd1')",
          );
        },
      );

  Future<Map<String, Object?>> stored(AppDatabase db) async =>
      (await db
              .customSelect(
                'SELECT map_seamarks, map_noaa_charts FROM diver_settings',
              )
              .getSingle())
          .data;

  test('v415 is in the ladder and keeps the floor', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(415));
    expect(AppDatabase.migrationVersions, contains(415));
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(415));
  });

  test('upgrading from v411 adds both switches off', () async {
    final db = AppDatabase(dbAt(411));
    addTearDown(db.close);
    expect(await stored(db), {'map_seamarks': 0, 'map_noaa_charts': 0});
  });

  test('the upgraded columns are booleans', () async {
    final db = AppDatabase(dbAt(411));
    addTearDown(db.close);
    await stored(db);
    for (final column in ['map_seamarks', 'map_noaa_charts']) {
      await expectLater(
        db.customStatement('UPDATE diver_settings SET $column = 2'),
        throwsA(anything),
      );
    }
  });

  test('a database already carrying the columns keeps its values', () async {
    final db = AppDatabase(dbAt(411, withColumns: true));
    addTearDown(db.close);
    expect(await stored(db), {'map_seamarks': 1, 'map_noaa_charts': 1});
  });
}
