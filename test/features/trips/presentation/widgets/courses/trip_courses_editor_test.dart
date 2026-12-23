import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/editing/trip_card_ids.dart';
import 'package:submersion/features/trips/presentation/editing/trip_edit_cards.dart';
import 'package:submersion/features/trips/presentation/editing/trip_edit_fields.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/record_editing/add_strip.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';

import '../../pages/trip_courses_fakes.dart';
import '../../pages/trip_detail_page_unlock_harness.dart';
import 'trip_courses_harness.dart';

/// The Courses card open on an unlocked trip (issue #5913).
void main() {
  final l = AppLocalizationsEn();
  final rescue = fakeCourse('rescue', 'Rescue Diver');
  final nitrox = fakeCourse('nitrox', 'Nitrox');
  Finder chip(String id, int day) =>
      find.byKey(Key('trip-course-day-$id-$day'));
  Finder remove(String id) => find.byKey(Key('trip-course-remove-$id'));
  FilterChip chipOf(WidgetTester tester, String id, int day) =>
      tester.widget<FilterChip>(chip(id, day));

  testWidgets('a chip per day of the trip, and a tapped day is saved', (
    tester,
  ) async {
    final stored = FakeTripCourses(
      links: [
        fakeLink('rescue', days: [redSeaDay(2)]),
      ],
    );
    final harness = await pumpTripCourses(
      tester,
      courses: [rescue],
      stored: stored,
    );
    await unlockTrip(tester);
    await openCourses(tester);

    expect(chip('rescue', 8), findsOneWidget);
    expect(chip('rescue', 9), findsNothing);
    expect(chipOf(tester, 'rescue', 2).selected, isTrue);
    expect(chipOf(tester, 'rescue', 3).selected, isFalse);

    await tester.tap(chip('rescue', 3));
    await tester.pumpAndSettle();
    expect(chipOf(tester, 'rescue', 3).selected, isTrue);
    expect(stored.saves, isEmpty, reason: 'held until Save');

    await saveTrip(tester);
    expect(harness.save.calls.single.cards, {'courses'});
    expect(stored.saves.single.current.single.days, [
      redSeaDay(2),
      redSeaDay(3),
    ]);
  });

  testWidgets('a day with a dive logged is on and cannot be turned off', (
    tester,
  ) async {
    await pumpTripCourses(
      tester,
      courses: [rescue],
      stored: FakeTripCourses(
        links: [fakeLink('rescue')],
        dives: [(courseId: 'rescue', tripId: 't1', day: redSeaDay(4))],
      ),
    );
    await unlockTrip(tester);
    await openCourses(tester);

    expect(chipOf(tester, 'rescue', 4).selected, isTrue);
    expect(chipOf(tester, 'rescue', 4).onSelected, isNull);
    expect(chipOf(tester, 'rescue', 4).tooltip, l.trips_courses_loggedDay);
  });

  testWidgets('a course on a side trip is not changed here', (tester) async {
    await pumpTripCourses(
      tester,
      courses: [rescue, fakeCourse('wreck', 'Wreck Diver')],
      sideTrips: [redSea.copyWith(id: 'side', name: 'Dahab')],
      stored: FakeTripCourses(
        links: [
          fakeLink('rescue'),
          fakeLink('wreck', tripId: 'side'),
        ],
      ),
    );
    await unlockTrip(tester);
    await openCourses(tester);

    expect(remove('rescue'), findsOneWidget);
    expect(find.byTooltip('Remove Rescue Diver'), findsOneWidget);
    expect(find.text('Wreck Diver'), findsOneWidget);
    expect(remove('wreck'), findsNothing);
    expect(chip('wreck', 1), findsNothing);
  });

  testWidgets('choosing a further day puts a course from the dives on the '
      'trip', (tester) async {
    final stored = FakeTripCourses(
      dives: [(courseId: 'nitrox', tripId: 't1', day: redSeaDay(3))],
    );
    await pumpTripCourses(tester, courses: [nitrox], stored: stored);
    await unlockTrip(tester);
    await openCourses(tester);
    expect(remove('nitrox'), findsNothing);
    expect(chipOf(tester, 'nitrox', 3).selected, isTrue);
    expect(chipOf(tester, 'nitrox', 3).onSelected, isNull);
    expect(chipOf(tester, 'nitrox', 4).selected, isFalse);

    await tester.tap(chip('nitrox', 4));
    await tester.pumpAndSettle();
    expect(chipOf(tester, 'nitrox', 4).selected, isTrue);
    expect(remove('nitrox'), findsOneWidget);

    await saveTrip(tester);
    final link = stored.saves.single.current.single;
    expect((link.tripId, link.courseId), ('t1', 'nitrox'));
    expect(link.days, [redSeaDay(4)]);
  });

  testWidgets('Remove takes the course off the trip at Save', (tester) async {
    final stored = FakeTripCourses(
      links: [fakeLink('rescue'), fakeLink('nitrox')],
    );
    await pumpTripCourses(tester, courses: [rescue, nitrox], stored: stored);
    await unlockTrip(tester);
    await openCourses(tester);
    await tester.tap(remove('rescue'));
    await tester.pumpAndSettle();
    await saveTrip(tester);

    expect(stored.saves.single.current.map((l) => l.courseId), ['nitrox']);
  });

  testWidgets("from the strip, Add course ticks the trip's own courses and "
      'keeps the days of one unticked and ticked again', (tester) async {
    final stored = FakeTripCourses(
      links: [
        fakeLink('rescue', days: [redSeaDay(2)]),
      ],
    );
    await pumpTripCourses(tester, courses: [rescue, nitrox], stored: stored);
    await unlockTrip(tester);
    await openCourses(tester);
    await tester.tap(find.byKey(const Key('trip-courses-add')));
    await tester.pumpAndSettle();

    Finder tick(String name) => find.widgetWithText(CheckboxListTile, name);
    expect(tester.widget<CheckboxListTile>(tick('Rescue Diver')).value, isTrue);
    expect(tester.widget<CheckboxListTile>(tick('Nitrox')).value, isFalse);

    for (final name in ['Nitrox', 'Rescue Diver', 'Rescue Diver']) {
      await tester.tap(tick(name));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text(l.common_action_done).last);
    await tester.pumpAndSettle();
    await saveTrip(tester);

    final saved = {
      for (final l in stored.saves.single.current) l.courseId: l.days,
    };
    expect(saved, {
      'rescue': [redSeaDay(2)],
      'nitrox': <DateTime>[],
    });
  });

  testWidgets('with none yet, the strip opens the card on Add course', (
    tester,
  ) async {
    await pumpTripCourses(tester, courses: [rescue], stored: FakeTripCourses());
    await unlockTrip(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(AddStrip),
        matching: find.text(l.nav_courses),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('trip-courses-add')), findsOneWidget);
  });

  testWidgets('a trip with no dates has no day chips, dives or not', (
    tester,
  ) async {
    await pumpTripCourses(
      tester,
      trip: redSea.copyWith(startDate: null, endDate: null),
      courses: [rescue],
      stored: FakeTripCourses(links: [fakeLink('rescue')]),
      // Its dives give it days, but not days to plan on.
      dives: [Dive(id: 'x', dateTime: redSeaDay(3))],
    );
    await unlockTrip(tester);
    await openCourses(tester);

    expect(remove('rescue'), findsOneWidget);
    expect(find.byType(FilterChip), findsNothing);
  });

  testWidgets('dates cleared and put back leave the days as they were', (
    tester,
  ) async {
    final stored = FakeTripCourses(
      links: [
        fakeLink('rescue', days: [redSeaDay(2)]),
      ],
    );
    await pumpTripCourses(tester, courses: [rescue], stored: stored);
    await unlockTrip(tester);
    await openCourses(tester);
    final session = RecordEditScope.maybeOf<Trip>(
      tester.element(find.byKey(const Key('trip-courses-add'))),
    )!.session!;

    session.set(tripDatesField, null);
    await tester.pumpAndSettle();
    expect(find.byType(FilterChip), findsNothing);

    session.set(tripDatesField, tripDatesOf(redSea));
    await tester.pumpAndSettle();
    expect(chipOf(tester, 'rescue', 2).selected, isTrue);
  });

  testWidgets('courses stay where they are while days are chosen, and one '
      'added goes last', (tester) async {
    final deep = fakeCourse('deep', 'Deep Diver');
    final advanced = fakeCourse('advanced', 'Advanced');
    await pumpTripCourses(
      tester,
      courses: [advanced, deep, nitrox],
      stored: FakeTripCourses(links: [fakeLink('deep'), fakeLink('nitrox')]),
    );
    await unlockTrip(tester);
    await openCourses(tester);
    double top(String id) => tester.getTopLeft(remove(id)).dy;
    expect(top('deep'), lessThan(top('nitrox')));

    // Sorted by first day, Nitrox would now jump above Deep Diver, under
    // the finger reaching for its next day.
    await tester.tap(chip('nitrox', 2));
    await tester.pumpAndSettle();
    expect(chipOf(tester, 'nitrox', 2).selected, isTrue);
    expect(top('deep'), lessThan(top('nitrox')));

    await tester.tap(find.byKey(const Key('trip-courses-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Advanced'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.common_action_done).last);
    await tester.pumpAndSettle();
    expect(top('nitrox'), lessThan(top('advanced')));
  });

  testWidgets('a dive dated years off does not add a chip per day between', (
    tester,
  ) async {
    // As a dive computer whose clock was reset logs one.
    final misdated = DateTime(2027, 1, 1);
    await pumpTripCourses(
      tester,
      courses: [rescue],
      stored: FakeTripCourses(
        links: [fakeLink('rescue')],
        dives: [(courseId: 'rescue', tripId: 't1', day: misdated)],
      ),
      dives: [Dive(id: 'x', dateTime: misdated)],
    );
    await unlockTrip(tester);
    await openCourses(tester);

    // The trip's eight days and the dive's own, numbered as the trip's
    // pages number them.
    expect(find.byType(FilterChip), findsNWidgets(9));
    expect(chipOf(tester, 'rescue', 1).selected, isTrue);
    final first = redSeaDay(1).difference(misdated).inHours / 24;
    expect(chip('rescue', first.round() + 1), findsOneWidget);
  });

  for (final width in [360.0, 1100.0]) {
    testWidgets('the days of a month wrap at $width', (tester) async {
      await pumpTripCourses(
        tester,
        width: width,
        trip: redSea.copyWith(endDate: DateTime(2030, 6, 30)),
        courses: [
          fakeCourse('rescue', 'Rescue ${'with a very long name ' * 3}'),
        ],
        stored: FakeTripCourses(links: [fakeLink('rescue')]),
      );
      await unlockTrip(tester);
      await openCourses(tester);

      expect(tester.takeException(), isNull);
      expect(chip('rescue', 30), findsOneWidget);
      expect(
        tester.getTopLeft(chip('rescue', 30)).dy,
        greaterThan(tester.getTopLeft(chip('rescue', 1)).dy),
      );
      expect(tester.getTopRight(chip('rescue', 30)).dx, lessThan(width));
    });
  }

  testWidgets('an itinerary the sitting could not read still has its days', (
    tester,
  ) async {
    final harness = await pumpTripCourses(
      tester,
      courses: [rescue],
      stored: FakeTripCourses(links: [fakeLink('rescue')]),
      // After the trip's last day; a row with nothing on it would not count.
      days: [redSeaRow(10).copyWith(notes: 'Last check dive')],
    );
    harness.itinerary.failRead = true;
    await unlockTrip(tester);
    await openCourses(tester);

    expect(chip('rescue', 8), findsOneWidget);
    expect(chip('rescue', 10), findsOneWidget);
    expect(chip('rescue', 11), findsNothing);
  });

  test("the trip's own values never call the card empty", () {
    expect(tripEditCards[TripCardId.courses]!.isEmpty(redSea), isFalse);
  });

  testWidgets('courses that cannot be read say so, and Retry reads them', (
    tester,
  ) async {
    final stored = FakeTripCourses(links: [fakeLink('rescue')]);
    await pumpTripCourses(tester, courses: [rescue], stored: stored);
    stored.failRead = true;
    await unlockTrip(tester);
    await openCourses(tester);
    expect(find.text(l.trips_courses_errorLoading), findsOneWidget);
    expect(find.byKey(const Key('trip-courses-add')), findsNothing);

    stored.failRead = false;
    await tester.tap(find.text(l.common_action_retry));
    await tester.pumpAndSettle();

    expect(find.text(l.trips_courses_errorLoading), findsNothing);
    expect(chip('rescue', 1), findsOneWidget);
  });
}
