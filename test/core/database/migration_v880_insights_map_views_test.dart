import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v880: insights_map_views, a diver's saved views of the Insights map
/// (issue #6431). A new synced table, so the sync floor holds.
void main() {
  Future<List<String>> columns(AppDatabase db) async =>
      (await db.customSelect("PRAGMA table_info('insights_map_views')").get())
          .map((c) => c.read<String>('name'))
          .toList();

  test('v880 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(880));
    expect(AppDatabase.migrationVersions, contains(880));
  });

  test('this rung did not move the sync floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(880));
  });

  test('a fresh database has the table', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    expect(
      await columns(db),
      containsAllInOrder([
        'id',
        'diver_id',
        'name',
        'config',
        'created_at',
        'updated_at',
        'hlc',
      ]),
    );
  });

  /// A database stamped [version] with a divers table but no views.
  NativeDatabase dbAt(int version, {bool divers = true}) =>
      NativeDatabase.memory(
        setup: (raw) {
          raw.execute('PRAGMA user_version = $version');
          if (divers) {
            raw.execute('CREATE TABLE divers (id TEXT NOT NULL PRIMARY KEY)');
          }
        },
      );

  test('upgrading from v790 adds the table', () async {
    final db = AppDatabase(dbAt(790));
    addTearDown(db.close);

    expect(await columns(db), contains('config'));
  });

  test(
    'beforeOpen creates the table on a current database missing it',
    () async {
      final db = AppDatabase(dbAt(AppDatabase.currentSchemaVersion));
      addTearDown(db.close);

      expect(await columns(db), contains('config'));
    },
  );

  test('a database with no divers table opens without the table', () async {
    final db = AppDatabase(dbAt(790, divers: false));
    addTearDown(db.close);

    expect(await columns(db), isEmpty);
  });

  test('deleting a diver deletes their views', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.customStatement('PRAGMA foreign_keys = ON');
    await db.customStatement(
      "INSERT INTO divers (id, name, created_at, updated_at) "
      "VALUES ('d1', 'D', 1, 1)",
    );
    await db.customStatement(
      "INSERT INTO insights_map_views "
      "(id, diver_id, name, config, created_at, updated_at) "
      "VALUES ('p1', 'd1', 'Reefs', '{}', 1, 1)",
    );

    await db.customStatement("DELETE FROM divers WHERE id = 'd1'");

    final left = await db
        .customSelect('SELECT id FROM insights_map_views')
        .get();
    expect(left, isEmpty);
  });
}
