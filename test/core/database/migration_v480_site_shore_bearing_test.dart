import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v480 (issue #5686): a dive site's bearing to shore. Nullable and
/// never backfilled.
void main() {
  const column = 'shore_bearing_deg';

  NativeDatabase dbAt(int version, {bool withTable = true}) =>
      NativeDatabase.memory(
        setup: (rawDb) {
          rawDb.execute('PRAGMA user_version = $version');
          if (!withTable) return;
          rawDb.execute(
            'CREATE TABLE dive_sites (id TEXT NOT NULL PRIMARY KEY, '
            'name TEXT NOT NULL, parking_info TEXT)',
          );
          rawDb.execute(
            "INSERT INTO dive_sites (id, name) VALUES ('s1', 'Octopus Hole')",
          );
        },
      );

  Future<List<String>> columns(AppDatabase db) async =>
      (await db.customSelect("PRAGMA table_info('dive_sites')").get())
          .map((row) => row.read<String>('name'))
          .toList();

  test('v480 is in the ladder and keeps the floor', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(480));
    expect(AppDatabase.migrationVersions, contains(480));
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(480));
  });

  test('upgrading adds the column and leaves existing rows empty', () async {
    final db = AppDatabase(dbAt(469));
    addTearDown(db.close);

    expect(await columns(db), contains(column));
    final row = await db
        .customSelect('SELECT $column FROM dive_sites')
        .getSingle();
    expect(row.read<double?>(column), isNull);
  });

  test('a database stamped current without the column is healed', () async {
    final db = AppDatabase(dbAt(AppDatabase.currentSchemaVersion));
    addTearDown(db.close);

    expect(await columns(db), contains(column));
  });

  test('a database without the table upgrades without failing', () async {
    final db = AppDatabase(dbAt(469, withTable: false));
    addTearDown(db.close);

    await db.customSelect('SELECT 1').get();
  });
}
