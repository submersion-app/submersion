import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v640: courses may be planned before the start date is known
/// (issue #5677). The nullable start date changes sync compatibility, so the
/// floor moves with this rung.
void main() {
  NativeDatabase dbAt(int version) => NativeDatabase.memory(
    setup: (rawDb) {
      rawDb.execute('PRAGMA user_version = $version');
      rawDb.execute(
        'CREATE TABLE courses (id TEXT NOT NULL PRIMARY KEY, '
        'diver_id TEXT NOT NULL, name TEXT NOT NULL, agency TEXT NOT NULL, '
        'start_date INTEGER NOT NULL, completion_date INTEGER, '
        'notes TEXT NOT NULL DEFAULT \'\', created_at INTEGER NOT NULL, '
        'updated_at INTEGER NOT NULL)',
      );
      rawDb.execute(
        'INSERT INTO courses (id, diver_id, name, agency, start_date, '
        'created_at, updated_at) VALUES (\'c1\', \'d1\', \'Rescue\', '
        '\'padi\', 1000, 1000, 1000)',
      );
    },
  );

  test('v640 raises the schema and compatibility floor', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(640));
    expect(AppDatabase.migrationVersions, contains(640));
    expect(
      AppDatabase.minimumCompatibleSchemaVersion,
      greaterThanOrEqualTo(640),
    );
  });

  test('upgrading from v520 makes course start_date nullable', () async {
    final db = AppDatabase(dbAt(520));
    addTearDown(db.close);

    final columns = await db.customSelect("PRAGMA table_info('courses')").get();
    final startDate = columns.singleWhere(
      (row) => row.read<String>('name') == 'start_date',
    );
    expect(startDate.read<int>('notnull'), 0);

    final row = await db
        .customSelect('SELECT id, start_date FROM courses')
        .getSingle();
    expect(row.read<String>('id'), 'c1');
    expect(row.read<int>('start_date'), 1000);
  });

  test(
    'beforeOpen repairs a current database with a required start_date',
    () async {
      final db = AppDatabase(dbAt(AppDatabase.currentSchemaVersion));
      addTearDown(db.close);

      final columns = await db
          .customSelect("PRAGMA table_info('courses')")
          .get();
      final startDate = columns.singleWhere(
        (row) => row.read<String>('name') == 'start_date',
      );
      expect(startDate.read<int>('notnull'), 0);
    },
  );

  // The rebuild drops and renames the courses table, and the instructors
  // reference it with ON DELETE CASCADE (v610, issue #5728). The rung covers
  // the upgrade; at the current version beforeOpen does it, with foreign keys
  // already on.
  for (final version in [620, AppDatabase.currentSchemaVersion]) {
    test(
      'making the start date nullable at v$version keeps the instructors',
      () async {
        final db = AppDatabase(
          NativeDatabase.memory(
            setup: (rawDb) {
              rawDb.execute('PRAGMA user_version = $version');
              rawDb.execute(
                'CREATE TABLE courses (id TEXT NOT NULL PRIMARY KEY, '
                'diver_id TEXT NOT NULL, name TEXT NOT NULL, '
                'agency TEXT NOT NULL, start_date INTEGER NOT NULL, '
                'completion_date INTEGER, instructor_id TEXT, '
                'instructor_name TEXT, instructor_number TEXT, '
                "notes TEXT NOT NULL DEFAULT '', created_at INTEGER NOT NULL, "
                'updated_at INTEGER NOT NULL)',
              );
              rawDb.execute(
                'CREATE TABLE course_instructors (id TEXT NOT NULL PRIMARY KEY, '
                'course_id TEXT NOT NULL REFERENCES courses (id) '
                'ON DELETE CASCADE, buddy_id TEXT, name TEXT, number TEXT, '
                "role TEXT NOT NULL DEFAULT 'instructor', "
                'sort_order INTEGER NOT NULL DEFAULT 0, '
                'created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, '
                'hlc TEXT)',
              );
              rawDb.execute(
                'INSERT INTO courses (id, diver_id, name, agency, start_date, '
                "created_at, updated_at) VALUES ('c1', 'd1', 'Rescue', 'padi', "
                '1000, 1000, 1000)',
              );
              rawDb.execute(
                'INSERT INTO course_instructors (id, course_id, name, '
                "created_at, updated_at) VALUES ('i1', 'c1', 'Anna', 1000, 1000)",
              );
            },
          ),
        );
        addTearDown(db.close);

        final columns = await db
            .customSelect("PRAGMA table_info('courses')")
            .get();
        expect(
          columns
              .singleWhere((row) => row.read<String>('name') == 'start_date')
              .read<int>('notnull'),
          0,
        );
        final instructors = await db
            .customSelect('SELECT course_id, name FROM course_instructors')
            .get();
        expect(instructors.map((r) => r.data), [
          {'course_id': 'c1', 'name': 'Anna'},
        ]);
      },
    );
  }
}
