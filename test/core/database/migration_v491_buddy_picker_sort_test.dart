import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v491: diver_settings gains buddy_picker_sort, the order the diver
/// left the Select Buddies sheet in (issue #6026). Nullable, no backfill:
/// null reads as the sheet's starting order.
void main() {
  NativeDatabase dbAt(
    int version, {
    bool withColumn = false,
  }) => NativeDatabase.memory(
    setup: (rawDb) {
      rawDb.execute('PRAGMA user_version = $version');
      rawDb.execute(
        'CREATE TABLE diver_settings (id TEXT NOT NULL PRIMARY KEY, '
        "diver_id TEXT NOT NULL${withColumn ? ', buddy_picker_sort TEXT' : ''})",
      );
      rawDb.execute(
        "INSERT INTO diver_settings (id, diver_id) VALUES ('s1', 'd1')",
      );
      if (withColumn) {
        rawDb.execute(
          "UPDATE diver_settings SET buddy_picker_sort = 'lastDive:descending'",
        );
      }
    },
  );

  Future<String?> pickerSort(AppDatabase db) async =>
      (await db
              .customSelect('SELECT buddy_picker_sort FROM diver_settings')
              .getSingle())
          .read<String?>('buddy_picker_sort');

  test('v491 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(491));
    expect(AppDatabase.migrationVersions, contains(491));
    expect(
      AppDatabase.migrationStepCount(490),
      AppDatabase.migrationStepCount(491) + 1,
    );
  });

  test('the column is additive and did not move the sync floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(491));
  });

  test('upgrade from 490 adds the column, unset', () async {
    final db = AppDatabase(dbAt(490));
    addTearDown(db.close);
    expect(await pickerSort(db), isNull);
  });

  test('beforeOpen heals a database already at v491 that lacks it', () async {
    final db = AppDatabase(dbAt(491));
    addTearDown(db.close);
    expect(await pickerSort(db), isNull);
  });

  for (final version in [490, 491]) {
    test('a saved order survives an open from v$version', () async {
      final db = AppDatabase(dbAt(version, withColumn: true));
      addTearDown(db.close);
      expect(await pickerSort(db), 'lastDive:descending');
    });
  }
}
