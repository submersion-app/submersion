import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';

/// Schema v422 (issue #2026): `site_type_dive_types`, the diver's edits to
/// which dive types a site type adds, and `dive_sites.dive_type_ids`, a
/// site's own list. A new synced table and a nullable column, no backfill,
/// so the floor holds.
void main() {
  AppDatabase fresh() =>
      AppDatabase(NativeDatabase.memory(setup: registerAppSqlFunctions));

  test('v422 is in the ladder and keeps the floor', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(422));
    expect(AppDatabase.migrationVersions, contains(422));
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(422));
  });

  test('a fresh database has the mapping table and its columns', () async {
    final db = fresh();
    addTearDown(db.close);

    final cols = await db
        .customSelect("PRAGMA table_info('site_type_dive_types')")
        .get();
    expect(
      {for (final c in cols) c.read<String>('name')},
      {
        'id',
        'diver_id',
        'site_type_id',
        'dive_type_id',
        'linked',
        'created_at',
        'updated_at',
        'hlc',
      },
    );
    final keys = await db
        .customSelect("PRAGMA foreign_key_list('site_type_dive_types')")
        .get();
    expect(
      {
        for (final k in keys)
          k.read<String>('table'): k.read<String>('on_delete'),
      },
      {'divers': 'CASCADE'},
    );
  });

  test('one row per diver, site type and dive type', () async {
    final db = fresh();
    addTearDown(db.close);
    await db.customStatement(
      "INSERT INTO divers (id, name, created_at, updated_at) "
      "VALUES ('d', 'D', 0, 0)",
    );
    Future<void> row(String id) => db.customStatement(
      'INSERT INTO site_type_dive_types (id, diver_id, site_type_id, '
      "dive_type_id, linked, created_at, updated_at) "
      "VALUES ('$id', 'd', 'quarry', 'training', 1, 0, 0)",
    );
    await row('a');
    await expectLater(row('b'), throwsA(anything));
  });

  test('a fresh database has dive_sites.dive_type_ids', () async {
    final db = fresh();
    addTearDown(db.close);
    final cols = await db.customSelect("PRAGMA table_info('dive_sites')").get();
    expect({
      for (final c in cols) c.read<String>('name'),
    }, contains('dive_type_ids'));
  });

  test('upgrading from v421 adds the column, null on existing sites', () async {
    final db = AppDatabase(
      NativeDatabase.memory(
        setup: (raw) {
          raw.execute('PRAGMA user_version = 421');
          raw.execute(
            'CREATE TABLE dive_sites (id TEXT NOT NULL PRIMARY KEY, '
            'name TEXT NOT NULL)',
          );
          raw.execute("INSERT INTO dive_sites (id, name) VALUES ('s', 'S')");
        },
      ),
    );
    addTearDown(db.close);
    final row = await db
        .customSelect("SELECT dive_type_ids FROM dive_sites WHERE id = 's'")
        .getSingle();
    expect(row.data.containsKey('dive_type_ids'), isTrue);
    expect(row.data['dive_type_ids'], isNull);
    final tables = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name = 'site_type_dive_types'",
        )
        .get();
    expect(tables, hasLength(1));
  });
}
