import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v426: a dive computer's sidemount stand-in setting (issue #5484),
/// three columns on dive_computers defaulting to off, Transmitter 1 real,
/// Transmitter 1 left. Additive, so the sync floor holds.
void main() {
  NativeDatabase dbAt(
    int version, {
    bool withColumns = false,
  }) => NativeDatabase.memory(
    setup: (rawDb) {
      rawDb.execute('PRAGMA user_version = $version');
      final extra = withColumns
          ? ', sidemount_stand_in INTEGER NOT NULL DEFAULT 0, '
                'stand_in_real_slot INTEGER NOT NULL DEFAULT 0, '
                'stand_in_left_slot INTEGER NOT NULL DEFAULT 0'
          : '';
      rawDb.execute(
        'CREATE TABLE dive_computers (id TEXT NOT NULL PRIMARY KEY, '
        'name TEXT NOT NULL$extra)',
      );
      rawDb.execute(
        withColumns
            ? 'INSERT INTO dive_computers (id, name, sidemount_stand_in, '
                  'stand_in_real_slot, stand_in_left_slot) '
                  "VALUES ('c1', 'G2 HUD', 1, 1, 1)"
            : "INSERT INTO dive_computers (id, name) VALUES ('c1', 'G2 HUD')",
      );
    },
  );

  Future<Map<String, Object?>> stored(AppDatabase db) async =>
      (await db
              .customSelect(
                'SELECT name, sidemount_stand_in, stand_in_real_slot, '
                "stand_in_left_slot FROM dive_computers WHERE id = 'c1'",
              )
              .getSingle())
          .data;

  test('v426 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(426));
    expect(AppDatabase.migrationVersions, contains(426));
  });

  test('this rung is additive and did not move the sync floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(426));
  });

  test(
    'upgrading from v425 adds the setting, off, and keeps the row',
    () async {
      final db = AppDatabase(dbAt(425));
      addTearDown(db.close);
      expect(await stored(db), {
        'name': 'G2 HUD',
        'sidemount_stand_in': 0,
        'stand_in_real_slot': 0,
        'stand_in_left_slot': 0,
      });
    },
  );

  // The rung re-runs on a database that already gained the columns, and the
  // beforeOpen backstop runs on every open: neither may reset the setting.
  for (final version in [425, 426]) {
    test('a database at v$version already carrying the columns keeps the '
        'setting', () async {
      final db = AppDatabase(dbAt(version, withColumns: true));
      addTearDown(db.close);
      expect(await stored(db), {
        'name': 'G2 HUD',
        'sidemount_stand_in': 1,
        'stand_in_real_slot': 1,
        'stand_in_left_slot': 1,
      });
    });
  }
}
