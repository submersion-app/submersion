import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v470: species.is_group (issue #5692), whether an entry stands for
/// a kind of animal rather than one species. Not null, default false.
void main() {
  NativeDatabase dbAt(int version, {bool withColumn = false}) =>
      NativeDatabase.memory(
        setup: (rawDb) {
          rawDb.execute('PRAGMA user_version = $version');
          rawDb.execute(
            'CREATE TABLE species (id TEXT NOT NULL PRIMARY KEY, '
            'common_name TEXT NOT NULL, scientific_name TEXT, '
            'category TEXT NOT NULL, taxonomy_class TEXT, description TEXT, '
            'photo_path TEXT, is_built_in INTEGER NOT NULL DEFAULT 0, '
            'hlc TEXT'
            "${withColumn ? ', is_group INTEGER NOT NULL DEFAULT 0' : ''})",
          );
          rawDb.execute(
            withColumn
                ? 'INSERT INTO species (id, common_name, category, is_group) '
                      "VALUES ('s1', 'Turtle', 'turtle', 1)"
                : 'INSERT INTO species (id, common_name, category) '
                      "VALUES ('s1', 'Turtle', 'turtle')",
          );
        },
      );

  Future<Map<String, Object?>> storedRow(AppDatabase db) async {
    final row = await db
        .customSelect(
          "SELECT common_name, is_group FROM species WHERE id = 's1'",
        )
        .getSingle();
    return row.data;
  }

  test('v470 is in the ladder and raised the floor', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(470));
    expect(AppDatabase.migrationVersions, contains(470));
    expect(
      AppDatabase.minimumCompatibleSchemaVersion,
      greaterThanOrEqualTo(470),
    );
  });

  test(
    'upgrading from v469 adds the flag as false and keeps the row',
    () async {
      final db = AppDatabase(dbAt(469));
      addTearDown(db.close);
      expect(await storedRow(db), {'common_name': 'Turtle', 'is_group': 0});
    },
  );

  test('a database already carrying the flag keeps its value', () async {
    final db = AppDatabase(dbAt(469, withColumn: true));
    addTearDown(db.close);
    expect(await storedRow(db), {'common_name': 'Turtle', 'is_group': 1});
  });

  test(
    'beforeOpen adds the column when the rung was passed without it',
    () async {
      final db = AppDatabase(dbAt(470));
      addTearDown(db.close);
      expect(await storedRow(db), {'common_name': 'Turtle', 'is_group': 0});
    },
  );
}
