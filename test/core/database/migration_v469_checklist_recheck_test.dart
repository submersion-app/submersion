import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v469: pre_dive_session_items gains reconfirmed_at and
/// recheck_failed_at, the diver's two answers at a pause re-check, and
/// diver_settings gains checklist_recheck_minutes, how long a pause must be
/// (issue #6075). The two times are nullable with no backfill; the setting is
/// not null and defaults to 10.
void main() {
  NativeDatabase dbAt(
    int version, {
    bool withColumns = false,
    bool withItems = true,
  }) => NativeDatabase.memory(
    setup: (rawDb) {
      rawDb.execute('PRAGMA user_version = $version');
      if (withItems) {
        final extra = withColumns
            ? ', reconfirmed_at INTEGER, recheck_failed_at INTEGER'
            : '';
        rawDb.execute('''
          CREATE TABLE pre_dive_session_items (
            id TEXT NOT NULL PRIMARY KEY,
            session_id TEXT NOT NULL,
            title TEXT NOT NULL,
            item_type TEXT NOT NULL DEFAULT 'check',
            state TEXT NOT NULL DEFAULT 'pending',
            completed_at INTEGER,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL$extra
          )
        ''');
        rawDb.execute(
          'INSERT INTO pre_dive_session_items '
          '(id, session_id, title, state, completed_at, created_at, '
          'updated_at) '
          "VALUES ('i1', 's1', 'Cell check', 'done', 100, 100, 100)",
        );
        if (withColumns) {
          rawDb.execute(
            'UPDATE pre_dive_session_items '
            'SET reconfirmed_at = 200, recheck_failed_at = 50',
          );
        }
      }
      final settingsExtra = withColumns
          ? ', checklist_recheck_minutes INTEGER NOT NULL DEFAULT 10'
          : '';
      rawDb.execute(
        'CREATE TABLE diver_settings (id TEXT NOT NULL PRIMARY KEY, '
        'diver_id TEXT NOT NULL$settingsExtra)',
      );
      rawDb.execute(
        "INSERT INTO diver_settings (id, diver_id) VALUES ('ds1', 'd1')",
      );
      if (withColumns) {
        rawDb.execute(
          'UPDATE diver_settings SET checklist_recheck_minutes = 30',
        );
      }
    },
  );

  Future<Map<String, Object?>> item(AppDatabase db) async =>
      (await db
              .customSelect(
                'SELECT title, completed_at, reconfirmed_at, '
                'recheck_failed_at FROM pre_dive_session_items',
              )
              .getSingle())
          .data;

  Future<int> pauseMinutes(AppDatabase db) async =>
      (await db
              .customSelect(
                'SELECT checklist_recheck_minutes FROM diver_settings',
              )
              .getSingle())
          .read<int>('checklist_recheck_minutes');

  test('v469 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(469));
    expect(AppDatabase.migrationVersions, contains(469));
    expect(
      AppDatabase.migrationStepCount(468),
      AppDatabase.migrationStepCount(469) + 1,
    );
  });

  test('the columns are additive and did not move the sync floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(469));
  });

  test('upgrade from 468 adds all three columns and keeps the row', () async {
    final db = AppDatabase(dbAt(468));
    addTearDown(db.close);
    expect(await item(db), {
      'title': 'Cell check',
      'completed_at': 100,
      'reconfirmed_at': null,
      'recheck_failed_at': null,
    });
    expect(await pauseMinutes(db), 10);
  });

  test('beforeOpen heals a database already at v469 that lacks them', () async {
    final db = AppDatabase(dbAt(469));
    addTearDown(db.close);
    final row = await item(db);
    expect(row['reconfirmed_at'], isNull);
    expect(row['recheck_failed_at'], isNull);
    expect(await pauseMinutes(db), 10);
  });

  for (final version in [468, 469]) {
    test('the asserts are idempotent at v$version', () async {
      final db = AppDatabase(dbAt(version, withColumns: true));
      addTearDown(db.close);
      final row = await item(db);
      expect(row['reconfirmed_at'], 200);
      expect(row['recheck_failed_at'], 50);
      expect(await pauseMinutes(db), 30);
    });
  }

  test('a database with no session items table still upgrades', () async {
    final db = AppDatabase(dbAt(468, withItems: false));
    addTearDown(db.close);
    expect(await pauseMinutes(db), 10);
  });
}
