import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v466: diver_settings gains auto_trip_cover, whether a trip with no
/// chosen cover shows one of its own photos (issue #6062). Not null, default
/// true, so an existing diver gets it too. Numbered 466: main holds 462, and
/// open PRs claim 463, 464 and 465.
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

  test('v466 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(466));
    expect(AppDatabase.migrationVersions, contains(466));
    expect(
      AppDatabase.migrationStepCount(465),
      AppDatabase.migrationStepCount(466) + 1,
    );
  });

  test('the column is additive and did not move the sync floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(466));
  });

  test('upgrade from 462 adds the column reading true', () async {
    final db = AppDatabase(dbAt(462));
    addTearDown(db.close);
    expect(await autoCover(db), isTrue);
  });

  test('beforeOpen heals a database already at v466 that lacks it', () async {
    final db = AppDatabase(dbAt(466));
    addTearDown(db.close);
    expect(await autoCover(db), isTrue);
  });

  for (final version in [462, 466]) {
    test('a stored off survives the assert at v$version', () async {
      final db = AppDatabase(dbAt(version, stored: 0));
      addTearDown(db.close);
      expect(await autoCover(db), isFalse);
    });
  }
}
