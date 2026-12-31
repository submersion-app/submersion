import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v480: pre_dive_session_items gains reconfirmed_at and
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

  test('v480 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(480));
    expect(AppDatabase.migrationVersions, contains(480));
    expect(
      AppDatabase.migrationStepCount(479),
      AppDatabase.migrationStepCount(480) + 1,
    );
  });

  test('the columns are additive and did not move the sync floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(480));
  });

  test('upgrade from 479 adds all three columns and keeps the row', () async {
    final db = AppDatabase(dbAt(479));
    addTearDown(db.close);
    expect(await item(db), {
      'title': 'Cell check',
      'completed_at': 100,
      'reconfirmed_at': null,
      'recheck_failed_at': null,
    });
    expect(await pauseMinutes(db), 10);
  });

  test('beforeOpen heals a database already at v480 that lacks them', () async {
    final db = AppDatabase(dbAt(480));
    addTearDown(db.close);
    final row = await item(db);
    expect(row['reconfirmed_at'], isNull);
    expect(row['recheck_failed_at'], isNull);
    expect(await pauseMinutes(db), 10);
  });

  for (final version in [479, 480]) {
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
    final db = AppDatabase(dbAt(479, withItems: false));
    addTearDown(db.close);
    expect(await pauseMinutes(db), 10);
  });
}
