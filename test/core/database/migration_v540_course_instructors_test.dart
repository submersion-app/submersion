import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/courses/domain/course_instructor_ids.dart';

/// Schema v540: course_instructors (issue #5728), everyone who taught a
/// course. The rung moves each course's single instructor into the table
/// under a deterministic id, so every device makes the same row.
void main() {
  NativeDatabase dbAt(int version) => NativeDatabase.memory(
    setup: (rawDb) {
      rawDb.execute('PRAGMA user_version = $version');
      rawDb.execute(
        'CREATE TABLE buddies (id TEXT NOT NULL PRIMARY KEY, '
        'name TEXT NOT NULL)',
      );
      rawDb.execute("INSERT INTO buddies VALUES ('b1', 'Anna Lee')");
      rawDb.execute(
        'CREATE TABLE courses (id TEXT NOT NULL PRIMARY KEY, '
        'diver_id TEXT NOT NULL, name TEXT NOT NULL, '
        'agency TEXT NOT NULL, start_date INTEGER NOT NULL, '
        'completion_date INTEGER, instructor_id TEXT, '
        'instructor_name TEXT, instructor_number TEXT, '
        'certification_id TEXT, location TEXT, '
        "notes TEXT NOT NULL DEFAULT '', created_at INTEGER NOT NULL, "
        'updated_at INTEGER NOT NULL, hlc TEXT, cost REAL, '
        'cost_currency TEXT)',
      );
      rawDb.execute(
        'INSERT INTO courses (id, diver_id, name, agency, start_date, '
        'instructor_id, instructor_name, instructor_number, created_at, '
        'updated_at) VALUES '
        "('full', 'd1', 'Deep', 'padi', 1, 'b1', 'Anna Lee', '123', 10, 20), "
        "('named', 'd1', 'Nitrox', 'padi', 1, NULL, 'Marco', NULL, 30, 40), "
        "('none', 'd1', 'Rescue', 'padi', 1, NULL, NULL, NULL, 50, 60)",
      );
    },
  );

  Future<List<Map<String, Object?>>> entries(AppDatabase db) async => [
    for (final row
        in await db
            .customSelect('SELECT * FROM course_instructors ORDER BY course_id')
            .get())
      row.data,
  ];

  test('v540 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(540));
    expect(AppDatabase.migrationVersions, contains(540));
  });

  test('the new table kept the floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(540));
  });

  test('upgrading moves each single instructor into the list', () async {
    final db = AppDatabase(dbAt(520));
    addTearDown(db.close);

    final rows = await entries(db);
    expect(rows, hasLength(2));

    final full = rows.firstWhere((r) => r['course_id'] == 'full');
    expect(full['id'], courseInstructorLegacyId('full'));
    expect(full['buddy_id'], 'b1');
    expect(full['name'], 'Anna Lee');
    expect(full['number'], '123');
    expect(full['role'], 'instructor');
    expect(full['sort_order'], 0);
    expect(full['created_at'], 10);
    expect(full['updated_at'], 20);
    expect(full['hlc'], isNull);

    final named = rows.firstWhere((r) => r['course_id'] == 'named');
    expect(named['id'], courseInstructorLegacyId('named'));
    expect(named['buddy_id'], isNull);
    expect(named['name'], 'Marco');
    expect(named['number'], isNull);
  });

  test('upgrading leaves the single-instructor columns as they were', () async {
    final db = AppDatabase(dbAt(520));
    addTearDown(db.close);
    final row = await db
        .customSelect(
          "SELECT instructor_id, instructor_name, instructor_number "
          "FROM courses WHERE id = 'full'",
        )
        .getSingle();
    expect(row.data, {
      'instructor_id': 'b1',
      'instructor_name': 'Anna Lee',
      'instructor_number': '123',
    });
  });

  test('seeding again adds nothing', () async {
    final db = AppDatabase(dbAt(520));
    addTearDown(db.close);
    await entries(db);
    await db.seedCourseInstructorsFromLegacyForTesting();
    expect(await entries(db), hasLength(2));
  });
}
