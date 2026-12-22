import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v413 (issue #5333): a country flags switch for dive centers. The
/// rung copies the sites switch into it, so a diver who hid site flags does
/// not see center flags appear. The sync floor holds.
void main() {
  const column = 'show_dive_center_country_flags';

  NativeDatabase dbAt(int version, {bool? siteFlags, int? carried}) {
    final columns = [
      'id TEXT NOT NULL PRIMARY KEY',
      'diver_id TEXT NOT NULL',
      if (siteFlags != null) 'show_country_flags INTEGER NOT NULL DEFAULT 1',
      if (carried != null) '$column INTEGER NOT NULL DEFAULT 1',
    ];
    final names = [
      'id',
      'diver_id',
      if (siteFlags != null) 'show_country_flags',
      if (carried != null) column,
    ];
    final values = [
      "'s1'",
      "'d1'",
      if (siteFlags != null) siteFlags ? '1' : '0',
      if (carried != null) '$carried',
    ];
    return NativeDatabase.memory(
      setup: (rawDb) {
        rawDb.execute('PRAGMA user_version = $version');
        rawDb.execute('CREATE TABLE diver_settings (${columns.join(', ')})');
        rawDb.execute(
          'INSERT INTO diver_settings (${names.join(', ')}) '
          'VALUES (${values.join(', ')})',
        );
      },
    );
  }

  Future<Object?> stored(AppDatabase db) async =>
      (await db.customSelect('SELECT $column FROM diver_settings').getSingle())
          .data[column];

  test('v413 is in the ladder and keeps the floor', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(413));
    expect(AppDatabase.migrationVersions, contains(413));
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(413));
  });

  test('upgrading copies site flags off into the new switch', () async {
    final db = AppDatabase(dbAt(412, siteFlags: false));
    addTearDown(db.close);
    expect(await stored(db), 0);
  });

  test('upgrading copies site flags on into the new switch', () async {
    final db = AppDatabase(dbAt(412, siteFlags: true));
    addTearDown(db.close);
    expect(await stored(db), 1);
  });

  test('a database already carrying the column keeps its value', () async {
    final db = AppDatabase(dbAt(412, siteFlags: true, carried: 0));
    addTearDown(db.close);
    expect(await stored(db), 0);
  });

  test(
    'a fixture with no show_country_flags column upgrades without throwing',
    () async {
      final db = AppDatabase(dbAt(412));
      addTearDown(db.close);
      expect(await stored(db), 1);
    },
  );

  test('the beforeOpen backstop adds the column without copying', () async {
    // Already at v413, so only the backstop runs: a copy here would rewrite
    // the dive centers switch from the sites switch on every open.
    final db = AppDatabase(dbAt(413, siteFlags: false));
    addTearDown(db.close);
    expect(await stored(db), 1);
  });

  test('the new column is a boolean', () async {
    final db = AppDatabase(dbAt(412, siteFlags: true));
    addTearDown(db.close);
    await stored(db);
    await expectLater(
      db.customStatement('UPDATE diver_settings SET $column = 2'),
      throwsA(anything),
    );
  });
}
