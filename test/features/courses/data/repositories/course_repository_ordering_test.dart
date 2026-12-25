import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart'
    show AppDatabase, DiversCompanion, DivesCompanion;
import 'package:submersion/features/courses/data/repositories/course_repository.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';

import '../../../../helpers/test_database.dart';

void main() {
  late CourseRepository repository;
  late AppDatabase db;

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
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  Course course({
    required String id,
    required String name,
    DateTime? startDate,
    DateTime? completionDate,
    String agency = 'padi',
  }) => Course(
    id: id,
    diverId: 'd1',
    name: name,
    agency: agency,
    startDate: startDate,
    completionDate: completionDate,
    createdAt: DateTime(2024),
    updatedAt: DateTime(2024),
  );

  Future<void> seedCourses() async {
    await repository.createCourse(
      course(id: 'old', name: 'Old', startDate: DateTime(2022)),
    );
    await repository.createCourse(
      course(id: 'new', name: 'New', startDate: DateTime(2024)),
    );
    await repository.createCourse(course(id: 'planned', name: 'Planned'));
  }

  test('all courses put undated courses before dated courses', () async {
    await seedCourses();

    final courses = await repository.getAllCourses();

    expect(courses.map((course) => course.id), ['planned', 'new', 'old']);
  });

  test('in-progress and agency lists keep undated courses first', () async {
    await seedCourses();

    final inProgress = await repository.getInProgressCourses();
    final byAgency = await repository.getCoursesByAgency('padi');

    expect(inProgress.map((course) => course.id), ['planned', 'new', 'old']);
    expect(byAgency.map((course) => course.id), ['planned', 'new', 'old']);
  });

  test('course search keeps undated matching courses first', () async {
    await seedCourses();

    final courses = await repository.searchCourses('');

    expect(courses.map((course) => course.id), ['planned', 'new', 'old']);
  });

  test(
    'a completed course with no start is placed by its completion',
    () async {
      await seedCourses();
      await repository.createCourse(
        course(id: 'done', name: 'Done', completionDate: DateTime(2023)),
      );

      const expected = ['planned', 'new', 'done', 'old'];
      expect((await repository.getAllCourses()).map((c) => c.id), expected);
      expect(
        (await repository.getCoursesByAgency('padi')).map((c) => c.id),
        expected,
      );
      expect((await repository.searchCourses('')).map((c) => c.id), expected);
    },
  );

  test(
    'a dive lists its courses oldest first, one with no date last',
    () async {
      await seedCourses();
      await repository.createCourse(
        course(id: 'mid', name: 'Mid', startDate: DateTime(2023)),
      );
      await db
          .into(db.dives)
          .insert(
            DivesCompanion(
              id: const Value('dive'),
              diverId: const Value('d1'),
              diveDateTime: Value(DateTime(2024).millisecondsSinceEpoch),
              createdAt: const Value(0),
              updatedAt: const Value(0),
            ),
          );
      for (final id in ['planned', 'new', 'mid', 'old']) {
        await repository.linkDiveToCourse('dive', id);
      }

      final courses = await repository.getCoursesForDive('dive');
      expect(courses.map((c) => c.id), ['old', 'mid', 'new', 'planned']);
    },
  );

  test('clearing the start of a completed course keeps it the dive\'s first '
      'course', () async {
    await seedCourses();
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: const Value('dive'),
            diverId: const Value('d1'),
            diveDateTime: Value(DateTime(2024).millisecondsSinceEpoch),
            createdAt: const Value(0),
            updatedAt: const Value(0),
          ),
        );
    await repository.linkDiveToCourse('dive', 'new');
    await repository.linkDiveToCourse('dive', 'old');

    final old = (await repository.getCourseById('old'))!;
    await repository.updateCourse(
      old.copyWith(startDate: null, completionDate: DateTime(2022, 2)),
    );
    // A third course, so the order is not the representative's alone.
    await repository.createCourse(
      course(id: 'done', name: 'Done', completionDate: DateTime(2023)),
    );
    await repository.linkDiveToCourse('dive', 'done');

    final dive = await (db.select(
      db.dives,
    )..where((t) => t.id.equals('dive'))).getSingle();
    expect(dive.courseId, 'old');
    final courses = await repository.getCoursesForDive('dive');
    expect(courses.map((c) => c.id), ['old', 'done', 'new']);
  });
}
