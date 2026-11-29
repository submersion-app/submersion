import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';

/// v406 adds `trip_site_wishes`: the dive sites a diver wants to dive on a
/// trip. A new synced table; the compatibility floor does not move.
void main() {
  test('v406 is in the migration ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(406));
    expect(AppDatabase.migrationVersions, contains(406));
    expect(AppDatabase.minimumCompatibleSchemaVersion, lessThan(406));
  });

  test('a fresh database has the table, its columns and its index', () async {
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

    // The rung's helper also serves the beforeOpen backstop, so the index
    // is there whichever ran.
    final indexes = await db
        .customSelect("PRAGMA index_list('trip_site_wishes')")
        .get();
    expect(
      indexes.map((r) => r.read<String>('name')),
      contains('idx_trip_site_wishes_trip'),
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
}
