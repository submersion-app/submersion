import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v399: `service_records.firmware_version` (TEXT, nullable), the
/// version a firmware update installed (issue #5104). Nullable, no backfill,
/// so the sync floor holds.
void main() {
  NativeDatabase dbAt(int version, {bool withColumn = false}) {
    final extra = withColumn ? ', firmware_version TEXT' : '';
    return NativeDatabase.memory(
      setup: (rawDb) {
        rawDb.execute('PRAGMA user_version = $version');
        rawDb.execute(
          'CREATE TABLE service_records (id TEXT NOT NULL PRIMARY KEY, '
          'equipment_id TEXT NOT NULL, service_category TEXT NOT NULL$extra)',
        );
        if (withColumn) {
          rawDb.execute(
            'INSERT INTO service_records '
            '(id, equipment_id, service_category, firmware_version) '
            "VALUES ('r1', 'e1', 'firmwareUpdate', 'V95')",
          );
        } else {
          rawDb.execute(
            'INSERT INTO service_records (id, equipment_id, service_category) '
            "VALUES ('r1', 'e1', 'annual')",
          );
        }
      },
    );
  }

  Future<Map<String, Object?>> stored(AppDatabase db) async =>
      (await db
              .customSelect('SELECT firmware_version FROM service_records')
              .getSingle())
          .data;

  test('v399 is in the ladder and keeps the floor', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(399));
    expect(AppDatabase.migrationVersions, contains(399));
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(399));
  });

  test(
    'upgrading from v398 leaves existing records without a version',
    () async {
      final db = AppDatabase(dbAt(398));
      addTearDown(db.close);
      expect(await stored(db), {'firmware_version': null});
    },
  );

  test('a database at v399 missing the column gets it at open', () async {
    // No rung runs at the current version; beforeOpen re-asserts the
    // column, as it does for a database a build of another branch took
    // past the rung.
    final db = AppDatabase(dbAt(399));
    addTearDown(db.close);
    expect(await stored(db), {'firmware_version': null});
  });

  test('a database already carrying the column keeps its value', () async {
    final db = AppDatabase(dbAt(398, withColumn: true));
    addTearDown(db.close);
    expect(await stored(db), {'firmware_version': 'V95'});
  });
}
