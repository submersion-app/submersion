import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v860: `diver_settings.equipment_type_sections` (TEXT, nullable),
/// where single gear types differ from the shared sections of the gear item
/// page, issue #4185. No backfill, so the sync floor holds.
void main() {
  NativeDatabase dbAt(int version, {String? sections}) => NativeDatabase.memory(
    setup: (rawDb) {
      rawDb.execute('PRAGMA user_version = $version');
      final extra = sections != null ? ', equipment_type_sections TEXT' : '';
      rawDb.execute(
        'CREATE TABLE diver_settings (id TEXT NOT NULL PRIMARY KEY, '
        'diver_id TEXT NOT NULL$extra)',
      );
      rawDb.execute(
        sections != null
            ? 'INSERT INTO diver_settings '
                  '(id, diver_id, equipment_type_sections) '
                  "VALUES ('s1', 'd1', '$sections')"
            : "INSERT INTO diver_settings (id, diver_id) VALUES ('s1', 'd1')",
      );
    },
  );

  Future<Map<String, Object?>> stored(AppDatabase db) async =>
      (await db
              .customSelect(
                'SELECT equipment_type_sections FROM diver_settings',
              )
              .getSingle())
          .data;

  test('v860 is in the ladder and keeps the floor', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(860));
    expect(AppDatabase.migrationVersions, contains(860));
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(860));
    // One step of its own, so a rung left out of the ladder fails here.
    const versions = AppDatabase.migrationVersions;
    final below = versions[versions.indexOf(860) - 1];
    expect(
      AppDatabase.migrationStepCount(below),
      AppDatabase.migrationStepCount(860) + 1,
    );
  });

  // 830 climbs the rung; 860 without the column is healed in beforeOpen.
  for (final version in [830, 860]) {
    test('a v$version database without the column gets it, empty', () async {
      final db = AppDatabase(dbAt(version));
      addTearDown(db.close);
      expect(await stored(db), {'equipment_type_sections': null});
    });
  }

  test('a database already carrying the column keeps its value', () async {
    const saved = '{"mask":{"components":false}}';
    final db = AppDatabase(dbAt(830, sections: saved));
    addTearDown(db.close);
    expect(await stored(db), {'equipment_type_sections': saved});
  });
}
