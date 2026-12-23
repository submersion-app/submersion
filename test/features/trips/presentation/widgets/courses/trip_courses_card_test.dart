import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/features/trips/presentation/widgets/overview/trip_prepare_overview.dart';
import 'package:submersion/features/trips/presentation/widgets/story/trip_story_trip_page.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/record_editing/add_strip.dart';

import '../../pages/trip_courses_fakes.dart';
import '../../pages/trip_detail_page_unlock_harness.dart';
import 'trip_courses_harness.dart';

/// The Courses card of the trip's Overview (issue #5913).
void main() {
  final l = AppLocalizationsEn();
  final card = find.byKey(const Key('trip-courses-card'));
  Finder row(String id) => find.byKey(Key('trip-course-$id'));
  Finder inRow(String id, String text) =>
      find.descendant(of: row(id), matching: find.textContaining(text));
  final offer = find.descendant(
    of: find.byType(AddStrip),
    matching: find.text(l.nav_courses),
  );

  final past = redSea.copyWith(
    startDate: DateTime(2025, 6, 1),
    endDate: DateTime(2025, 6, 8),
  );

  testWidgets('each course has its agency and its days', (tester) async {
    await pumpTripCourses(
      tester,
      courses: [fakeCourse('rescue', 'Rescue Diver')],
      stored: FakeTripCourses(
        links: [
          fakeLink(
            'rescue',
            days: [redSeaDay(2), redSeaDay(3), redSeaDay(4), redSeaDay(6)],
          ),
        ],
      ),
    );

    expect(card, findsOneWidget);
    expect(find.text('Rescue Diver'), findsOneWidget);
    expect(find.text('PADI · Days 2 to 4, 6'), findsOneWidget);
  });

  testWidgets('a course known only from dives, and one on a side trip, say '
      'so', (tester) async {
    await pumpTripCourses(
      tester,
      courses: [
        fakeCourse('nitrox', 'Nitrox'),
        fakeCourse('wreck', 'Wreck Diver'),
      ],
      sideTrips: [redSea.copyWith(id: 'side', name: 'Dahab')],
      stored: FakeTripCourses(
        links: [fakeLink('wreck', tripId: 'side')],
        dives: [(courseId: 'nitrox', tripId: 't1', day: redSeaDay(3))],
      ),
    );

    expect(inRow('nitrox', 'Day 3'), findsOneWidget);
    expect(inRow('nitrox', l.trips_courses_fromDives), findsOneWidget);
    expect(inRow('wreck', l.trips_courses_sideTrip('Dahab')), findsOneWidget);
    expect(inRow('wreck', l.trips_courses_fromDives), findsNothing);
  });

  testWidgets('a course with no days, and on a trip with no dates', (
    tester,
  ) async {
    final stored = FakeTripCourses(links: [fakeLink('rescue')]);
    final courses = [fakeCourse('rescue', 'Rescue Diver')];
    await pumpTripCourses(tester, courses: courses, stored: stored);
    expect(find.text('PADI · ${l.trips_courses_noDays}'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await pumpTripCourses(
      tester,
      courses: courses,
      stored: stored,
      trip: redSea.copyWith(startDate: null, endDate: null),
    );
    expect(find.text('PADI'), findsOneWidget);
  });

  testWidgets('a tap opens the course', (tester) async {
    late final GoRouter router;
    var built = false;
    addTearDown(() => router.dispose());
    await pumpTripCourses(
      tester,
      courses: [fakeCourse('rescue', 'Rescue Diver')],
      stored: FakeTripCourses(links: [fakeLink('rescue')]),
      wrap: (page) {
        if (!built) {
          built = true;
          router = GoRouter(
            routes: [
              GoRoute(path: '/', builder: (_, _) => page),
              GoRoute(
                path: '/courses/:id',
                builder: (_, state) => Scaffold(
                  body: Text('course ${state.pathParameters['id']}'),
                ),
              ),
            ],
          );
        }
        return Router.withConfig(config: router);
      },
    );

    await tester.tap(row('rescue'));
    await tester.pumpAndSettle();

    expect(find.text('course rescue'), findsOneWidget);
  });

  testWidgets('nothing is drawn with no courses, and the strip offers them', (
    tester,
  ) async {
    await pumpTripCourses(tester, courses: const [], stored: FakeTripCourses());
    expect(card, findsNothing);

    await unlockTrip(tester);
    expect(offer, findsOneWidget);
    expect(card, findsNothing);
  });

  testWidgets('the strip does not offer courses the trip has', (tester) async {
    await pumpTripCourses(
      tester,
      courses: [fakeCourse('rescue', 'Rescue Diver')],
      stored: FakeTripCourses(links: [fakeLink('rescue')]),
    );
    await unlockTrip(tester);

    expect(offer, findsNothing);
    expect(card, findsOneWidget);
  });

  testWidgets('before and after the trip starts, the card is above Notes', (
    tester,
  ) async {
    for (final (trip, page) in [
      (redSea, TripPrepareOverview),
      (past, TripStoryTripPage),
    ]) {
      await pumpTripCourses(
        tester,
        trip: trip,
        courses: [fakeCourse('rescue', 'Rescue Diver')],
        stored: FakeTripCourses(links: [fakeLink('rescue')]),
      );
      expect(find.byType(page), findsOneWidget);
      expect(card, findsOneWidget, reason: '$page');
      expect(
        tester.getBottomLeft(card).dy,
        lessThan(
          tester.getTopLeft(find.text(l.trips_detail_sectionTitle_notes)).dy,
        ),
        reason: '$page',
      );
      await tester.pumpWidget(const SizedBox());
    }
  });

  for (final width in [360.0, 1100.0]) {
    testWidgets('many courses with long names fit at $width', (tester) async {
      final courses = [
        for (var i = 0; i < 12; i++)
          fakeCourse('c$i', 'Course $i ${'with a very long name ' * 3}'),
      ];
      await pumpTripCourses(
        tester,
        width: width,
        courses: courses,
        stored: FakeTripCourses(
          links: [
            for (final c in courses)
              fakeLink(
                c.id,
                days: [for (var d = 1; d <= 7; d += 2) redSeaDay(d)],
              ),
          ],
        ),
      );

      expect(tester.takeException(), isNull);
      expect(row('c11'), findsOneWidget);
    });
  }
}
