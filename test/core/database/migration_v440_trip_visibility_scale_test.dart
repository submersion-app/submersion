import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v440: a trip's own visibility scale (issue #5543): a preset and
/// three custom thresholds on `trips`, all nullable, no backfill, so the
/// sync floor holds.
void main() {
  const columns = [
    'visibility_scale',
    'visibility_excellent_m',
    'visibility_good_m',
    'visibility_moderate_m',
  ];

  NativeDatabase dbAt(
    int version, {
    bool withColumns = false,
  }) => NativeDatabase.memory(
    setup: (rawDb) {
      rawDb.execute('PRAGMA user_version = $version');
      rawDb.execute(
        'CREATE TABLE trips (id TEXT NOT NULL PRIMARY KEY'
        "${withColumns ? ', visibility_scale TEXT, visibility_excellent_m REAL, visibility_good_m REAL, visibility_moderate_m REAL' : ''})",
      );
      rawDb.execute(
        withColumns
            ? 'INSERT INTO trips (id, visibility_scale, '
                  'visibility_excellent_m) '
                  "VALUES ('t1', 'custom', 8.0)"
            : "INSERT INTO trips (id) VALUES ('t1')",
      );
    },
  );

  Future<Map<String, Object?>> storedRow(AppDatabase db) async {
    final row = await db
        .customSelect('SELECT id, ${columns.join(', ')} FROM trips')
        .getSingle();
    return row.data;
  }

  test('v440 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(440));
    expect(AppDatabase.migrationVersions, contains(440));
  });

  test('the new columns kept the floor', () {
    // The floor moved to 442 with trips without dates (#5287); this rung
    // still did not set it.
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(440));
  });

  test('upgrading from v437 adds null columns and keeps the trip', () async {
    final db = AppDatabase(dbAt(437));
    addTearDown(db.close);
    final row = await storedRow(db);
    expect(row['id'], 't1');
    for (final c in columns) {
      expect(row[c], isNull, reason: c);
    }
  });

  test('a database already carrying the columns keeps its values', () async {
    final db = AppDatabase(dbAt(437, withColumns: true));
    addTearDown(db.close);
    final row = await storedRow(db);
    expect(row['visibility_scale'], 'custom');
    expect(row['visibility_excellent_m'], 8.0);
  });
}
