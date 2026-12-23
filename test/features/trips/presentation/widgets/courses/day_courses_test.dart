import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/trips/presentation/widgets/courses/trip_courses_builder.dart';
import 'package:submersion/features/trips/presentation/widgets/itinerary/itinerary_day_card.dart';
import 'package:submersion/features/trips/presentation/widgets/story/trip_day_picker.dart';
import 'package:submersion/features/trips/presentation/widgets/story/trip_story_day_page.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../pages/trip_courses_fakes.dart';
import '../../pages/trip_detail_page_unlock_harness.dart';
import 'trip_courses_harness.dart';

/// A trip's courses on its days: the itinerary's day cards, their sheet and
/// the day's page (issue #5913).
void main() {
  final l = AppLocalizationsEn();
  final rescue = fakeCourse('rescue', 'Rescue Diver');
  final nitrox = fakeCourse('nitrox', 'Nitrox');
  Finder chip(String id) => find.byKey(Key('day-course-$id'));
  Finder rowCard(String rowId) =>
      find.byWidgetPredicate((w) => w is ItineraryDayCard && w.day.id == rowId);
  Finder onRow(int number, String id) =>
      find.descendant(of: rowCard('row-$number'), matching: chip(id));
  final rows = [for (var i = 1; i <= 4; i++) redSeaRow(i)];

  Future<void> showItinerary(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(Tab, l.trips_detail_tab_itinerary));
    await tester.pumpAndSettle();
  }

  Future<void> openSheet(WidgetTester tester, String rowId) async {
    await tester.tap(
      find
          .descendant(of: rowCard(rowId), matching: find.textContaining('Day '))
          .first,
    );
    await tester.pumpAndSettle();
  }

  final sheet = find.byType(BottomSheet);
  final field = find.byKey(const Key('itinerary-day-courses'));
  Finder inSheet(String text) =>
      find.descendant(of: sheet, matching: find.text(text));

  /// Ticks or unticks [name] in the checklist the sheet's field opens.
  Future<void> toggle(WidgetTester tester, String name) async {
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxListTile, name));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.common_action_done).last);
    await tester.pumpAndSettle();
  }

  Future<void> saveSheet(WidgetTester tester) async {
    await tester.tap(
      find.widgetWithText(FilledButton, l.common_action_save).last,
    );
    await tester.pumpAndSettle();
  }

  Map<String, List<DateTime>> saved(FakeTripCourses stored) => {
    for (final l in stored.saves.single.current) l.courseId: l.days,
  };

  testWidgets('a course is on its days in the itinerary, and a tap opens it', (
    tester,
  ) async {
    await pumpTripCourses(
      tester,
      days: rows,
      courses: [rescue],
      stored: FakeTripCourses(
        links: [
          fakeLink('rescue', days: [redSeaDay(2)]),
        ],
        dives: [(courseId: 'rescue', tripId: 't1', day: redSeaDay(3))],
      ),
      wrap: withCourseRoutes(),
    );
    await showItinerary(tester);

    expect(onRow(1, 'rescue'), findsNothing);
    expect(onRow(2, 'rescue'), findsOneWidget);
    expect(onRow(3, 'rescue'), findsOneWidget);
    expect(onRow(4, 'rescue'), findsNothing);

    await tester.tap(onRow(2, 'rescue'));
    await tester.pumpAndSettle();
    expect(find.text('course rescue'), findsOneWidget);
  });

  testWidgets("the day's page shows its courses, and no longer says there "
      'were no dives', (tester) async {
    await pumpTripCourses(
      tester,
      trip: redSea.copyWith(notes: ''),
      courses: [rescue],
      stored: FakeTripCourses(
        links: [
          fakeLink('rescue', days: [redSeaDay(2)]),
        ],
      ),
    );
    final onPage = find.descendant(
      of: find.byType(TripStoryDayPage),
      matching: chip('rescue'),
    );

    await tester.tap(find.byKey(TripDayPicker.dayTileKey(2)));
    await tester.pumpAndSettle();
    expect(onPage, findsOneWidget);
    expect(find.byKey(TripStoryDayPage.noDivesKey), findsNothing);

    await tester.tap(find.byKey(TripDayPicker.dayTileKey(3)));
    await tester.pumpAndSettle();
    expect(find.byType(TripStoryDayPage), findsOneWidget);
    expect(onPage, findsNothing);
    expect(find.byKey(TripStoryDayPage.noDivesKey), findsOneWidget);
  });

  testWidgets('ticking a course new to the trip puts it on the trip and the '
      'day', (tester) async {
    final stored = FakeTripCourses();
    await pumpTripCourses(
      tester,
      days: rows,
      courses: [rescue],
      stored: stored,
    );
    await unlockTrip(tester);
    await showItinerary(tester);
    await openSheet(tester, 'row-3');
    await toggle(tester, 'Rescue Diver');
    expect(inSheet('Rescue Diver'), findsOneWidget);
    await saveSheet(tester);

    expect(onRow(3, 'rescue'), findsOneWidget);
    expect(stored.saves, isEmpty, reason: 'held until the trip is saved');
    await saveTrip(tester);
    expect(saved(stored), {
      'rescue': [redSeaDay(3)],
    });
  });

  testWidgets('unticking takes the course off that day only', (tester) async {
    final stored = FakeTripCourses(
      links: [
        fakeLink('rescue', days: [redSeaDay(2), redSeaDay(3), redSeaDay(4)]),
      ],
    );
    await pumpTripCourses(
      tester,
      days: rows,
      courses: [rescue],
      stored: stored,
    );
    await unlockTrip(tester);
    await showItinerary(tester);
    await openSheet(tester, 'row-3');
    await toggle(tester, 'Rescue Diver');
    await saveSheet(tester);

    expect(onRow(2, 'rescue'), findsOneWidget);
    expect(onRow(3, 'rescue'), findsNothing);
    await saveTrip(tester);
    expect(saved(stored), {
      'rescue': [redSeaDay(2), redSeaDay(4)],
    });
  });

  testWidgets('a sheet closed without Save, or saved with the courses as '
      'they were, changes none', (tester) async {
    final stored = FakeTripCourses(
      links: [
        fakeLink('rescue', days: [redSeaDay(3)]),
      ],
    );
    final harness = await pumpTripCourses(
      tester,
      days: rows,
      courses: [rescue, nitrox],
      stored: stored,
    );
    await unlockTrip(tester);
    await showItinerary(tester);
    await openSheet(tester, 'row-3');
    await toggle(tester, 'Nitrox');
    Navigator.of(tester.element(sheet.last)).pop();
    await tester.pumpAndSettle();
    expect(onRow(3, 'nitrox'), findsNothing);

    await openSheet(tester, 'row-3');
    await tester.enterText(
      find.byKey(const Key('itinerary-planned-dives')),
      '2',
    );
    await saveSheet(tester);
    await saveTrip(tester);
    expect(harness.itinerary.updated, hasLength(1));
    expect(stored.saves, isEmpty);
  });

  testWidgets('a course the card cannot show stays on the day when another is '
      'ticked', (tester) async {
    final stored = FakeTripCourses(
      links: [
        fakeLink('rescue', days: [redSeaDay(3)]),
      ],
    )..failWithSideTrips = true;
    await pumpTripCourses(
      tester,
      days: rows,
      courses: [rescue, nitrox],
      stored: stored,
    );
    await unlockTrip(tester);
    await showItinerary(tester);
    expect(onRow(3, 'rescue'), findsNothing);

    await openSheet(tester, 'row-3');
    expect(inSheet('Rescue Diver'), findsOneWidget);
    await toggle(tester, 'Nitrox');
    await saveSheet(tester);
    await saveTrip(tester);
    expect(saved(stored), {
      'rescue': [redSeaDay(3)],
      'nitrox': [redSeaDay(3)],
    });
  });

  testWidgets('a sheet still open when its page has gone closes on Save', (
    tester,
  ) async {
    await pumpTripCourses(
      tester,
      days: rows,
      courses: [rescue],
      stored: FakeTripCourses(),
      wrap: goneBelow(500),
    );
    await unlockTrip(tester);
    await showItinerary(tester);
    await openSheet(tester, 'row-3');
    await toggle(tester, 'Rescue Diver');
    tester.view.physicalSize = const Size(400, 2400);
    await tester.pumpAndSettle();
    expect(find.byType(ItineraryDayCard), findsNothing);

    await saveSheet(tester);
    expect(tester.takeException(), isNull);
    expect(sheet, findsNothing);
  });

  testWidgets("a course on the day only through its dives, or a side trip's, "
      'is not ticked', (tester) async {
    await pumpTripCourses(
      tester,
      days: rows,
      courses: [rescue, nitrox, fakeCourse('wreck', 'Wreck Diver')],
      sideTrips: [redSea.copyWith(id: 'side', name: 'Dahab')],
      stored: FakeTripCourses(
        links: [
          fakeLink('rescue', days: [redSeaDay(3)]),
          fakeLink('wreck', tripId: 'side', days: [redSeaDay(3)]),
        ],
        dives: [(courseId: 'nitrox', tripId: 't1', day: redSeaDay(3))],
      ),
    );
    await unlockTrip(tester);
    await showItinerary(tester);
    for (final id in ['rescue', 'nitrox', 'wreck']) {
      expect(onRow(3, id), findsOneWidget, reason: id);
    }
    await openSheet(tester, 'row-3');

    expect(inSheet('Nitrox · ${l.trips_courses_fromDives}'), findsOneWidget);
    await tester.tap(field);
    await tester.pumpAndSettle();
    bool? ticked(String name) => tester
        .widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, name))
        .value;
    expect(ticked('Rescue Diver'), isTrue);
    expect(ticked('Nitrox'), isFalse);
    expect(ticked('Wreck Diver'), isFalse);
  });

  testWidgets('two rows for one date both show the course, and unticking on '
      'one clears both', (tester) async {
    await pumpTripCourses(
      tester,
      days: [
        redSeaRow(3),
        redSeaRow(3, id: 'again'),
      ],
      courses: [rescue],
      stored: FakeTripCourses(
        links: [
          fakeLink('rescue', days: [redSeaDay(3)]),
        ],
      ),
    );
    await unlockTrip(tester);
    await showItinerary(tester);
    expect(chip('rescue'), findsNWidgets(2));

    await openSheet(tester, 'again');
    await toggle(tester, 'Rescue Diver');
    await saveSheet(tester);
    expect(chip('rescue'), findsNothing);
  });

  testWidgets('unlocking the trip keeps the day page where it is', (
    tester,
  ) async {
    await pumpTripCourses(
      tester,
      width: 400,
      courses: const [],
      stored: FakeTripCourses(),
      dives: [
        for (var i = 0; i < 8; i++) Dive(id: 'x$i', dateTime: redSeaDay(2)),
      ],
    );
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(400, 600);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(TripDayPicker.dayTileKey(2)));
    await tester.pumpAndSettle();
    final page = find.byType(TripStoryDayPage);
    double offset() => tester
        .state<ScrollableState>(
          find.descendant(of: page, matching: find.byType(Scrollable)).first,
        )
        .position
        .pixels;
    await tester.drag(page, const Offset(0, -200));
    await tester.pumpAndSettle();
    final before = offset();
    expect(before, greaterThan(0));

    await unlockTrip(tester);
    expect(offset(), before);
  });

  testWidgets('the itinerary works its courses out once, not per day', (
    tester,
  ) async {
    await pumpTripCourses(
      tester,
      days: rows,
      courses: [rescue],
      stored: FakeTripCourses(links: [fakeLink('rescue')]),
    );
    await showItinerary(tester);

    expect(find.byType(ItineraryDayCard), findsNWidgets(4));
    expect(find.byType(TripCoursesBuilder), findsOneWidget);
  });

  testWidgets('many courses with long names fit a phone, in the card and in '
      'the sheet', (tester) async {
    final courses = [
      for (var i = 0; i < 8; i++)
        fakeCourse('c$i', 'Course $i ${'with a very long name ' * 3}'),
    ];
    await pumpTripCourses(
      tester,
      width: 360,
      days: rows,
      courses: courses,
      stored: FakeTripCourses(
        links: [
          for (final c in courses) fakeLink(c.id, days: [redSeaDay(2)]),
        ],
      ),
    );
    await unlockTrip(tester);
    await showItinerary(tester);
    expect(tester.takeException(), isNull);

    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(360, 640);
    await tester.pumpAndSettle();
    await openSheet(tester, 'row-2');
    expect(tester.takeException(), isNull);
    expect(field, findsOneWidget);
  });
}
