import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';

/// Schema v425: dives.swell_min_meters / swell_max_meters (issue #5197).
void main() {
  Future<Set<String>> diveColumns(AppDatabase db) async {
    final cols = await db.customSelect("PRAGMA table_info('dives')").get();
    return cols.map((c) => c.read<String>('name')).toSet();
  }

  test('v425 is in the ladder and does not move the sync floor', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(425));
    expect(AppDatabase.migrationVersions, contains(425));
    expect(
      AppDatabase.migrationStepCount(424),
      AppDatabase.migrationStepCount(425) + 1,
    );
    // v425 itself does not move the floor; later rungs (v433) may raise it.
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(425));
  });

  test('a fresh database has both swell range columns', () async {
    final db = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    addTearDown(db.close);
    expect(
      await diveColumns(db),
      containsAll(['swell_min_meters', 'swell_max_meters']),
    );
  });

  test('upgrading from v424 adds both columns and keeps the height', () async {
    final db = AppDatabase(
      NativeDatabase.memory(
        setup: (raw) {
          raw.execute('PRAGMA user_version = 424');
          raw.execute(
            'CREATE TABLE dives (id TEXT NOT NULL PRIMARY KEY, '
            'dive_date_time INTEGER, swell_height REAL)',
          );
          raw.execute(
            "INSERT INTO dives (id, dive_date_time, swell_height) "
            "VALUES ('d1', 0, 0.8)",
          );
        },
      ),
    );
    addTearDown(db.close);

    expect(
      await diveColumns(db),
      containsAll(['swell_min_meters', 'swell_max_meters']),
    );
    final row = await db
        .customSelect(
          'SELECT swell_height AS h, swell_min_meters AS lo, '
          'swell_max_meters AS hi FROM dives',
        )
        .getSingle();
    expect(row.read<double>('h'), 0.8);
    expect(row.read<double?>('lo'), isNull);
    expect(row.read<double?>('hi'), isNull);
  });
}
