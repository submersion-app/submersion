import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v410: the default visibility and the palette colour of the deco
/// zone line on the dive profile (issue #5275): `default_show_deco_zone` and
/// `profile_color_deco_zone`. Defaulted off or null, no backfill, so the sync
/// floor holds.
void main() {
  NativeDatabase dbAt(int version, {bool withColumns = false}) =>
      NativeDatabase.memory(
        setup: (rawDb) {
          rawDb.execute('PRAGMA user_version = $version');
          final extra = withColumns
              ? ', default_show_deco_zone INTEGER NOT NULL DEFAULT 0, '
                    'profile_color_deco_zone INTEGER'
              : '';
          rawDb.execute(
            'CREATE TABLE diver_settings (id TEXT NOT NULL PRIMARY KEY, '
            'diver_id TEXT NOT NULL$extra)',
          );
          rawDb.execute(
            withColumns
                ? 'INSERT INTO diver_settings (id, diver_id, '
                      'default_show_deco_zone, profile_color_deco_zone) '
                      "VALUES ('s1', 'd1', 1, 4278190080)"
                : "INSERT INTO diver_settings (id, diver_id) "
                      "VALUES ('s1', 'd1')",
          );
        },
      );

  Future<Map<String, Object?>> stored(AppDatabase db) async =>
      (await db
              .customSelect(
                'SELECT default_show_deco_zone, profile_color_deco_zone FROM diver_settings',
              )
              .getSingle())
          .data;

  test('v410 is in the ladder and keeps the floor', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(410));
    expect(AppDatabase.migrationVersions, contains(410));
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(410));
  });

  test('upgrading from v409 adds the columns off and uncoloured', () async {
    final db = AppDatabase(dbAt(409));
    addTearDown(db.close);
    expect(await stored(db), {
      'default_show_deco_zone': 0,
      'profile_color_deco_zone': null,
    });
  });

  test('the upgraded visibility column is a boolean', () async {
    final db = AppDatabase(dbAt(409));
    addTearDown(db.close);
    await stored(db);
    await expectLater(
      db.customStatement(
        'UPDATE diver_settings SET default_show_deco_zone = 2',
      ),
      throwsA(anything),
    );
  });

  test('a database already carrying the columns keeps its values', () async {
    final db = AppDatabase(dbAt(409, withColumns: true));
    addTearDown(db.close);
    expect(await stored(db), {
      'default_show_deco_zone': 1,
      'profile_color_deco_zone': 4278190080,
    });
  });
}
