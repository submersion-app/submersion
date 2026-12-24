import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/features/courses/domain/course_instructor_ids.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/domain/entities/course_instructor.dart';

final _at = DateTime(2026, 10, 11);

CourseInstructor _entry(
  String id,
  CourseInstructorRole role, {
  String? name,
  int sortOrder = 0,
}) => CourseInstructor(
  id: id,
  courseId: 'c1',
  name: name,
  role: role,
  sortOrder: sortOrder,
  createdAt: _at,
  updatedAt: _at,
);

Course _course({
  String? instructorId,
  String? instructorName,
  String? instructorNumber,
  List<CourseInstructor> instructors = const [],
}) => Course(
  id: 'c1',
  diverId: 'd1',
  name: 'Deep Diver',
  agency: 'padi',
  startDate: _at,
  instructorId: instructorId,
  instructorName: instructorName,
  instructorNumber: instructorNumber,
  instructors: instructors,
  createdAt: DateTime(2026, 1, 2),
  updatedAt: DateTime(2026, 3, 4),
);

void main() {
  group('CourseInstructorRole', () {
    test('an unknown role slug reads as Instructor', () {
      expect(
        CourseInstructorRole.fromSlug('examiner'),
        CourseInstructorRole.instructor,
      );
      expect(
        CourseInstructorRole.fromSlug(null),
        CourseInstructorRole.instructor,
      );
    });

    test('each role reads back from its slug', () {
      for (final role in CourseInstructorRole.values) {
        expect(CourseInstructorRole.fromSlug(role.name), role);
      }
      expect(
        CourseInstructorRole.fromSlug('diveMaster'),
        CourseInstructorRole.diveMaster,
      );
    });
  });

  test('the legacy id is stable and per course', () {
    expect(courseInstructorLegacyId('c1'), courseInstructorLegacyId('c1'));
    expect(
      courseInstructorLegacyId('c1'),
      isNot(courseInstructorLegacyId('c2')),
    );
    expect(
      courseInstructorLegacyId('c1'),
      const Uuid().v5(
        Namespace.url.value,
        'submersion:course-instructor-legacy:c1',
      ),
    );
  });

  group('courseInstructorRepresentative', () {
    test('is the first Instructor, not the first entry', () {
      final a = _entry('a', CourseInstructorRole.instructor, name: 'A');
      final entries = [
        _entry('x', CourseInstructorRole.assistantInstructor, name: 'X'),
        a,
        _entry('b', CourseInstructorRole.instructor, name: 'B'),
      ];
      expect(courseInstructorRepresentative(entries), a);
    });

    test('is null when no entry is an Instructor', () {
      expect(
        courseInstructorRepresentative([
          _entry('x', CourseInstructorRole.assistantInstructor),
          _entry('y', CourseInstructorRole.diveMaster),
        ]),
        isNull,
      );
      expect(courseInstructorRepresentative(const []), isNull);
    });
  });

  group('courseInstructorsOrLegacy', () {
    test(
      'a course with no rows reads its legacy columns as one Instructor',
      () {
        final course = _course(
          instructorId: 'b1',
          instructorName: 'Anna',
          instructorNumber: '12',
        );
        final entries = courseInstructorsOrLegacy(course, const []);
        expect(entries, hasLength(1));
        final e = entries.single;
        expect(e.id, courseInstructorLegacyId('c1'));
        expect(e.courseId, 'c1');
        expect(e.role, CourseInstructorRole.instructor);
        expect(e.buddyId, 'b1');
        expect(e.name, 'Anna');
        expect(e.number, '12');
        expect(e.sortOrder, 0);
        expect(e.createdAt, course.createdAt);
        expect(e.updatedAt, course.updatedAt);
      },
    );

    test('a number alone is enough to read a legacy instructor', () {
      expect(
        courseInstructorsOrLegacy(_course(instructorNumber: '7'), const []),
        hasLength(1),
      );
    });

    test('a course with rows ignores its legacy columns', () {
      final rows = [_entry('r', CourseInstructorRole.diveMaster, name: 'R')];
      expect(
        courseInstructorsOrLegacy(_course(instructorName: 'Old'), rows),
        rows,
      );
    });

    test('a course with neither has no instructors', () {
      expect(courseInstructorsOrLegacy(_course(), const []), isEmpty);
    });
  });

  test('isBlank ignores whitespace', () {
    expect(
      _entry('e', CourseInstructorRole.instructor, name: '  ').isBlank,
      isTrue,
    );
    expect(
      _entry(
        'e',
        CourseInstructorRole.instructor,
      ).copyWith(number: '', buddyId: null).isBlank,
      isTrue,
    );
    expect(
      _entry('e', CourseInstructorRole.instructor, name: 'A').isBlank,
      isFalse,
    );
    expect(
      _entry(
        'e',
        CourseInstructorRole.instructor,
      ).copyWith(number: '1').isBlank,
      isFalse,
    );
    expect(
      _entry(
        'e',
        CourseInstructorRole.instructor,
      ).copyWith(buddyId: 'b').isBlank,
      isFalse,
    );
  });

  test('copyWith can clear the buddy, name and number', () {
    final full = _entry(
      'e',
      CourseInstructorRole.instructor,
      name: 'A',
    ).copyWith(buddyId: 'b', number: '1');
    final cleared = full.copyWith(
      clearBuddyId: true,
      clearName: true,
      clearNumber: true,
    );
    expect(cleared.buddyId, isNull);
    expect(cleared.name, isNull);
    expect(cleared.number, isNull);
  });

  test('instructors take part in course equality', () {
    final one = _course(
      instructors: [_entry('a', CourseInstructorRole.instructor, name: 'A')],
    );
    expect(one, isNot(_course()));
    expect(one, _course(instructors: [...one.instructors]));
    expect(_course().copyWith(instructors: one.instructors), one);
    expect(one.clearCompletionDate().instructors, one.instructors);
  });

  test('instructorDisplay names every instructor written down', () {
    expect(
      _course(
        instructorName: 'Old',
        instructors: [
          _entry('a', CourseInstructorRole.instructor, name: 'Anna'),
          _entry('b', CourseInstructorRole.instructor, name: '  '),
          _entry('s', CourseInstructorRole.diveMaster, name: 'Sam'),
        ],
      ).instructorDisplay,
      'Anna, Sam',
    );
    expect(
      _course(instructorName: 'Old').instructorDisplay,
      'Unknown Instructor',
    );
  });
}
