import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';

/// v409 adds `trip_site_wishes`: the dive sites a diver wants to dive on a
/// trip. A new synced table; the compatibility floor does not move.
void main() {
  test('v409 is in the migration ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(409));
    expect(AppDatabase.migrationVersions, contains(409));
    expect(AppDatabase.minimumCompatibleSchemaVersion, lessThan(409));
  });

  test('a fresh database has the table, its columns and its indexes', () async {
    final db = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    addTearDown(db.close);

    final cols = await db
        .customSelect("PRAGMA table_info('trip_site_wishes')")
        .get();
    expect(
      {for (final c in cols) c.read<String>('name')},
      {
        'id',
        'trip_id',
        'site_id',
        'checked_off_at',
        'created_at',
        'updated_at',
        'hlc',
      },
    );

    // The rung's helper also serves the beforeOpen backstop, so the indexes
    // are there whichever ran.
    final indexes = await db
        .customSelect("PRAGMA index_list('trip_site_wishes')")
        .get();
    expect(
      indexes.map((r) => r.read<String>('name')),
      containsAll(['idx_trip_site_wishes_trip', 'idx_trip_site_wishes_pair']),
    );

    final keys = await db
        .customSelect("PRAGMA foreign_key_list('trip_site_wishes')")
        .get();
    expect(
      {
        for (final k in keys)
          k.read<String>('table'): k.read<String>('on_delete'),
      },
      {'trips': 'CASCADE', 'dive_sites': 'CASCADE'},
    );
  });

  test('one wish per site on a trip', () async {
    final db = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    addTearDown(db.close);
    await db.customStatement(
      "INSERT INTO trips (id, name, start_date, end_date, created_at, "
      "updated_at) VALUES ('t', 'Trip', 0, 0, 0, 0)",
    );
    await db.customStatement(
      "INSERT INTO dive_sites (id, name, created_at, updated_at) "
      "VALUES ('s', 'Site', 0, 0)",
    );
    Future<void> wish(String id) => db.customStatement(
      'INSERT INTO trip_site_wishes (id, trip_id, site_id, created_at, '
      "updated_at) VALUES ('$id', 't', 's', 0, 0)",
    );
    await wish('a');
    await expectLater(wish('b'), throwsA(anything));
  });
}
