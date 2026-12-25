import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/courses/data/repositories/course_instructor_edits.dart';
import 'package:submersion/features/courses/data/repositories/course_repository.dart';
import 'package:submersion/features/courses/domain/course_instructor_ids.dart';
import 'package:submersion/features/courses/domain/entities/course.dart'
    as domain;
import 'package:submersion/features/courses/domain/entities/course_instructor.dart';

import '../../../helpers/test_database.dart';

/// A course's instructors (issue #5728) are stored with the course, in
/// order, with the single-instructor columns kept as a copy of the first
/// Instructor for older versions.
void main() {
  late CourseRepository repository;
  late AppDatabase db;
  final at = DateTime(2026, 10, 11);

  setUp(() async {
    db = await setUpTestDatabase();
    repository = CourseRepository();
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.divers)
        .insert(
          DiversCompanion(
            id: const Value('d1'),
            name: const Value('Diver'),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
    await db
        .into(db.buddies)
        .insert(
          BuddiesCompanion(
            id: const Value('b1'),
            name: const Value('Anna Lee'),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
  });

  tearDown(tearDownTestDatabase);

  CourseInstructor entry(
    String id,
    CourseInstructorRole role, {
    String courseId = 'k1',
    String? buddyId,
    String? name,
    String? number,
  }) => CourseInstructor(
    id: id,
    courseId: courseId,
    buddyId: buddyId,
    name: name,
    number: number,
    role: role,
    createdAt: at,
    updatedAt: at,
  );

  domain.Course course({
    String id = 'k1',
    List<CourseInstructor> instructors = const [],
  }) => domain.Course(
    id: id,
    diverId: 'd1',
    name: 'Deep Diver',
    agency: 'padi',
    startDate: at,
    instructors: instructors,
    createdAt: at,
    updatedAt: at,
  );

  Future<Map<String, Object?>> legacyColumns(String id) async =>
      (await db
              .customSelect(
                'SELECT instructor_id, instructor_name, instructor_number '
                'FROM courses WHERE id = ?',
                variables: [Variable.withString(id)],
              )
              .getSingle())
          .data;

  Future<List<Map<String, Object?>>> storedRows() async => [
    for (final r
        in await db
            .customSelect(
              'SELECT * FROM course_instructors ORDER BY sort_order',
            )
            .get())
      r.data,
  ];

  Future<List<String>> tombstoneIds() async => [
    for (final t in await (db.select(
      db.deletionLog,
    )..where((t) => t.entityType.equals('courseInstructors'))).get())
      t.recordId,
  ];

  final three = [
    entry(
      'a',
      CourseInstructorRole.instructor,
      buddyId: 'b1',
      name: 'Anna Lee',
      number: '123',
    ),
    entry('m', CourseInstructorRole.instructor, name: 'Marco Rossi'),
    entry(
      's',
      CourseInstructorRole.assistantInstructor,
      name: 'Sam',
      number: '9',
    ),
  ];

  test('saving three entries stores them in order with roles', () async {
    await repository.createCourse(course(instructors: three));
    final read = (await repository.getCourseById('k1'))!;
    expect(read.instructors.map((e) => e.id), [
      courseInstructorLegacyId('k1'),
      'm',
      's',
    ]);
    expect(read.instructors.map((e) => e.role), [
      CourseInstructorRole.instructor,
      CourseInstructorRole.instructor,
      CourseInstructorRole.assistantInstructor,
    ]);
    expect(read.instructors.map((e) => e.sortOrder), [0, 1, 2]);
    expect(read.instructors.first.buddyId, 'b1');
    expect(read.instructors.last.number, '9');
  });

  // A device upgraded later makes its own row from the course's old columns.
  // The two are one row only when they share the id.
  test('an upgrade elsewhere makes the row a new course already has', () async {
    final created = await repository.createCourse(course(instructors: three));
    final before = await storedRows();
    expect(created.instructors.map((e) => e.id), before.map((r) => r['id']));

    await db.seedCourseInstructorsFromLegacyForTesting();

    expect(await storedRows(), before);
  });

  test('an Instructor replacing the one removed takes over its row', () async {
    await repository.createCourse(course(instructors: [three.first]));
    final stored = (await repository.getCourseById('k1'))!;
    await repository.updateCourse(
      stored.copyWith(
        instructors: [entry('n', CourseInstructorRole.instructor, name: 'Kim')],
      ),
    );

    final row = (await storedRows()).single;
    expect(row['id'], courseInstructorLegacyId('k1'));
    expect(row['name'], 'Kim');
    expect(row['buddy_id'], isNull);
    expect(await tombstoneIds(), isEmpty);
  });

  test('a stored Instructor keeps its id when it becomes the first', () async {
    await repository.createCourse(course(instructors: three));
    final stored = (await repository.getCourseById('k1'))!;
    await repository.updateCourse(
      stored.copyWith(instructors: stored.instructors.skip(1).toList()),
    );
    expect((await storedRows()).map((r) => r['id']), ['m', 's']);
    expect(await tombstoneIds(), [courseInstructorLegacyId('k1')]);
  });

  test('adding an instructor returns the id it is stored under', () async {
    await repository.createCourse(course());
    final kim = await repository.addInstructor(
      'k1',
      entry('', CourseInstructorRole.instructor, name: 'Kim'),
    );
    final sam = await repository.addInstructor(
      'k1',
      entry('', CourseInstructorRole.instructor, name: 'Sam'),
    );
    expect((await storedRows()).map((r) => r['id']), [kim, sam]);
    expect(kim, courseInstructorLegacyId('k1'));
  });

  // A mark left behind would be the one another device's later delete is
  // judged by, and the entry would come back.
  test('an entry stored again drops the mark of its old deletion', () async {
    await repository.createCourse(course(instructors: [three.first]));
    final stored = (await repository.getCourseById('k1'))!;
    await repository.updateCourse(stored.copyWith(instructors: const []));
    expect(await tombstoneIds(), [courseInstructorLegacyId('k1')]);

    await repository.updateCourse(stored);

    expect(await storedRows(), hasLength(1));
    expect(await tombstoneIds(), isEmpty);
  });

  // A sync settles the course and its instructors on separate clocks, so the
  // old columns can name somebody the list no longer does.
  test('the single instructor is read from the list, not the old '
      'columns', () async {
    await repository.createCourse(course(instructors: three));
    await repository.createCourse(
      course(
        id: 'k2',
        instructors: [entry('d', CourseInstructorRole.diveMaster, name: 'Sam')],
      ),
    );
    await db.customStatement(
      "UPDATE courses SET instructor_id = NULL, instructor_name = 'Ana', "
      "instructor_number = '1'",
    );

    final read = (await repository.getCourseById('k1'))!;
    expect(read.instructorId, 'b1');
    expect(read.instructorName, 'Anna Lee');
    expect(read.instructorNumber, '123');

    final noInstructor = (await repository.getCourseById('k2'))!;
    expect(noInstructor.instructorName, isNull);
    expect(noInstructor.instructorNumber, isNull);
  });

  test('the legacy columns copy the first Instructor', () async {
    await repository.createCourse(
      course(
        instructors: [
          entry('x', CourseInstructorRole.assistantInstructor, name: 'X'),
          entry(
            'a',
            CourseInstructorRole.instructor,
            buddyId: 'b1',
            name: 'A',
            number: '1',
          ),
        ],
      ),
    );
    expect(await legacyColumns('k1'), {
      'instructor_id': 'b1',
      'instructor_name': 'A',
      'instructor_number': '1',
    });
  });

  test('removing every Instructor clears the legacy columns', () async {
    await repository.createCourse(course(instructors: three));
    final stored = (await repository.getCourseById('k1'))!;
    await repository.updateCourse(
      stored.copyWith(instructors: [stored.instructors.last]),
    );
    expect(await legacyColumns('k1'), {
      'instructor_id': null,
      'instructor_name': null,
      'instructor_number': null,
    });
    expect(await storedRows(), hasLength(1));
  });

  test('legacy course saved twice keeps one entry', () async {
    await db.customStatement(
      'INSERT INTO courses (id, diver_id, name, agency, start_date, '
      "instructor_name, instructor_number, created_at, updated_at) VALUES "
      "('old', 'd1', 'Nitrox', 'padi', 1, 'Marco', '77', 1, 1)",
    );
    final firstRead = (await repository.getCourseById('old'))!;
    final secondRead = (await repository.getCourseById('old'))!;
    expect(firstRead.instructors.single.id, courseInstructorLegacyId('old'));

    await repository.updateCourse(firstRead);
    await repository.updateCourse(secondRead);

    final rows = await storedRows();
    expect(rows, hasLength(1));
    expect(rows.single['id'], courseInstructorLegacyId('old'));
    expect(rows.single['name'], 'Marco');
  });

  test('a removed entry is tombstoned', () async {
    await repository.createCourse(course(instructors: three));
    final stored = (await repository.getCourseById('k1'))!;
    await repository.updateCourse(
      stored.copyWith(instructors: stored.instructors.take(2).toList()),
    );
    final tombstones = await (db.select(
      db.deletionLog,
    )..where((t) => t.entityType.equals('courseInstructors'))).get();
    expect(tombstones.map((t) => t.recordId), ['s']);
  });

  // Another device's migration may have made the entry this one only reads
  // from the old columns, so removing it has to reach that device.
  test('removing an instructor held only in the old columns logs its '
      'deletion', () async {
    await db.customStatement(
      'INSERT INTO courses (id, diver_id, name, agency, start_date, '
      "instructor_name, created_at, updated_at) VALUES "
      "('old', 'd1', 'Nitrox', 'padi', 1, 'Anna', 1, 1), "
      "('kept', 'd1', 'Deep', 'padi', 1, 'Bo', 1, 1)",
    );
    final old = (await repository.getCourseById('old'))!;
    await repository.updateCourse(old.copyWith(instructors: const []));
    final kept = (await repository.getCourseById('kept'))!;
    await repository.updateCourse(kept.copyWith(notes: 'Newer'));

    final tombstones = await (db.select(
      db.deletionLog,
    )..where((t) => t.entityType.equals('courseInstructors'))).get();
    expect(tombstones.map((t) => t.recordId), [
      courseInstructorLegacyId('old'),
    ]);
  });

  test('a role a newer version wrote survives an edit here', () async {
    await repository.createCourse(course(instructors: three));
    await db.customStatement(
      "UPDATE course_instructors SET role = 'examiner' WHERE id = 'm'",
    );
    final hlc = (await storedRows())[1]['hlc'];

    final read = (await repository.getCourseById('k1'))!;
    await repository.updateCourse(read.copyWith(notes: 'Newer'));
    expect((await storedRows())[1]['role'], 'examiner');
    expect((await storedRows())[1]['hlc'], hlc);

    final again = (await repository.getCourseById('k1'))!;
    await repository.updateCourse(
      again.copyWith(
        instructors: [
          for (final e in again.instructors)
            e.id == 'm' ? e.copyWith(number: '8') : e,
        ],
      ),
    );
    expect((await storedRows())[1]['role'], 'examiner');
    expect((await storedRows())[1]['number'], '8');
  });

  test('an unchanged entry is not marked pending again', () async {
    await repository.createCourse(course(instructors: three));
    final hlcBefore = (await storedRows()).map((r) => r['hlc']).toList();
    expect(hlcBefore, everyElement(isNotNull));

    final stored = (await repository.getCourseById('k1'))!;
    final edited = [
      ...stored.instructors.take(2),
      stored.instructors.last.copyWith(number: '10'),
    ];
    await repository.updateCourse(stored.copyWith(instructors: edited));

    final hlcAfter = (await storedRows()).map((r) => r['hlc']).toList();
    expect(hlcAfter[0], hlcBefore[0]);
    expect(hlcAfter[1], hlcBefore[1]);
    expect(hlcAfter[2], isNot(hlcBefore[2]));
  });

  test('deleting the buddy keeps the typed name', () async {
    await repository.createCourse(course(instructors: three));
    await db.customStatement("DELETE FROM buddies WHERE id = 'b1'");
    final read = (await repository.getCourseById('k1'))!;
    expect(read.instructors.first.buddyId, isNull);
    expect(read.instructors.first.name, 'Anna Lee');
  });

  test('blank entries are not stored', () async {
    await repository.createCourse(
      course(
        instructors: [
          entry('blank', CourseInstructorRole.instructor, name: '  '),
          entry('m', CourseInstructorRole.diveMaster, name: 'Marco'),
        ],
      ),
    );
    final rows = await storedRows();
    expect(rows.map((r) => r['id']), ['m']);
    expect(rows.single['sort_order'], 0);
  });

  test('deleting the course tombstones its entries', () async {
    await repository.createCourse(course(instructors: three));
    await repository.deleteCourse('k1');
    expect(await storedRows(), isEmpty);
    final tombstones = await (db.select(
      db.deletionLog,
    )..where((t) => t.entityType.equals('courseInstructors'))).get();
    expect(tombstones.map((t) => t.recordId).toSet(), {
      courseInstructorLegacyId('k1'),
      'm',
      's',
    });
  });

  test('a course that is gone takes no instructor and no save', () async {
    final kim = entry('n', CourseInstructorRole.instructor, name: 'Kim');
    await expectLater(repository.addInstructor('k1', kim), throwsStateError);
    await expectLater(
      repository.updateCourse(course(instructors: [kim])),
      throwsStateError,
    );
    expect(await storedRows(), isEmpty);
  });

  test('getAllCourses loads instructors for every course', () async {
    await repository.createCourse(course(instructors: three));
    await repository.createCourse(
      course(
        id: 'k2',
        instructors: [
          entry(
            'z',
            CourseInstructorRole.instructor,
            courseId: 'k2',
            name: 'Zoe',
          ),
        ],
      ),
    );
    final all = await repository.getAllCourses();
    final byId = {for (final c in all) c.id: c};
    expect(byId['k1']!.instructors, hasLength(3));
    expect(byId['k2']!.instructors.single.name, 'Zoe');
  });

  test('a change to instructors alone wakes the course watch', () async {
    await repository.createCourse(course(instructors: three));
    final woke = repository.watchCoursesChanges().first.timeout(
      const Duration(seconds: 5),
    );
    // A typed write, as the store and a sync apply make, announces its table.
    await (db.update(db.courseInstructors)..where((t) => t.id.equals('m')))
        .write(const CourseInstructorsCompanion(name: Value('Marco R.')));
    await expectLater(woke, completes);
  });
}
