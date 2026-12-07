import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v422: diver_settings gains a fresh and a brackish visibility scale
/// (issue #5212). Eight nullable columns, no backfill: a null preset means
/// "Same as salt", so the sync floor holds.
void main() {
  const newColumns = [
    'visibility_scale_fresh_preset',
    'visibility_scale_fresh_excellent_m',
    'visibility_scale_fresh_good_m',
    'visibility_scale_fresh_moderate_m',
    'visibility_scale_brackish_preset',
    'visibility_scale_brackish_excellent_m',
    'visibility_scale_brackish_good_m',
    'visibility_scale_brackish_moderate_m',
  ];

  /// A database at [version] whose diver_settings holds one row with a salt
  /// scale, and the new columns already present when [withColumns] is set.
  NativeDatabase setupDb(int version, {bool withColumns = false}) =>
      NativeDatabase.memory(
        setup: (rawDb) {
          rawDb.execute('PRAGMA user_version = $version');
          rawDb.execute(
            'CREATE TABLE diver_settings (id TEXT NOT NULL PRIMARY KEY, '
            'diver_id TEXT NOT NULL, '
            "visibility_scale_preset TEXT NOT NULL DEFAULT 'tropical'"
            '${withColumns ? ', visibility_scale_fresh_preset TEXT, '
                      'visibility_scale_fresh_excellent_m REAL, '
                      'visibility_scale_fresh_good_m REAL, '
                      'visibility_scale_fresh_moderate_m REAL, '
                      'visibility_scale_brackish_preset TEXT, '
                      'visibility_scale_brackish_excellent_m REAL, '
                      'visibility_scale_brackish_good_m REAL, '
                      'visibility_scale_brackish_moderate_m REAL' : ''})',
          );
          rawDb.execute(
            withColumns
                ? 'INSERT INTO diver_settings (id, diver_id, '
                      'visibility_scale_preset, visibility_scale_fresh_preset, '
                      'visibility_scale_fresh_excellent_m) '
                      "VALUES ('s1', 'd1', 'temperate', 'custom', 9.5)"
                : 'INSERT INTO diver_settings (id, diver_id, '
                      'visibility_scale_preset) '
                      "VALUES ('s1', 'd1', 'temperate')",
          );
        },
      );

  test('v422 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(422));
    expect(AppDatabase.migrationVersions, contains(422));
  });

  test('this rung is additive and did not move the sync floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(422));
  });

  test('upgrading from v421 adds the eight columns as null and keeps the '
      'salt scale', () async {
    final db = AppDatabase(setupDb(421));
    addTearDown(db.close);
    final row = await db
        .customSelect(
          'SELECT visibility_scale_preset, ${newColumns.join(', ')} '
          'FROM diver_settings',
        )
        .getSingle();
    expect(row.read<String>('visibility_scale_preset'), 'temperate');
    for (final column in newColumns) {
      expect(row.data[column], isNull, reason: column);
    }
  });

  // The rung re-runs on a database that already gained the columns, and the
  // beforeOpen backstop runs on every open: neither may touch the values.
  for (final version in [421, 422]) {
    test('a database at v$version already carrying the columns keeps its '
        'values', () async {
      final db = AppDatabase(setupDb(version, withColumns: true));
      addTearDown(db.close);
      final row = await db
          .customSelect(
            'SELECT visibility_scale_fresh_preset, '
            'visibility_scale_fresh_excellent_m FROM diver_settings',
          )
          .getSingle();
      expect(row.read<String?>('visibility_scale_fresh_preset'), 'custom');
      expect(row.read<double?>('visibility_scale_fresh_excellent_m'), 9.5);
    });
  }
}
