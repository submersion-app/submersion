import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/services/sync/held_media_export.dart';
import 'package:submersion/core/database/database.dart';

/// Schema v401: the device-local `held_media` table, the media this device
/// keeps back from older devices (issue #5122). Never synced, so the floor
/// holds.
void main() {
  NativeDatabase dbAt(int version) => NativeDatabase.memory(
    setup: (rawDb) => rawDb.execute('PRAGMA user_version = $version'),
  );

  Future<bool> hasHeldMedia(AppDatabase db) async {
    final rows = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name = 'held_media'",
        )
        .get();
    return rows.isNotEmpty;
  }

  // The rung itself never moves the floor: the table is local only. (Main
  // raised the floor to 398 for issue #5040.)
  test('v401 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(401));
    expect(AppDatabase.migrationVersions, contains(401));
    expect(heldMediaSchemaVersion, 401);
  });

  test('upgrading from v393 adds an empty held_media table', () async {
    final db = AppDatabase(dbAt(393));
    addTearDown(db.close);

    expect(await hasHeldMedia(db), isTrue);
    expect(await db.select(db.heldMedia).get(), isEmpty);
  });

  test(
    'a database already at v401 gets the table back from beforeOpen',
    () async {
      final db = AppDatabase(dbAt(401));
      addTearDown(db.close);

      expect(await hasHeldMedia(db), isTrue);
    },
  );
}
