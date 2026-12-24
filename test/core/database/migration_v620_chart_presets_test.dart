import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v620: chart_presets, a diver's named dive profile chart presets
/// (issue #5504). A new synced table, so the sync floor holds.
void main() {
  Future<List<String>> columns(AppDatabase db) async =>
      (await db.customSelect("PRAGMA table_info('chart_presets')").get())
          .map((c) => c.read<String>('name'))
          .toList();

  Future<List<String>> indexes(AppDatabase db) async =>
      (await db.customSelect("PRAGMA index_list('chart_presets')").get())
          .map((c) => c.read<String>('name'))
          .toList();

  test('v620 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(620));
    expect(AppDatabase.migrationVersions, contains(620));
  });

  test('this rung did not move the sync floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(620));
  });

  test('a fresh database has the table and its index', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    expect(
      await columns(db),
      containsAllInOrder([
        'id',
        'diver_id',
        'name',
        'config',
        'sort_order',
        'created_at',
        'updated_at',
        'hlc',
      ]),
    );
    expect(await indexes(db), contains('idx_chart_presets_diver'));
  });

  /// A database stamped [version] with a divers table but no presets.
  NativeDatabase dbAt(int version, {bool divers = true}) =>
      NativeDatabase.memory(
        setup: (raw) {
          raw.execute('PRAGMA user_version = $version');
          if (divers) {
            raw.execute('CREATE TABLE divers (id TEXT NOT NULL PRIMARY KEY)');
          }
        },
      );

  test('upgrading from v610 adds the table and its index', () async {
    final db = AppDatabase(dbAt(610));
    addTearDown(db.close);

    expect(await columns(db), contains('config'));
    expect(await indexes(db), contains('idx_chart_presets_diver'));
  });

  test(
    'beforeOpen creates the table on a current database missing it',
    () async {
      final db = AppDatabase(dbAt(AppDatabase.currentSchemaVersion));
      addTearDown(db.close);

      expect(await columns(db), contains('sort_order'));
    },
  );

  test('a database with no divers table opens without the table', () async {
    final db = AppDatabase(dbAt(610, divers: false));
    addTearDown(db.close);

    expect(await columns(db), isEmpty);
  });

  test('deleting a diver deletes their presets', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.customStatement('PRAGMA foreign_keys = ON');
    await db.customStatement(
      "INSERT INTO divers (id, name, created_at, updated_at) "
      "VALUES ('d1', 'D', 1, 1)",
    );
    await db.customStatement(
      "INSERT INTO chart_presets "
      "(id, diver_id, name, config, created_at, updated_at) "
      "VALUES ('p1', 'd1', 'Tech', '{}', 1, 1)",
    );

    await db.customStatement("DELETE FROM divers WHERE id = 'd1'");

    final left = await db.customSelect('SELECT id FROM chart_presets').get();
    expect(left, isEmpty);
  });
}
