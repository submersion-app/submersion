import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/domain/entities/course_instructor.dart';
import 'package:submersion/features/courses/presentation/widgets/course_card.dart';
import 'package:submersion/shared/selection/selection_leading.dart';
import 'package:submersion/shared/widgets/record_list_chevron.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/record_chevron_expectations.dart';

final _course = Course(
  id: 'c1',
  diverId: 'd1',
  name: 'Advanced Open Water Diver',
  agency: CertificationAgency.padi.name,
  startDate: DateTime(2025, 12, 28),
  instructorName: 'Maximiliane Schwarzenberger-Hoffmann',
  instructors: [_instructor('m', 'Maximiliane Schwarzenberger-Hoffmann')],
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

CourseInstructor _instructor(
  String id,
  String name, [
  CourseInstructorRole role = CourseInstructorRole.instructor,
]) => CourseInstructor(
  id: id,
  courseId: 'c1',
  name: name,
  role: role,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void main() {
  // Selection mode puts the checkbox ahead of the status icon rather than in
  // its place (issue #1717), so the info column loses 40px. Its agency and
  // start-date line must still fit a phone-width card.
  for (final selecting in [false, true]) {
    testWidgets('fits a phone-width card '
        '${selecting ? 'in' : 'outside'} selection mode', (tester) async {
      tester.view.physicalSize = const Size(353, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        testApp(
          overrides: await getBaseOverrides(),
          locale: const Locale('en'),
          child: CourseCard(
            course: _course,
            isSelectionMode: selecting,
            onTap: () {},
            onCheckChanged: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(Checkbox), selecting ? findsOneWidget : findsNothing);
    });
  }

  testWidgets('a course still to come reads Upcoming (#5281)', (tester) async {
    await withClock(Clock.fixed(DateTime(2025, 12, 25, 20)), () async {
      await tester.pumpWidget(
        testApp(
          overrides: await getBaseOverrides(),
          locale: const Locale('en'),
          child: CourseCard(course: _course, onTap: () {}),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Upcoming'), findsOneWidget);
      expect(find.text('In Progress'), findsNothing);
      expect(
        find.bySemanticsLabel(RegExp(r'Starts .*, Upcoming')),
        findsOneWidget,
      );
    });
  });

  testWidgets('an undated course reads Dates not set', (tester) async {
    await tester.pumpWidget(
      testApp(
        overrides: await getBaseOverrides(),
        locale: const Locale('en'),
        child: CourseCard(
          course: _course.copyWith(startDate: null),
          onTap: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel(RegExp('Dates not set')), findsWidgets);
  });

  testWidgets('a completed course with no start shows its completion date '
      '(#5677)', (tester) async {
    await tester.pumpWidget(
      testApp(
        overrides: await getBaseOverrides(),
        locale: const Locale('en'),
        child: CourseCard(
          course: _course.copyWith(
            startDate: null,
            completionDate: DateTime(2023, 7, 4),
          ),
          onTap: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('2023'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp(r'Completion Date: .*2023')),
      findsOneWidget,
    );
    expect(find.textContaining('Dates not set'), findsNothing);
  });

  testWidgets('every status has its own icon', (tester) async {
    final statuses = {
      'plan': _course.copyWith(startDate: null),
      'upcoming': _course.copyWith(startDate: DateTime(2025, 12, 28)),
      'in progress': _course.copyWith(startDate: DateTime(2025, 12, 1)),
      'completed': _course.copyWith(completionDate: DateTime(2025, 12, 2)),
    };
    final icons = <IconData?>{};
    await withClock(Clock.fixed(DateTime(2025, 12, 25, 20)), () async {
      for (final course in statuses.values) {
        await tester.pumpWidget(
          testApp(
            overrides: await getBaseOverrides(),
            locale: const Locale('en'),
            child: CourseCard(course: course, onTap: () {}),
          ),
        );
        await tester.pumpAndSettle();
        icons.add(
          tester
              .widget<Icon>(
                find.descendant(
                  of: find.byType(SelectionLeading),
                  matching: find.byType(Icon),
                ),
              )
              .icon,
        );
      }
    });

    expect(icons, hasLength(statuses.length));
  });

  // Courses used a bespoke padded card, so its rows were taller, wider inset
  // and further apart than every other section's (issue #3382). It now uses
  // the same Card + ListTile shape as CertificationListTile and
  // EquipmentListTile.
  group('matches the other sections\' list tiles (#3382)', () {
    Future<void> pump(WidgetTester tester) async {
      await tester.pumpWidget(
        testApp(
          overrides: await getBaseOverrides(),
          locale: const Locale('en'),
          child: CourseCard(course: _course, onTap: () {}),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('uses the shared card margin', (tester) async {
      await pump(tester);

      // The shared frame (EntityListItem) sets the margin around the card.
      final frame = tester.widget<Container>(
        find
            .ancestor(of: find.byType(Card), matching: find.byType(Container))
            .first,
      );
      expect(tester.widget<Card>(find.byType(Card)).margin, EdgeInsets.zero);
      expect(
        frame.margin,
        const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      );
    });

    testWidgets('lays its content out as a ListTile', (tester) async {
      await pump(tester);

      expect(
        find.descendant(of: find.byType(Card), matching: find.byType(ListTile)),
        findsOneWidget,
      );
      expect(find.text('Advanced Open Water Diver'), findsOneWidget);
      expect(find.text('Completed'), findsNothing);
      expect(find.text('In Progress'), findsOneWidget);

      final subtitle = tester.widget<Text>(
        find.textContaining('Instructor: Maximiliane'),
      );
      expect(subtitle.maxLines, 1);
      expect(subtitle.overflow, TextOverflow.ellipsis);
    });

    testWidgets('rounds the status icon like the other tiles', (tester) async {
      await pump(tester);

      final box = tester.widget<Container>(
        find
            .ancestor(
              of: find.byIcon(Icons.school_outlined),
              matching: find.byType(Container),
            )
            .first,
      );
      final decoration = box.decoration! as BoxDecoration;
      expect(decoration.borderRadius, BorderRadius.circular(8));
    });
  });

  // The status badge keeps the trailing slot and the chevron follows it, one
  // card padding from the edge like every other list (#4639).
  testWidgets('a chevron follows the status badge at the card edge', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        overrides: await getBaseOverrides(),
        locale: const Locale('en'),
        child: CourseCard(course: _course, onTap: () {}),
      ),
    );
    await tester.pumpAndSettle();

    expectChevronAtEndPadding(
      tester,
      bounds: recordCardBounds(tester),
      padding: kRecordCardDetailedPadding,
    );
  });
  // On a phone the status chip took almost half the row, leaving title and
  // date a few characters (#5947). Narrow cards open the subtitle with the
  // status word instead, so the status keeps an icon and a word.
  group('narrow card (#5947)', () {
    Future<void> pumpAt(
      WidgetTester tester,
      double width,
      Course course,
    ) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        testApp(
          overrides: await getBaseOverrides(),
          locale: const Locale('en'),
          child: CourseCard(course: course, onTap: () {}),
        ),
      );
      await tester.pumpAndSettle();
    }

    final completed = _course.copyWith(completionDate: DateTime(2026, 1, 10));

    testWidgets('leaves out the chip and opens the subtitle with the status', (
      tester,
    ) async {
      await pumpAt(tester, 360, completed);

      // No chip: the word is only in the subtitle, which starts with it.
      final subtitle = find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText().startsWith('Completed - '),
      );
      expect(subtitle, findsOneWidget);
      expect(find.text('Completed'), findsNothing);
      expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
      // The title gets the chip's room: it runs on towards the chevron.
      final title = tester.getRect(find.text(completed.name));
      final chevron = tester.getRect(find.byIcon(Icons.chevron_right));
      expect(chevron.left - title.right, lessThan(48));
    });

    testWidgets('the narrow master-detail list pane keeps the chip', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        testApp(
          overrides: await getBaseOverrides(),
          locale: const Locale('en'),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 440,
              child: CourseCard(course: completed, onTap: () {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Completed'), findsOneWidget);
    });

    testWidgets('keeps the chip at a wider card', (tester) async {
      await pumpAt(tester, CourseCard.narrowWidth + 40, completed);

      expect(find.text('Completed'), findsOneWidget);
    });

    testWidgets('the semantics label still names the status and instructor', (
      tester,
    ) async {
      await pumpAt(tester, 360, completed);

      expect(
        find.bySemanticsLabel(RegExp(r'Completed.*Maximiliane')),
        findsOneWidget,
      );
    });

    testWidgets('an upcoming course has its own icon', (tester) async {
      await withClock(Clock.fixed(DateTime(2025, 12, 25, 20)), () async {
        await pumpAt(tester, 360, _course);

        expect(find.byIcon(Icons.event_outlined), findsOneWidget);
        expect(find.byIcon(Icons.school_outlined), findsNothing);
      });
    });
  });

  // Several people taught a course (issue #5728): a wide row names the
  // first and counts the rest; a phone row has no room, as before.
  group('several instructors (#5728)', () {
    final three = _course.copyWith(
      instructors: [
        _instructor('a', 'Anna Lee'),
        _instructor('m', 'Marco Rossi'),
        _instructor(
          's',
          'Sam Okafor',
          CourseInstructorRole.assistantInstructor,
        ),
      ],
    );

    Future<void> pumpAt(WidgetTester tester, double width, Course c) async {
      tester.view.physicalSize = Size(width, 200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        testApp(
          overrides: await getBaseOverrides(),
          locale: const Locale('en'),
          child: CourseCard(course: c, onTap: () {}),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a wide row names the first and counts the others', (
      tester,
    ) async {
      await pumpAt(tester, 760, three);
      expect(find.textContaining('Instructor: Anna Lee +2'), findsOneWidget);
    });

    testWidgets('a wide row with one instructor has no count', (tester) async {
      await pumpAt(
        tester,
        760,
        _course.copyWith(instructors: [_instructor('a', 'Anna Lee')]),
      );
      expect(find.textContaining('Instructor: Anna Lee'), findsOneWidget);
      expect(find.textContaining('+'), findsNothing);
    });

    testWidgets('the row reads every instructor aloud', (tester) async {
      await pumpAt(tester, 760, three);
      expect(
        find.bySemanticsLabel(RegExp('Anna Lee.*Marco Rossi.*Sam Okafor')),
        findsOneWidget,
      );
    });

    testWidgets('the count includes a buddy with no name written', (
      tester,
    ) async {
      await pumpAt(
        tester,
        760,
        _course.copyWith(
          instructors: [
            _instructor('a', 'Anna Lee'),
            CourseInstructor(
              id: 'k',
              courseId: 'c1',
              buddyId: 'b1',
              createdAt: DateTime(2026),
              updatedAt: DateTime(2026),
            ),
          ],
        ),
      );
      expect(find.textContaining('Instructor: Anna Lee +1'), findsOneWidget);
    });

    testWidgets('a phone row leaves them out', (tester) async {
      await pumpAt(tester, 390, three);
      expect(find.textContaining('Anna Lee'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a long first name stays on one line', (tester) async {
      await pumpAt(
        tester,
        760,
        _course.copyWith(
          instructors: [
            _instructor('m', 'Maximiliane Schwarzenberger-Hoffmann von Berg'),
            _instructor('a', 'Anna Lee'),
          ],
        ),
      );
      final subtitle = tester.widget<Text>(
        find.textContaining('Instructor: Maximiliane'),
      );
      expect(subtitle.maxLines, 1);
      expect(tester.takeException(), isNull);
    });
  });
}
