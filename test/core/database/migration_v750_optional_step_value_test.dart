import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v750: value_optional on the pre-dive template and run steps, a
/// required step that may be done without its reading (issue #6271). Off by
/// default and additive, so the sync floor holds.
void main() {
  const tables = {
    'pre_dive_checklist_template_items': 'template_id',
    'pre_dive_session_items': 'session_id',
  };

  NativeDatabase dbAt(
    int version, {
    bool withColumn = false,
  }) => NativeDatabase.memory(
    setup: (rawDb) {
      rawDb.execute('PRAGMA user_version = $version');
      final extra = withColumn
          ? ', value_optional INTEGER NOT NULL DEFAULT 0'
          : '';
      for (final MapEntry(key: table, value: parent) in tables.entries) {
        rawDb.execute(
          'CREATE TABLE $table (id TEXT NOT NULL PRIMARY KEY, '
          '$parent TEXT NOT NULL, title TEXT NOT NULL, '
          "notes TEXT NOT NULL DEFAULT '', "
          'sort_order INTEGER NOT NULL DEFAULT 0, '
          "item_type TEXT NOT NULL DEFAULT 'check', "
          'is_required INTEGER NOT NULL DEFAULT 0, '
          'created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL$extra)',
        );
        rawDb.execute(
          'INSERT INTO $table (id, $parent, title, is_required, '
          "created_at, updated_at) VALUES ('i1', 'p1', 'Pressure', 1, 1, 1)",
        );
        if (withColumn) {
          rawDb.execute('UPDATE $table SET value_optional = 1');
        }
      }
    },
  );

  Future<void> expectStored(AppDatabase db, int valueOptional) async {
    for (final table in tables.keys) {
      final row = await db
          .customSelect(
            "SELECT title, is_required, value_optional FROM $table "
            "WHERE id = 'i1'",
          )
          .getSingle();
      expect(row.data, {
        'title': 'Pressure',
        'is_required': 1,
        'value_optional': valueOptional,
      }, reason: table);
    }
  }

  test('v750 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(750));
    expect(AppDatabase.migrationVersions, contains(750));
  });

  test('this rung is additive and did not move the sync floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(750));
  });

  // 749 climbs the rung; 750 without the columns is healed in beforeOpen.
  for (final version in [749, 750]) {
    test(
      'a database at v$version without the columns gains them, off',
      () async {
        final db = AppDatabase(dbAt(version));
        addTearDown(db.close);
        await expectStored(db, 0);
      },
    );

    test('a database at v$version with the columns keeps the choice', () async {
      final db = AppDatabase(dbAt(version, withColumn: true));
      addTearDown(db.close);
      await expectStored(db, 1);
    });
  }
}
