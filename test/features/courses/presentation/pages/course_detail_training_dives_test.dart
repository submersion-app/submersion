import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/domain/entities/course_progress.dart';
import 'package:submersion/features/courses/presentation/pages/course_detail_page.dart';
import 'package:submersion/features/courses/presentation/providers/course_providers.dart';
import 'package:submersion/features/courses/presentation/providers/course_requirement_providers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';

/// The Training Dives card names a named dive by its name, as its card in
/// the Dives tab does, with its site beside the date (issue #5470).
void main() {
  final course = Course(
    id: 'course-1',
    diverId: 'diver-1',
    name: 'Advanced Open Water',
    agency: CertificationAgency.padi.name,
    startDate: DateTime(2026, 5, 27),
    createdAt: DateTime(2026, 5, 27),
    updatedAt: DateTime(2026, 5, 28),
  );

  Dive dive(String id, {String? name, String? site}) => Dive(
    id: id,
    diveNumber: 1,
    name: name,
    dateTime: DateTime(2026, 5, 28, 9),
    site: site == null ? null : DiveSite(id: 's$id', name: site),
  );

  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  Future<void> pumpPage(WidgetTester tester, List<Dive> dives) async {
    final router = GoRouter(
      initialLocation: '/courses/${course.id}',
      routes: [
        GoRoute(
          path: '/courses/:id',
          builder: (_, s) =>
              CourseDetailPage(courseId: s.pathParameters['id']!),
        ),
      ],
    );
    await tester.pumpWidget(
      testAppRouter(
        router: router,
        locale: const Locale('en'),
        overrides: [
          courseByIdProvider(course.id).overrideWith((ref) async => course),
          courseDivesProvider(course.id).overrideWith((ref) async => dives),
          courseProgressProvider(course.id).overrideWith(
            (ref) async =>
                CourseProgress(courseId: course.id, requirements: const []),
          ),
          suggestedDivesProvider(
            course.id,
          ).overrideWith((ref) async => const []),
        ],
      ),
    );
    // The page keeps an indefinite animation running, so pumpAndSettle would
    // never return.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('a named dive shows its name, then its site beside the date', (
    tester,
  ) async {
    await pumpPage(tester, [dive('a', name: 'Deep Dive #3', site: 'Reef')]);

    expect(find.text('Deep Dive #3'), findsOneWidget);
    expect(find.text('Reef'), findsOneWidget);
    expect(find.text('· May 28, 2026'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Reef')).dy,
      greaterThan(tester.getTopLeft(find.text('Deep Dive #3')).dy),
    );
  });

  testWidgets('a long site shortens before the date does', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(700, 2400);
    addTearDown(tester.view.reset);
    const longSite = 'San Francisco Wall on the far side of the island';
    await pumpPage(tester, [dive('a', name: 'Deep Dive #3', site: longSite)]);

    final site = tester.renderObject<RenderParagraph>(
      find
          .descendant(of: find.text(longSite), matching: find.byType(RichText))
          .first,
    );
    expect(site.didExceedMaxLines, isTrue);
    final date = tester.renderObject<RenderParagraph>(
      find
          .descendant(
            of: find.text('· May 28, 2026'),
            matching: find.byType(RichText),
          )
          .first,
    );
    expect(date.didExceedMaxLines, isFalse);
    expect(date.size.width, date.getMaxIntrinsicWidth(double.infinity));
  });

  // Under the test font every glyph is a full square, as wide as a large
  // accessibility text size makes them: on a narrow phone there is no room
  // for the site beside the date, and the line must not overflow.
  testWidgets('a narrow phone shows the date alone instead of overflowing', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 2400);
    addTearDown(tester.view.reset);
    await pumpPage(tester, [
      dive(
        'a',
        name: 'Deep Dive #3',
        site: 'San Francisco Wall on the far side of the island',
      ),
    ]);

    expect(tester.takeException(), isNull);
    // No room for even a few letters of the site: the date stands alone.
    expect(find.text('May 28, 2026'), findsOneWidget);
    expect(find.textContaining('·'), findsNothing);
  });

  testWidgets('an unnamed dive keeps its site title and bare date', (
    tester,
  ) async {
    await pumpPage(tester, [dive('a', site: 'Reef')]);

    expect(find.text('Reef'), findsOneWidget);
    expect(find.text('May 28, 2026'), findsOneWidget);
  });

  testWidgets('a named dive without a site shows the date alone', (
    tester,
  ) async {
    await pumpPage(tester, [dive('a', name: 'Deep Dive #3')]);

    expect(find.text('Deep Dive #3'), findsOneWidget);
    expect(find.text('May 28, 2026'), findsOneWidget);
    expect(find.text('Unknown Site'), findsNothing);
  });
}
