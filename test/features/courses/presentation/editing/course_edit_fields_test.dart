import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/domain/entities/course_instructor.dart';
import 'package:submersion/features/courses/presentation/editing/course_edit_fields.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// The course page's values and the rules its form keeps (issue #4527,
/// phase 3).
void main() {
  final course = Course(
    id: 'k1',
    diverId: 'd',
    name: 'Rescue',
    agency: 'padi',
    startDate: DateTime(2026, 3, 1),
    completionDate: DateTime(2026, 3, 9),
    instructorId: 'b1',
    instructorName: 'Sam',
    instructorNumber: '77',
    location: 'Reef Shop',
    notes: 'Good',
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  test('switching completed on fills today', () {
    final today = DateTime(2026, 11, 19, 10, 30);
    expect(courseCompletedSwitched(true, now: today), today);
  });

  test('switching it off clears it', () {
    expect(courseCompletedSwitched(false), isNull);
  });

  test('a start after the completion date pulls it along', () {
    final picked = courseStartPicked(
      DateTime(2026, 4, 1),
      DateTime(2026, 3, 9),
    );
    expect(picked.start, DateTime(2026, 4, 1));
    expect(picked.completion, DateTime(2026, 4, 1));
  });

  test('a start before the completion date leaves it', () {
    final picked = courseStartPicked(
      DateTime(2026, 2, 1),
      DateTime(2026, 3, 9),
    );
    expect(picked.completion, DateTime(2026, 3, 9));
  });

  test('a blank name is invalid', () {
    expect(courseNameValid('  '), isFalse);
    expect(courseNameValid('Rescue'), isTrue);
  });

  test('bounds clamp a future start\'s completion picker', () {
    final bounds = courseDatePickerBounds(
      isStart: false,
      start: DateTime(2027, 6, 1),
      now: DateTime(2026, 11, 19),
    );
    expect(bounds.first, DateTime(2027, 6, 1));
    expect(bounds.last, DateTime(2100));
    expect(bounds.initial, DateTime(2027, 6, 1));
  });

  test('the start picker opens on the start, from 1950', () {
    final bounds = courseDatePickerBounds(
      isStart: true,
      start: DateTime(2028, 1, 1),
    );
    expect(bounds.first, DateTime(1950));
    expect(bounds.initial, DateTime(2028, 1, 1));
  });

  test('an undated course completion picker also opens from 1950', () {
    final bounds = courseDatePickerBounds(
      isStart: false,
      start: DateTime(1950),
      now: DateTime(2026, 11, 19),
    );

    expect(bounds.first, DateTime(1950));
    expect(bounds.initial, DateTime(2026, 11, 19));
  });

  test('each field writes only its own value', () {
    final session = EditSession(course)
      ..set(courseNameField, ' Advanced ')
      ..set(courseLocationField, '  ')
      ..set(courseCompletionDateField, null);

    final applied = session.applyTo(course);

    expect(applied.name, 'Advanced');
    expect(applied.location, isNull);
    expect(applied.completionDate, isNull);
    expect(applied.instructorId, 'b1');
    expect(applied.instructorName, 'Sam');
    expect(applied.instructorNumber, '77');
    expect(applied.notes, 'Good');
    expect(applied.agency, 'padi');
    expect(applied.startDate, DateTime(2026, 3, 1));
  });

  test('each field belongs to its card', () {
    expect(courseNameField.cardId, 'status');
    expect(courseAgencyField.cardId, 'details');
    expect(courseStartDateField.cardId, 'details');
    expect(courseCompletionDateField.cardId, 'details');
    expect(courseLocationField.cardId, 'details');
    expect(courseInstructorsField.cardId, 'instructor');
    expect(courseNotesField.cardId, 'notes');
  });

  group('instructors (#5728)', () {
    CourseInstructor entry(
      String id, {
      String? name,
      String? number,
      String? buddyId,
      CourseInstructorRole role = CourseInstructorRole.instructor,
      int sortOrder = 0,
    }) => CourseInstructor(
      id: id,
      courseId: 'k1',
      name: name,
      number: number,
      buddyId: buddyId,
      role: role,
      sortOrder: sortOrder,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

    test('blank entries are dropped and positions renumbered', () {
      final written = courseInstructorsField.write(course, (
        base: const [],
        entries: [
          entry('blank', name: '  ', sortOrder: 4),
          entry('m', name: ' Marco ', number: ' ', sortOrder: 7),
          entry('s', name: 'Sam', role: CourseInstructorRole.diveMaster),
        ],
      ));
      expect(written.instructors.map((e) => e.id), ['m', 's']);
      expect(written.instructors.map((e) => e.sortOrder), [0, 1]);
      expect(written.instructors.first.name, 'Marco');
      expect(written.instructors.first.number, isNull);
      expect(written.instructors.last.role, CourseInstructorRole.diveMaster);
    });

    test('equality ignores surrounding spaces, not roles', () {
      bool same(List<CourseInstructor> a, List<CourseInstructor> b) =>
          courseInstructorsField.equals!(
            (base: const [], entries: a),
            (base: const [], entries: b),
          );
      final a = [entry('m', name: 'Marco')];
      expect(same(a, [entry('m', name: 'Marco  ')]), isTrue);
      expect(
        same(a, [
          entry('m', name: 'Marco', role: CourseInstructorRole.diveMaster),
        ]),
        isFalse,
      );
      expect(same(a, const []), isFalse);
    });

    // A sync can store an entry while the card is open: the save must not
    // delete what the diver never saw, only what they removed.
    test('an entry stored during the sitting is kept', () {
      final anna = entry('a', name: 'Anna');
      final gone = entry('g', name: 'Gone');
      final marco = entry('m', name: 'Marco');
      final opened = course.copyWith(instructors: [anna, gone]);
      final session = EditSession(opened)
        ..set(courseInstructorsField, (
          base: opened.instructors,
          entries: [anna.copyWith(number: '5')],
        ));

      final saved = session.applyTo(
        opened.copyWith(instructors: [anna, gone, marco]),
      );

      expect(saved.instructors.map((e) => e.id), ['a', 'm']);
      expect(saved.instructors.first.number, '5');
      expect(saved.instructors.map((e) => e.sortOrder), [0, 1]);
    });

    // An entry the diver left alone follows what a sync stored meanwhile:
    // writing it back would undo the other device's change everywhere.
    test('an entry left alone follows its stored copy', () {
      final anna = entry('a', name: 'Anna');
      final sam = entry('s', name: 'Sam', number: '1');
      final gone = entry('g', name: 'Gone');
      final opened = course.copyWith(instructors: [anna, sam, gone]);
      final session = EditSession(opened)
        ..set(courseInstructorsField, (
          base: opened.instructors,
          entries: [
            anna.copyWith(number: '5'),
            sam,
            gone,
          ],
        ));

      final saved = session.applyTo(
        opened.copyWith(
          instructors: [
            anna,
            sam.copyWith(number: '2'),
          ],
        ),
      );

      expect(saved.instructors.map((e) => (e.id, e.number)), [
        ('a', '5'),
        ('s', '2'),
      ]);
    });

    test('an entry changed here is written though it was removed there', () {
      final anna = entry('a', name: 'Anna');
      final opened = course.copyWith(instructors: [anna]);
      final session = EditSession(opened)
        ..set(courseInstructorsField, (
          base: opened.instructors,
          entries: [anna.copyWith(number: '5')],
        ));

      final saved = session.applyTo(opened.copyWith(instructors: const []));

      expect(saved.instructors.single.number, '5');
    });

    test('another field keeps the instructors', () {
      final withList = course.copyWith(instructors: [entry('m', name: 'M')]);
      final applied = (EditSession(
        withList,
      )..set(courseNotesField, 'Newer')).applyTo(withList);
      expect(applied.instructors, withList.instructors);
    });

    test('the list belongs to the Instructors card', () {
      expect(courseInstructorsField.cardId, 'instructor');
    });
  });

  group('cost (#5912)', () {
    final costed = course.copyWith(cost: 450.5, costCurrency: 'EUR');

    test('clearing the cost stores none', () {
      final after = courseCostField.write(costed, null);
      expect(after.cost, isNull);
      expect(after.costCurrency, 'EUR');
      expect(after.location, 'Reef Shop');
      expect(after.completionDate, DateTime(2026, 3, 9));
    });

    test('writing the cost keeps the currency', () {
      final after = courseCostField.write(costed, 99);
      expect(after.cost, 99);
      expect(after.costCurrency, 'EUR');
    });

    test('a currency write keeps the cost', () {
      final after = courseCostCurrencyField.write(costed, 'GBP');
      expect(after.cost, 450.5);
      expect(after.costCurrency, 'GBP');
    });

    test('a location write keeps the cost', () {
      final after = courseLocationField.write(costed, 'Blue Hole');
      expect(after.cost, 450.5);
      expect(after.costCurrency, 'EUR');
    });

    test('both are Details values', () {
      expect(courseCostField.cardId, 'details');
      expect(courseCostCurrencyField.cardId, 'details');
      expect(courseCostField.read(costed), 450.5);
      expect(courseCostCurrencyField.read(costed), 'EUR');
    });
  });
}
