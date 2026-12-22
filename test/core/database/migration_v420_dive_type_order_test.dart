import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v420: diver_settings.dive_type_order, each diver's own order of
/// dive types (issue #5418). Nullable, no backfill, so the sync floor holds.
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
            '${withColumn ? ', dive_type_order TEXT' : ''})',
          );
          rawDb.execute(
            withColumn
                ? 'INSERT INTO diver_settings (id, diver_id, dive_type_order) '
                      """VALUES ('s1', 'd1', '["wreck","boat"]')"""
                : "INSERT INTO diver_settings (id, diver_id) "
                      "VALUES ('s1', 'd1')",
          );
        },
      );

  test('v420 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(420));
    expect(AppDatabase.migrationVersions, contains(420));
  });

  test('this rung is additive and did not move the sync floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(420));
  });

  test(
    'upgrading from v417 adds a null dive_type_order and keeps the row',
    () async {
      final db = AppDatabase(setupDb(417));
      addTearDown(db.close);
      final row = await db
          .customSelect('SELECT diver_id, dive_type_order FROM diver_settings')
          .getSingle();
      expect(row.read<String>('diver_id'), 'd1');
      expect(row.read<String?>('dive_type_order'), isNull);
    },
  );

  // The rung re-runs on a database that already gained the column, and the
  // beforeOpen backstop runs on every open: neither may touch the order.
  for (final version in [417, 420]) {
    test('a database at v$version already carrying the column keeps its '
        'order', () async {
      final db = AppDatabase(setupDb(version, withColumn: true));
      addTearDown(db.close);
      final row = await db
          .customSelect('SELECT dive_type_order FROM diver_settings')
          .getSingle();
      expect(row.read<String?>('dive_type_order'), '["wreck","boat"]');
    });
  }
}
