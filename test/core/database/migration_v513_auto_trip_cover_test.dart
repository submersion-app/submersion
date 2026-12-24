import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v513: diver_settings gains auto_trip_cover, whether a trip with no
/// chosen cover shows one of its own photos (issue #6062). Not null, default
/// true, so an existing diver gets it too. Numbered 513: main holds 500, and
/// open PRs that main has passed will take the next few.
void main() {
  NativeDatabase dbAt(int version, {int? stored}) => NativeDatabase.memory(
    setup: (rawDb) {
      rawDb.execute('PRAGMA user_version = $version');
      final column = stored == null
          ? ''
          : ', auto_trip_cover INTEGER NOT NULL DEFAULT 1';
      rawDb.execute(
        'CREATE TABLE diver_settings (id TEXT NOT NULL PRIMARY KEY, '
        'diver_id TEXT NOT NULL$column)',
      );
      rawDb.execute(
        stored == null
            ? "INSERT INTO diver_settings (id, diver_id) VALUES ('s1', 'd1')"
            : 'INSERT INTO diver_settings (id, diver_id, auto_trip_cover) '
                  "VALUES ('s1', 'd1', $stored)",
      );
    },
  );

  Future<bool?> autoCover(AppDatabase db) async =>
      (await db
              .customSelect('SELECT auto_trip_cover FROM diver_settings')
              .getSingle())
          .read<bool?>('auto_trip_cover');

  test('v513 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(513));
    expect(AppDatabase.migrationVersions, contains(513));
    expect(
      AppDatabase.migrationStepCount(500),
      AppDatabase.migrationStepCount(513) + 1,
    );
  });

  test('the column is additive and did not move the sync floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(513));
  });

  for (final version in [462, 500]) {
    test('upgrade from $version adds the column reading true', () async {
      final db = AppDatabase(dbAt(version));
      addTearDown(db.close);
      expect(await autoCover(db), isTrue);
    });
  }

  test('beforeOpen heals a database already at v513 that lacks it', () async {
    final db = AppDatabase(dbAt(513));
    addTearDown(db.close);
    expect(await autoCover(db), isTrue);
  });

  for (final version in [462, 513]) {
    test('a stored off survives the assert at v$version', () async {
      final db = AppDatabase(dbAt(version, stored: 0));
      addTearDown(db.close);
      expect(await autoCover(db), isFalse);
    });
  }
}
