import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/courses/domain/entities/course_instructor.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import 'course_detail_page_unlock_harness.dart';

/// The course page's Instructors card (issue #5728): one row per person,
/// labelled with their role, then their number when they have one.
void main() {
  final l = AppLocalizationsEn();
  final at = DateTime(2026);

  CourseInstructor entry(
    String id, {
    String? name,
    String? number,
    String? buddyId,
    CourseInstructorRole role = CourseInstructorRole.instructor,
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

  final kim = Buddy(id: 'b1', name: 'Kim Park', createdAt: at, updatedAt: at);

  testWidgets('each entry is a row labelled with its role', (tester) async {
    await pumpCoursePage(
      tester,
      course: rescue.copyWith(
        instructors: [
          entry('a', name: 'Anna Lee', number: '123456'),
          entry('k', buddyId: 'b1'),
          entry(
            's',
            name: 'Sam',
            role: CourseInstructorRole.assistantInstructor,
          ),
        ],
      ),
      buddies: [kim],
    );

    expect(find.text(l.courses_section_instructors), findsOneWidget);
    expect(find.text('Anna Lee'), findsOneWidget);
    expect(find.text('Kim Park'), findsOneWidget);
    expect(find.text('Sam'), findsOneWidget);
    expect(find.text('123456'), findsOneWidget);
    expect(find.text(l.courses_label_instructorNumber), findsOneWidget);
    expect(find.text(l.courses_instructorRole_instructor), findsNWidgets(2));
    expect(
      find.text(l.courses_instructorRole_assistantInstructor),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.content_copy), findsOneWidget);
    // In order: Anna, then the buddy, then Sam.
    final y = [
      for (final name in ['Anna Lee', 'Kim Park', 'Sam'])
        tester.getTopLeft(find.text(name)).dy,
    ];
    expect(y, orderedEquals([...y]..sort()));
  });

  testWidgets('no instructors leaves the card off the page', (tester) async {
    await pumpCoursePage(tester);
    expect(find.text(l.courses_section_instructors), findsNothing);
  });

  testWidgets('an entry whose buddy is gone shows the name written down', (
    tester,
  ) async {
    await pumpCoursePage(
      tester,
      course: rescue.copyWith(instructors: [entry('a', name: 'Anna Lee')]),
    );
    expect(find.text('Anna Lee'), findsOneWidget);
  });

  testWidgets('eight entries with a long name fit a phone', (tester) async {
    await pumpCoursePage(
      tester,
      size: const Size(360, 2400),
      course: rescue.copyWith(
        instructors: [
          entry('0', name: 'Maximiliane Schwarzenberger-Hoffmann'),
          for (var i = 1; i < 8; i++)
            entry(
              '$i',
              name: 'Instructor $i',
              number: '${100000 + i}',
              role: CourseInstructorRole.values[i % 3],
            ),
        ],
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Instructor 7'), findsOneWidget);
  });
}
