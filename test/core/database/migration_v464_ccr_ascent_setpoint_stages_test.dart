import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v464: `diver_settings.ccr_ascent_setpoint_stages` and
/// `dive_plans.ascent_setpoint_stages`, nullable JSON text (issue #5923).
/// No backfill, so the sync floor holds.
void main() {
  const stagesJson = '[{"depthM":21.0,"setpointBar":1.4}]';

  NativeDatabase dbAt(int version, {bool withColumns = false}) {
    final settingsExtra = withColumns
        ? ', ccr_ascent_setpoint_stages TEXT'
        : '';
    final planExtra = withColumns ? ', ascent_setpoint_stages TEXT' : '';
    return NativeDatabase.memory(
      setup: (rawDb) {
        rawDb.execute('PRAGMA user_version = $version');
        rawDb.execute(
          'CREATE TABLE diver_settings (id TEXT NOT NULL PRIMARY KEY, '
          'diver_id TEXT NOT NULL$settingsExtra)',
        );
        rawDb.execute(
          'CREATE TABLE dive_plans (id TEXT NOT NULL PRIMARY KEY, '
          'name TEXT NOT NULL$planExtra)',
        );
        if (withColumns) {
          rawDb.execute(
            'INSERT INTO diver_settings '
            "(id, diver_id, ccr_ascent_setpoint_stages) VALUES ('s1', 'd1', "
            "'$stagesJson')",
          );
          rawDb.execute(
            'INSERT INTO dive_plans (id, name, ascent_setpoint_stages) '
            "VALUES ('p1', 'Plan', '[]')",
          );
        } else {
          rawDb.execute(
            "INSERT INTO diver_settings (id, diver_id) VALUES ('s1', 'd1')",
          );
          rawDb.execute(
            "INSERT INTO dive_plans (id, name) VALUES ('p1', 'Plan')",
          );
        }
      },
    );
  }

  Future<Map<String, Object?>> storedSettings(AppDatabase db) async =>
      (await db
              .customSelect(
                'SELECT ccr_ascent_setpoint_stages FROM diver_settings',
              )
              .getSingle())
          .data;

  Future<Map<String, Object?>> storedPlan(AppDatabase db) async =>
      (await db
              .customSelect('SELECT ascent_setpoint_stages FROM dive_plans')
              .getSingle())
          .data;

  test('v464 is in the ladder and keeps the floor', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(464));
    expect(AppDatabase.migrationVersions, contains(464));
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(464));
  });

  test('upgrading from v462 gives an existing diver no stages', () async {
    final db = AppDatabase(dbAt(462));
    addTearDown(db.close);
    expect(await storedSettings(db), {'ccr_ascent_setpoint_stages': null});
  });

  test(
    'upgrading from v462 leaves an existing plan following Settings',
    () async {
      final db = AppDatabase(dbAt(462));
      addTearDown(db.close);
      expect(await storedPlan(db), {'ascent_setpoint_stages': null});
    },
  );

  test('a database already carrying the columns keeps its values', () async {
    final db = AppDatabase(dbAt(462, withColumns: true));
    addTearDown(db.close);
    expect(await storedSettings(db), {
      'ccr_ascent_setpoint_stages': stagesJson,
    });
    expect(await storedPlan(db), {'ascent_setpoint_stages': '[]'});
  });
}
