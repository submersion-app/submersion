import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v448: diver_settings.dive_role_order, each diver's own order of
/// dive roles (issue #5581). Nullable, no backfill, so the sync floor holds.
void main() {
  /// A database at [version] whose diver_settings holds one row, with the
  /// column already present when [withColumn] is set.
  NativeDatabase setupDb(int version, {bool withColumn = false}) =>
      NativeDatabase.memory(
        setup: (rawDb) {
          rawDb.execute('PRAGMA user_version = $version');
          rawDb.execute(
            'CREATE TABLE diver_settings (id TEXT NOT NULL PRIMARY KEY, '
            'diver_id TEXT NOT NULL'
            '${withColumn ? ', dive_role_order TEXT' : ''})',
          );
          rawDb.execute(
            withColumn
                ? 'INSERT INTO diver_settings (id, diver_id, dive_role_order) '
                      """VALUES ('s1', 'd1', '["diveGuide","buddy"]')"""
                : "INSERT INTO diver_settings (id, diver_id) "
                      "VALUES ('s1', 'd1')",
          );
        },
      );

  test('v448 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(448));
    expect(AppDatabase.migrationVersions, contains(448));
  });

  test('this rung is additive and did not move the sync floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(448));
  });

  test(
    'upgrading from v447 adds a null dive_role_order and keeps the row',
    () async {
      final db = AppDatabase(setupDb(447));
      addTearDown(db.close);
      final row = await db
          .customSelect('SELECT diver_id, dive_role_order FROM diver_settings')
          .getSingle();
      expect(row.read<String>('diver_id'), 'd1');
      expect(row.read<String?>('dive_role_order'), isNull);
    },
  );

  // The rung re-runs on a database that already gained the column, and the
  // beforeOpen backstop runs on every open: neither may touch the order.
  for (final version in [447, 448]) {
    test('a database at v$version already carrying the column keeps its '
        'order', () async {
      final db = AppDatabase(setupDb(version, withColumn: true));
      addTearDown(db.close);
      final row = await db
          .customSelect('SELECT dive_role_order FROM diver_settings')
          .getSingle();
      expect(row.read<String?>('dive_role_order'), '["diveGuide","buddy"]');
    });
  }
}
