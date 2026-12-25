import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/dive_course_links_schema.dart';
import 'package:submersion/core/query/compiler/query_compiler.dart';
import 'package:submersion/core/query/compiler/query_validator.dart';
import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/core/query/syntax/query_parser.dart';
import 'package:submersion/core/query/units/unit_prefs.dart';
import 'package:submersion/features/query/app_query_registry.dart';

import '../../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  const now = 1735689600000;

  setUp(() async {
    db = await setUpTestDatabase();
    Future<void> sql(String s) => db.customStatement(s);
    await sql(
      'INSERT INTO divers (id, name, created_at, updated_at) '
      "VALUES ('me', 'Me', $now, $now)",
    );
    await sql(
      'INSERT INTO buddies (id, name, created_at, updated_at) '
      "VALUES ('ian', 'Ian', $now, $now)",
    );
    await sql(
      'INSERT INTO courses (id, diver_id, name, agency, start_date, '
      'completion_date, instructor_id, certification_id, location, '
      'created_at, updated_at) VALUES '
      "('aow', 'me', 'AOW', 'padi', $now, $now, 'ian', NULL, 'Bonaire Dive', "
      '$now, $now), '
      "('tec', 'me', 'Tec 40', 'tdi', $now, NULL, NULL, 'cTec', NULL, $now, "
      '$now)',
    );
    await sql(
      'INSERT INTO certifications (id, diver_id, course_id, name, agency, '
      "created_at, updated_at) VALUES ('cAow', 'me', 'aow', 'AOW card', "
      "'padi', $now, $now), ('cTec', 'me', NULL, 'Tec card', 'tdi', $now, "
      '$now)',
    );
    await sql(
      'INSERT INTO dives (id, dive_date_time, course_id, created_at, '
      "updated_at) VALUES ('d1', $now, 'aow', $now, $now)",
    );
    // The representative link reaches dive_courses as an open or a sync
    // apply would carry it (#2515).
    await seedDiveCourseLinks(db);
  });
  tearDown(tearDownTestDatabase);

  final courses = appQueryRegistry.entityFor(QuerySubject.courses);
  final parser = QueryParser(
    appQueryRegistry,
    courses,
    ParseContext(
      prefs: kMetricPrefs,
      now: DateTime(2026, 9, 28),
      names: const MapNameResolver({}),
    ),
  );

  Future<Set<String>> ids(String text) async {
    final parsed = parser.parse(text);
    expect(parsed, isA<ParseOk>(), reason: '$parsed');
    final node = (parsed as ParseOk).node;
    expect(validateQuery(node, courses, appQueryRegistry), isEmpty);
    final q = compileQuery(node, courses, appQueryRegistry);
    final rows = await db
        .customSelect(
          q.idSubquery(),
          variables: [for (final p in q.params) Variable(p)],
        )
        .get();
    return rows.map((r) => r.read<String>('id')).toSet();
  }

  test('agency, instructor, certification and dives are queryable', () async {
    expect(await ids('agency = tdi'), {'tec'});
    expect(await ids('instructor.name = Ian'), {'aow'});
    // The certification side is the truth since v288 (#2515): Tec's
    // course-side-only pointer is a stale representative, not a link.
    expect(await ids('certification.name = "AOW card"'), {'aow'});
    expect(await ids('certification.name = "Tec card"'), isEmpty);
    expect(await ids('dives:any'), {'aow'});
    expect(await ids('completionDate:none'), {'tec'});
    expect(await ids('"bonaire"'), {'aow'});
  });

  test('a dive shared by two courses counts for both (#2515)', () async {
    await db.customStatement(
      'INSERT INTO dive_courses (id, dive_id, course_id, created_at) '
      "VALUES ('l2', 'd1', 'tec', $now)",
    );
    expect(await ids('dives:any'), {'aow', 'tec'});
  });

  // Several people taught a course (issue #5728): the name and the buddy
  // match any of its entries, and a course an older version wrote, with no
  // entries yet, still matches through its single-instructor columns.
  group('instructors (#5728)', () {
    setUp(() async {
      Future<void> sql(String s) => db.customStatement(s);
      await sql(
        'INSERT INTO buddies (id, name, created_at, updated_at) '
        "VALUES ('kim', 'Kim', $now, $now)",
      );
      await sql(
        'INSERT INTO course_instructors (id, course_id, buddy_id, name, '
        'role, sort_order, created_at, updated_at) VALUES '
        "('e1', 'tec', NULL, 'Anna Lee', 'instructor', 0, $now, $now), "
        "('e2', 'tec', 'kim', 'Marco Rossi', 'assistantInstructor', 1, "
        '$now, $now)',
      );
      await sql("UPDATE courses SET instructor_name = 'Ian' WHERE id = 'aow'");
    });

    test('the name matches any entry', () async {
      expect(await ids('instructorName ~ "Rossi"'), {'tec'});
      expect(await ids('instructorName ~ "Anna"'), {'tec'});
    });

    test('= and != ask about each instructor, folding case', () async {
      expect(await ids('instructorName = "Marco Rossi"'), {'tec'});
      expect(await ids('instructorName = "anna lee"'), {'tec'});
      expect(await ids('instructorName != "Anna Lee"'), {'aow'});
      expect(await ids('instructorName = "Ian"'), {'aow'});
    });

    test('a course with no entries matches its old single name', () async {
      expect(await ids('instructorName ~ "Ian"'), {'aow'});
    });

    test('no name anywhere is none', () async {
      await db.customStatement(
        "UPDATE courses SET instructor_name = NULL WHERE id = 'aow'",
      );
      expect(await ids('instructorName:none'), {'aow'});
    });

    test('the buddy matches through any entry', () async {
      expect(await ids('instructor.name = Kim'), {'tec'});
      expect(await ids('instructor.name = Ian'), {'aow'});
    });

    // An older version can still change the old columns; the course page
    // shows its entries, so a search must not answer from the columns.
    test('the old columns do not count once a course has entries', () async {
      await db.customStatement(
        "UPDATE courses SET instructor_id = 'ian', instructor_name = 'Bob' "
        "WHERE id = 'tec'",
      );
      expect(await ids('instructor.name = Ian'), {'aow'});
      expect(await ids('instructorName ~ "Bob"'), isEmpty);

      await db.customStatement('UPDATE course_instructors SET name = NULL');
      expect(await ids('instructorName ~ "Bob"'), isEmpty);
      expect(await ids('instructorName:none'), {'tec'});
    });
  });
}
