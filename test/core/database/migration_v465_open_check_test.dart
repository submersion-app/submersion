import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v465: the device-local `open_check` table, what launch remembers
/// about the last full check (issue #6053). Never synced, so the floor holds.
void main() {
  NativeDatabase dbAt(int version) => NativeDatabase.memory(
    setup: (rawDb) => rawDb.execute('PRAGMA user_version = $version'),
  );

  Future<bool> hasOpenCheck(AppDatabase db) async {
    final rows = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name = 'open_check'",
        )
        .get();
    return rows.isNotEmpty;
  }

  test('v465 is in the ladder and leaves the sync floor alone', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(465));
    expect(AppDatabase.migrationVersions, contains(465));
    expect(AppDatabase.minimumCompatibleSchemaVersion, lessThan(465));
  });

  test('upgrading from v462 adds the table', () async {
    final db = AppDatabase(dbAt(462));
    addTearDown(db.close);

    expect(await hasOpenCheck(db), isTrue);
  });

  test('a database already at v465 gets the table from beforeOpen', () async {
    final db = AppDatabase(dbAt(465));
    addTearDown(db.close);

    expect(await hasOpenCheck(db), isTrue);
  });
}
