import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v423: `cover_media_id` on `dive_sites`, `dives` and `trips`, the
/// photo a diver chose to stand for the record (issue #2023). Nullable, no
/// backfill, so the sync floor holds.
void main() {
  const tables = ['dive_sites', 'dives', 'trips'];

  NativeDatabase dbAt(int version, {bool withColumn = false}) =>
      NativeDatabase.memory(
        setup: (rawDb) {
          rawDb.execute('PRAGMA user_version = $version');
          for (final table in tables) {
            final extra = withColumn ? ', cover_media_id TEXT' : '';
            rawDb.execute(
              'CREATE TABLE $table (id TEXT NOT NULL PRIMARY KEY$extra)',
            );
            rawDb.execute(
              withColumn
                  ? "INSERT INTO $table (id, cover_media_id) "
                        "VALUES ('r1', 'm1')"
                  : "INSERT INTO $table (id) VALUES ('r1')",
            );
          }
        },
      );

  Future<Object?> coverOf(AppDatabase db, String table) async =>
      (await db
              .customSelect("SELECT cover_media_id FROM $table WHERE id = 'r1'")
              .getSingle())
          .data['cover_media_id'];

  test('v423 is in the ladder and keeps the floor', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(423));
    expect(AppDatabase.migrationVersions, contains(423));
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(423));
  });

  test(
    'upgrading from v422 adds cover_media_id to dive_sites, dives and trips',
    () async {
      final db = AppDatabase(dbAt(422));
      addTearDown(db.close);
      for (final table in tables) {
        expect(await coverOf(db, table), isNull, reason: table);
      }
    },
  );

  test('a database already carrying the columns keeps its values', () async {
    final db = AppDatabase(dbAt(422, withColumn: true));
    addTearDown(db.close);
    for (final table in tables) {
      expect(await coverOf(db, table), 'm1', reason: table);
    }
  });
}
