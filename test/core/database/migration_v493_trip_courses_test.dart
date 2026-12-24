import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/change_log/change_log_policy.dart';
import 'package:submersion/core/database/database.dart';

/// Schema v493: trip_courses, the courses a diver takes on a trip and the
/// days they run (issue #5913). A new synced table, so the sync floor holds.
void main() {
  Future<Set<String>> columns(AppDatabase db) async => {
    for (final c
        in await db.customSelect("PRAGMA table_info('trip_courses')").get())
      c.read<String>('name'),
  };

  test('v493 is in the migration ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(493));
    expect(AppDatabase.migrationVersions, contains(493));
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(493));
  });

  test('a fresh database has the table and its columns', () async {
    final db = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    addTearDown(db.close);

    expect(await columns(db), {
      'id',
      'trip_id',
      'course_id',
      'days',
      'created_at',
      'updated_at',
      'hlc',
    });
    final keys = await db
        .customSelect("PRAGMA foreign_key_list('trip_courses')")
        .get();
    expect(
      {
        for (final k in keys)
          k.read<String>('table'): k.read<String>('on_delete'),
      },
      {'trips': 'CASCADE', 'courses': 'CASCADE'},
    );
  });

  test('a course is on a trip once', () async {
    final db = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    addTearDown(db.close);
    await db.customStatement(
      "INSERT INTO divers (id, name, created_at, updated_at) "
      "VALUES ('d', 'Ana', 0, 0)",
    );
    await db.customStatement(
      "INSERT INTO trips (id, name, start_date, end_date, created_at, "
      "updated_at) VALUES ('t', 'Trip', 0, 0, 0, 0)",
    );
    await db.customStatement(
      "INSERT INTO courses (id, diver_id, name, agency, start_date, "
      "created_at, updated_at) VALUES ('c', 'd', 'Rescue', 'padi', 0, 0, 0)",
    );
    Future<void> link(String id) => db.customStatement(
      'INSERT INTO trip_courses (id, trip_id, course_id, created_at, '
      "updated_at) VALUES ('$id', 't', 'c', 0, 0)",
    );
    await link('a');
    await expectLater(link('b'), throwsA(anything));
  });

  /// A database stamped [version] that has a media table and no trip_courses.
  NativeDatabase dbAt(int version) => NativeDatabase.memory(
    setup: (raw) {
      raw.execute('PRAGMA user_version = $version');
      raw.execute('CREATE TABLE media (id TEXT NOT NULL PRIMARY KEY)');
    },
  );

  test('an older database gains the table', () async {
    final db = AppDatabase(dbAt(462));
    addTearDown(db.close);

    expect(await columns(db), contains('days'));
  });

  test(
    'beforeOpen creates the table on a current database missing it',
    () async {
      final db = AppDatabase(dbAt(AppDatabase.currentSchemaVersion));
      addTearDown(db.close);

      expect(await columns(db), contains('days'));
    },
  );

  test('the change log files a link under its trip', () {
    expect(changeLogTables['trip_courses'], ChangeLogClass.tracked);
    expect(changeLogParents['trip_courses']?.rootTable, 'trips');
    expect(changeLogParents['trip_courses']?.column, 'trip_id');
  });
}
