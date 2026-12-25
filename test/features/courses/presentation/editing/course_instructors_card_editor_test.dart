import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/presentation/providers/certification_providers.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/domain/entities/course_instructor.dart';
import 'package:submersion/features/courses/presentation/editing/course_card_ids.dart';
import 'package:submersion/features/courses/presentation/editing/course_edit_cards.dart';
import 'package:submersion/features/courses/presentation/editing/course_instructors_card_editor.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../pages/course_detail_page_unlock_harness.dart';

/// The Instructors card's editor (issue #5728): one row per person, each
/// with a role, a buddy picker, a name and a number.
void main() {
  final l = AppLocalizationsEn();
  final at = DateTime(2026);

  CourseInstructor entry(
    String id,
    String name, {
    CourseInstructorRole role = CourseInstructorRole.instructor,
    String? number,
    String? buddyId,
  }) => CourseInstructor(
    id: id,
    courseId: rescue.id,
    name: name,
    number: number,
    buddyId: buddyId,
    role: role,
    createdAt: at,
    updatedAt: at,
  );

  Future<CoursePageHarness> openInstructors(
    WidgetTester tester, {
    Course? course,
    List<Object> extraOverrides = const [],
  }) async {
    final harness = await pumpCoursePage(
      tester,
      course: course,
      openUnlocked: true,
      extraOverrides: extraOverrides,
    );
    final pencil = find.byTooltip(
      l.recordEdit_editCardTooltip(l.courses_section_instructors),
    );
    // With no instructors the card is offered in the Add strip instead.
    await tester.tap(
      pencil.evaluate().isNotEmpty
          ? pencil
          : find.text(l.courses_section_instructors),
    );
    await tester.pumpAndSettle();
    return harness;
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text(l.forms_save));
    await tester.pumpAndSettle();
  }

  testWidgets('a course with none shows one blank row that saves once typed', (
    tester,
  ) async {
    final harness = await openInstructors(tester);
    expect(find.byKey(const ValueKey('course-instructor-0-name')), findsOne);
    expect(
      find.byKey(const ValueKey('course-instructor-1-name')),
      findsNothing,
    );

    await tester.enterText(
      find.byKey(const ValueKey('course-instructor-0-name')),
      'Marco Rossi',
    );
    await tester.pumpAndSettle();
    await save(tester);

    final saved = harness.save.calls.single.after.instructors;
    expect(saved.single.name, 'Marco Rossi');
    expect(saved.single.role, CourseInstructorRole.instructor);
    expect(saved.single.courseId, rescue.id);
  });

  testWidgets('Add instructor adds a row whose role can be changed', (
    tester,
  ) async {
    final harness = await openInstructors(
      tester,
      course: rescue.copyWith(instructors: [entry('a', 'Anna Lee')]),
    );
    await tester.tap(find.byKey(const ValueKey('course-instructor-add')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('course-instructor-1-name')),
      'Sam Okafor',
    );
    await tester.tap(find.byKey(const ValueKey('course-instructor-1-role')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.text(l.courses_instructorRole_assistantInstructor).last,
    );
    await tester.pumpAndSettle();
    await save(tester);

    final saved = harness.save.calls.single.after.instructors;
    expect(saved.map((e) => e.name), ['Anna Lee', 'Sam Okafor']);
    expect(saved.map((e) => e.role), [
      CourseInstructorRole.instructor,
      CourseInstructorRole.assistantInstructor,
    ]);
    expect(saved.map((e) => e.sortOrder), [0, 1]);
  });

  testWidgets('removing the only row saves no instructors', (tester) async {
    final harness = await openInstructors(
      tester,
      course: rescue.copyWith(instructors: [entry('a', 'Anna Lee')]),
    );
    await tester.tap(find.byKey(const ValueKey('course-instructor-0-remove')));
    await tester.pumpAndSettle();
    await save(tester);

    expect(harness.save.calls.single.after.instructors, isEmpty);
  });

  testWidgets('editing one row leaves the others alone', (tester) async {
    final harness = await openInstructors(
      tester,
      course: rescue.copyWith(
        instructors: [
          entry('a', 'Anna Lee', number: '1'),
          entry('s', 'Sam', role: CourseInstructorRole.diveMaster),
        ],
      ),
    );
    await tester.enterText(
      find.byKey(const ValueKey('course-instructor-1-number')),
      '42',
    );
    await tester.pumpAndSettle();
    await save(tester);

    final saved = harness.save.calls.single.after.instructors;
    expect(saved.first.number, '1');
    expect(saved.last.number, '42');
    expect(saved.last.role, CourseInstructorRole.diveMaster);
  });

  // Text that reads as the stored name again must not be put back as the
  // stored name: that would eat the space and lose the caret.
  testWidgets('typing back to the stored name keeps the text as typed', (
    tester,
  ) async {
    await openInstructors(
      tester,
      course: rescue.copyWith(instructors: [entry('a', 'Anna')]),
    );
    final name = find.byKey(const ValueKey('course-instructor-0-name'));
    TextEditingController controller() =>
        tester.widget<TextField>(name).controller!;

    await tester.enterText(name, 'Anna L');
    await tester.pump();
    await tester.enterText(name, 'Anna ');
    await tester.pump();

    expect(controller().text, 'Anna ');
    expect(controller().selection.isValid, isTrue);
  });

  testWidgets('an instructor synced in while the card is open survives the '
      'save', (tester) async {
    final anna = entry('a', 'Anna');
    final harness = await openInstructors(
      tester,
      course: rescue.copyWith(instructors: [anna, entry('g', 'Gone')]),
    );
    await tester.tap(find.byKey(const ValueKey('course-instructor-1-remove')));
    await tester.pumpAndSettle();
    harness.stored.state = rescue.copyWith(
      instructors: [anna, entry('g', 'Gone'), entry('m', 'Marco')],
    );
    await tester.pumpAndSettle();
    await save(tester);

    final saved = harness.save.calls.single.after.instructors;
    expect(saved.map((e) => e.name), ['Anna', 'Marco']);
  });

  testWidgets('a row changed elsewhere while another is edited keeps the '
      'change', (tester) async {
    final anna = entry('a', 'Anna');
    final sam = entry('s', 'Sam', number: '1');
    final harness = await openInstructors(
      tester,
      course: rescue.copyWith(instructors: [anna, sam]),
    );
    final number = find.byKey(const ValueKey('course-instructor-0-number'));
    await tester.enterText(number, '5');
    await tester.pumpAndSettle();
    harness.stored.state = rescue.copyWith(
      instructors: [
        anna,
        sam.copyWith(number: '2'),
      ],
    );
    await tester.pumpAndSettle();
    // A second change must not take the newer list as where it began.
    await tester.enterText(number, '55');
    await tester.pumpAndSettle();
    await save(tester);

    final saved = harness.save.calls.single.after.instructors;
    expect(saved.map((e) => e.number), ['55', '2']);
  });

  group('a buddy picked in a row', () {
    final buddy = Buddy(
      id: 'b9',
      name: 'Kim Park',
      createdAt: at,
      updatedAt: at,
    );
    final card = Certification(
      id: 'c9',
      name: 'Instructor',
      agency: 'padi',
      cardNumber: '555',
      createdAt: at,
      updatedAt: at,
    );

    testWidgets('fills the fields of that row and is saved', (tester) async {
      final harness = await openInstructors(
        tester,
        course: rescue.copyWith(
          instructors: [entry('a', 'Anna'), entry('s', 'Old')],
        ),
        extraOverrides: [
          allBuddiesProvider.overrideWith((ref) async => [buddy]),
          allBuddyCertificationsProvider.overrideWith(
            (ref) async => {
              'b9': [card.copyWith(level: 'instructor')],
            },
          ),
        ],
      );
      await tester.tap(find.byType(DropdownButtonFormField<String?>).last);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Kim Park').last);
      await tester.pumpAndSettle();

      String text(String part) => tester
          .widget<TextField>(find.byKey(ValueKey('course-instructor-1-$part')))
          .controller!
          .text;
      expect(text('name'), 'Kim Park');
      expect(text('number'), '555');

      await save(tester);
      final saved = harness.save.calls.single.after.instructors;
      expect(saved.map((e) => e.name), ['Anna', 'Kim Park']);
      expect(saved.map((e) => e.buddyId), [null, 'b9']);
    });

    test('fills its name and number and keeps its role', () {
      final picked = courseInstructorPicked(
        entry('s', 'Old', role: CourseInstructorRole.assistantInstructor),
        buddy,
        card,
      );
      expect(picked.buddyId, 'b9');
      expect(picked.name, 'Kim Park');
      expect(picked.number, '555');
      expect(picked.role, CourseInstructorRole.assistantInstructor);
      expect(picked.id, 's');
    });

    test('with no card clears a stale number', () {
      final picked = courseInstructorPicked(
        entry('s', 'Old', number: '1'),
        buddy,
        null,
      );
      expect(picked.number, isNull);
    });

    test('cleared keeps the text', () {
      final picked = courseInstructorPicked(
        entry('s', 'Kim', number: '1', buddyId: 'b9'),
        null,
        null,
      );
      expect(picked.buddyId, isNull);
      expect(picked.name, 'Kim');
      expect(picked.number, '1');
    });
  });

  test('the card is empty when every entry is blank', () {
    final card = courseEditCards[CourseCardId.instructor]!;
    expect(card.isEmpty(rescue), isTrue);
    expect(
      card.isEmpty(rescue.copyWith(instructors: [entry('b', ' ')])),
      isTrue,
    );
    expect(
      card.isEmpty(rescue.copyWith(instructors: [entry('a', 'A')])),
      isFalse,
    );
  });
}
