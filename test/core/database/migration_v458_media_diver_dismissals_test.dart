import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v458: media_diver_dismissals, the found divers the diver asked
/// not to be asked about (issue #5887). A new synced table, so the sync
/// floor holds.
void main() {
  Future<List<String>> columns(AppDatabase db) async =>
      (await db
              .customSelect("PRAGMA table_info('media_diver_dismissals')")
              .get())
          .map((c) => c.read<String>('name'))
          .toList();

  test('v458 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(458));
    expect(AppDatabase.migrationVersions, contains(458));
  });

  test('this rung did not move the sync floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(458));
  });

  test('a fresh database has the table', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    expect(await columns(db), [
      'id',
      'media_id',
      'box_x',
      'box_y',
      'box_width',
      'box_height',
      'created_at',
      'updated_at',
      'hlc',
    ]);
  });

  /// A database stamped [version] that has a media table but no dismissals.
  NativeDatabase dbAt(int version) => NativeDatabase.memory(
    setup: (raw) {
      raw.execute('PRAGMA user_version = $version');
      raw.execute('CREATE TABLE media (id TEXT NOT NULL PRIMARY KEY)');
    },
  );

  test('upgrading from v457 adds the table', () async {
    final db = AppDatabase(dbAt(457));
    addTearDown(db.close);

    expect(await columns(db), contains('media_id'));
  });

  test(
    'beforeOpen creates the table on a current database missing it',
    () async {
      final db = AppDatabase(dbAt(AppDatabase.currentSchemaVersion));
      addTearDown(db.close);

      expect(await columns(db), contains('box_width'));
    },
  );
}
