import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v475: whether a transmitter is used on rental cylinders (issue
/// #5838), one column on transmitters defaulting to off. Additive, so the
/// sync floor holds.
void main() {
  NativeDatabase dbAt(int version, {bool withColumn = false}) =>
      NativeDatabase.memory(
        setup: (rawDb) {
          rawDb.execute('PRAGMA user_version = $version');
          final extra = withColumn
              ? ', on_rental_cylinders INTEGER NOT NULL DEFAULT 0'
              : '';
          rawDb.execute(
            'CREATE TABLE transmitters (id TEXT NOT NULL PRIMARY KEY, '
            'diver_id TEXT, transmitter_serial TEXT, dive_computer_id TEXT, '
            'channel_index INTEGER, label TEXT NOT NULL, '
            'tank_role TEXT NOT NULL, volume_l REAL, '
            'working_pressure_bar REAL, tank_material TEXT, preset_name TEXT, '
            'equipment_id TEXT, transmitter_equipment_id TEXT, '
            'is_configured INTEGER NOT NULL DEFAULT 1, '
            'created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, '
            'hlc TEXT$extra)',
          );
          rawDb.execute(
            withColumn
                ? 'INSERT INTO transmitters (id, label, tank_role, created_at, '
                      'updated_at, on_rental_cylinders) '
                      "VALUES ('t1', 'Back gas', 'backGas', 1, 1, 1)"
                : 'INSERT INTO transmitters (id, label, tank_role, created_at, '
                      "updated_at) VALUES ('t1', 'Back gas', 'backGas', 1, 1)",
          );
        },
      );

  Future<Map<String, Object?>> stored(AppDatabase db) async =>
      (await db
              .customSelect(
                'SELECT label, on_rental_cylinders FROM transmitters '
                "WHERE id = 't1'",
              )
              .getSingle())
          .data;

  test('v475 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(475));
    expect(AppDatabase.migrationVersions, contains(475));
  });

  test('this rung is additive and did not move the sync floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(475));
  });

  test('upgrading from v474 adds the column, off, and keeps the row', () async {
    final db = AppDatabase(dbAt(474));
    addTearDown(db.close);
    expect(await stored(db), {'label': 'Back gas', 'on_rental_cylinders': 0});
  });

  // The rung re-runs on a database that already gained the column, and the
  // beforeOpen backstop runs on every open: neither may reset the switch.
  for (final version in [474, 475]) {
    test('a database at v$version already carrying the column keeps the '
        'switch', () async {
      final db = AppDatabase(dbAt(version, withColumn: true));
      addTearDown(db.close);
      expect(await stored(db), {'label': 'Back gas', 'on_rental_cylinders': 1});
    });
  }
}
