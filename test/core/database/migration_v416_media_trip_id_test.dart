import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v416: media.trip_id, a photo's home on a trip (issue #1746).
/// Nullable, no backfill, so the sync floor holds.
void main() {
  NativeDatabase dbAt(int version, {bool withColumn = false}) =>
      NativeDatabase.memory(
        setup: (rawDb) {
          rawDb.execute('PRAGMA user_version = $version');
          final extra = withColumn ? ', trip_id TEXT' : '';
          rawDb.execute(
            'CREATE TABLE media (id TEXT NOT NULL PRIMARY KEY, '
            'dive_id TEXT$extra)',
          );
          rawDb.execute(
            withColumn
                ? "INSERT INTO media (id, trip_id) VALUES ('m1', 't1')"
                : "INSERT INTO media (id) VALUES ('m1')",
          );
        },
      );

  Future<Object?> storedTripId(AppDatabase db) async =>
      (await db
              .customSelect("SELECT trip_id FROM media WHERE id = 'm1'")
              .getSingle())
          .data['trip_id'];

  test('v416 is in the ladder and keeps the floor', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(416));
    expect(AppDatabase.migrationVersions, contains(416));
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(416));
  });

  test('upgrading from v415 adds a null trip_id', () async {
    final db = AppDatabase(dbAt(415));
    addTearDown(db.close);
    expect(await storedTripId(db), isNull);
  });

  test('the index exists', () async {
    final db = AppDatabase(dbAt(415));
    addTearDown(db.close);
    await storedTripId(db);
    final rows = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE name = 'idx_media_trip_id'",
        )
        .get();
    expect(rows, hasLength(1));
  });

  test('a database already carrying the column keeps its values', () async {
    final db = AppDatabase(dbAt(415, withColumn: true));
    addTearDown(db.close);
    expect(await storedTripId(db), 't1');
  });
}
