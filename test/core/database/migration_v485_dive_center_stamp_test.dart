import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v485: dive_centers.stamp_svg, a dive center's stamp as a
/// one-colour SVG document (issue #6013). Nullable, no backfill, so the sync
/// floor holds.
void main() {
  const svg =
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10">'
      '<path d="M0 0L10 0L10 10Z" fill="#1a3a8a" fill-rule="evenodd"/></svg>';

  NativeDatabase dbAt(int version, {bool withStamp = false}) =>
      NativeDatabase.memory(
        setup: (rawDb) {
          rawDb.execute('PRAGMA user_version = $version');
          rawDb.execute(
            'CREATE TABLE dive_centers (id TEXT NOT NULL PRIMARY KEY, '
            'name TEXT NOT NULL, created_at INTEGER NOT NULL, '
            'updated_at INTEGER NOT NULL'
            "${withStamp ? ', stamp_svg TEXT' : ''})",
          );
          if (withStamp) {
            rawDb.execute(
              'INSERT INTO dive_centers '
              '(id, name, created_at, updated_at, stamp_svg) '
              "VALUES ('c1', 'Blue Reef', 1, 1, ?)",
              [svg],
            );
          } else {
            rawDb.execute(
              'INSERT INTO dive_centers (id, name, created_at, updated_at) '
              "VALUES ('c1', 'Blue Reef', 1, 1)",
            );
          }
        },
      );

  Future<({String name, String? stamp})> storedRow(AppDatabase db) async {
    final row = await db
        .customSelect('SELECT name, stamp_svg FROM dive_centers')
        .getSingle();
    return (
      name: row.read<String>('name'),
      stamp: row.readNullable<String>('stamp_svg'),
    );
  }

  test('v485 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(485));
    expect(AppDatabase.migrationVersions, contains(485));
  });

  test('the new column kept the floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(485));
  });

  // 480 is the newest a build of main may hold: a rung numbered below it
  // would never run there.
  test('upgrading from v480 adds a null stamp and keeps the row', () async {
    final db = AppDatabase(dbAt(480));
    addTearDown(db.close);
    final row = await storedRow(db);
    expect(row.name, 'Blue Reef');
    expect(row.stamp, isNull);
  });

  test('a database already carrying the column keeps its stamp', () async {
    final db = AppDatabase(dbAt(480, withStamp: true));
    addTearDown(db.close);
    expect((await storedRow(db)).stamp, svg);
  });
}
