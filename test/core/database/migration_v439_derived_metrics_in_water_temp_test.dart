import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';

/// v439 adds `dive_derived_metrics.in_water_temp_c` (issue #5579), the water
/// temperature a dive was spent in, which the Warmest dive record ranks by,
/// and `profile_min_temp_c` (issue #5663), the coldest profile reading the
/// Coldest dive record falls back to. Nullable on a device-local cache with no backfill: the derived metrics
/// engine version bump makes the sweep rebuild every row.
void main() {
  test('v439 is in the migration ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(439));
    expect(AppDatabase.migrationVersions, contains(439));
  });

  test('the compatibility floor does not move', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(439));
  });

  test('a fresh database has both columns, nullable', () async {
    final db = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    addTearDown(db.close);

    final cols = await db
        .customSelect("PRAGMA table_info('dive_derived_metrics')")
        .get();
    for (final name in ['in_water_temp_c', 'profile_min_temp_c']) {
      final column = cols.singleWhere((c) => c.read<String>('name') == name);
      expect(column.read<String>('type'), 'REAL');
      expect(column.read<int>('notnull'), 0);
    }
  });

  /// The rung and the beforeOpen backstop share one idempotent helper, so
  /// this holds whichever runs first; the ladder entry above pins the rung.
  test('an existing row upgrades with no temperature', () async {
    final nativeDb = NativeDatabase.memory(
      setup: (rawDb) {
        registerAppSqlFunctions(rawDb);
        rawDb.execute('PRAGMA user_version = 438');
        rawDb.execute('CREATE TABLE dives (id TEXT NOT NULL PRIMARY KEY)');
        rawDb.execute('''
          CREATE TABLE dive_derived_metrics (
            dive_id TEXT NOT NULL PRIMARY KEY,
            engine_version INTEGER NOT NULL,
            source_updated_at INTEGER NOT NULL,
            computed_at INTEGER NOT NULL)
        ''');
        rawDb.execute(
          'INSERT INTO dive_derived_metrics '
          "VALUES ('d1', 6, 0, 0)",
        );
      },
    );
    final db = AppDatabase(nativeDb);
    addTearDown(db.close);

    final row = await db
        .customSelect(
          'SELECT in_water_temp_c, profile_min_temp_c '
          'FROM dive_derived_metrics '
          "WHERE dive_id = 'd1'",
        )
        .getSingle();
    expect(row.data['in_water_temp_c'], isNull);
    expect(row.data['profile_min_temp_c'], isNull);
  });
}
