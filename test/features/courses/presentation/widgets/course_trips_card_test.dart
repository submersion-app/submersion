import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/features/courses/presentation/editing/course_card_ids.dart';
import 'package:submersion/features/courses/presentation/editing/course_edit_cards.dart';
import 'package:submersion/features/courses/presentation/widgets/course_trips_card.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/entities/trip_course_link.dart';
import 'package:submersion/features/trips/presentation/widgets/trip_picker_sheet.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/record_editing/add_strip.dart';

import '../../../trips/presentation/pages/trip_courses_fakes.dart';
import '../pages/course_detail_page_unlock_harness.dart';

/// The Trips card of the course page (issue #5913).
void main() {
  final l = AppLocalizationsEn();
  final now = DateTime(2026);
  Trip trip(String id, String name, {int? day, int length = 7}) => Trip(
    id: id,
    diverId: 'd1',
    name: name,
    startDate: day == null ? null : DateTime(2030, 6, day),
    endDate: day == null ? null : DateTime(2030, 6, day + length),
    createdAt: now,
    updatedAt: now,
  );
  TripCourseLink link(String tripId, [List<DateTime> days = const []]) =>
      fakeLink(rescue.id, tripId: tripId, days: days);
  DateTime june(int day) => DateTime(2030, 6, day);

  final redSea = trip('sea', 'Red Sea', day: 1);
  final malta = trip('malta', 'Malta', day: 15);
  final someday = trip('someday', 'Someday');

  final card = find.byKey(CourseTripsCard.cardKey);
  Finder row(String id) => find.byKey(Key('course-trip-$id'));
  Finder remove(String id) => find.byKey(Key('course-trip-remove-$id'));
  Finder inRow(String id, String text) =>
      find.descendant(of: row(id), matching: find.textContaining(text));
  final offer = find.descendant(
    of: find.byType(AddStrip),
    matching: find.text(l.nav_trips),
  );
  final add = find.byKey(const Key('course-trips-add'));

  Future<void> unlock(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.lock_outline));
    await tester.pumpAndSettle();
  }

  Future<void> openCard(WidgetTester tester) async {
    await tester.tap(find.byTooltip(l.recordEdit_editCardTooltip(l.nav_trips)));
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text(l.forms_save));
    await tester.pumpAndSettle();
  }

  testWidgets("each trip has its dates and the course's days on it", (
    tester,
  ) async {
    await pumpCoursePage(
      tester,
      trips: [redSea, malta, someday],
      tripCourses: FakeTripCourses(
        links: [
          link('sea', [june(2), june(3), june(4)]),
          link('someday'),
        ],
        dives: [(courseId: rescue.id, tripId: 'malta', day: june(16))],
      ),
    );

    expect(inRow('sea', 'Red Sea'), findsOneWidget);
    expect(inRow('sea', '2030'), findsOneWidget);
    expect(inRow('sea', 'Days 2 to 4'), findsOneWidget);
    expect(inRow('someday', l.trips_list_datesNotSet), findsOneWidget);
    expect(inRow('someday', l.trips_courses_noDays), findsNothing);
    expect(inRow('malta', 'Day 2'), findsOneWidget);
    expect(inRow('malta', l.trips_courses_fromDives), findsOneWidget);
    expect(
      tester.getTopLeft(card).dy,
      lessThan(
        tester.getTopLeft(find.text(l.courses_section_trainingDives)).dy,
      ),
    );
  });

  testWidgets('a tap opens the trip', (tester) async {
    GoRouter? router;
    await pumpCoursePage(
      tester,
      trips: [redSea],
      tripCourses: FakeTripCourses(links: [link('sea')]),
      wrap: (page) {
        router ??= GoRouter(
          routes: [
            GoRoute(path: '/', builder: (_, _) => page),
            GoRoute(
              path: '/trips/:id',
              builder: (_, state) =>
                  Scaffold(body: Text('trip ${state.pathParameters['id']}')),
            ),
          ],
        );
        return Router.withConfig(config: router!);
      },
    );
    await tester.tap(row('sea'));
    await tester.pumpAndSettle();

    expect(find.text('trip sea'), findsOneWidget);
  });

  testWidgets('with no trips there is no card, and the strip offers it', (
    tester,
  ) async {
    await pumpCoursePage(tester, trips: [redSea]);
    expect(card, findsNothing);
    await unlock(tester);
    expect(offer, findsOneWidget);

    await tester.ensureVisible(offer);
    await tester.pumpAndSettle();
    await tester.tap(offer);
    await tester.pumpAndSettle();
    expect(add, findsOneWidget);
  });

  testWidgets('the strip does not offer trips the course has', (tester) async {
    await pumpCoursePage(
      tester,
      trips: [redSea],
      tripCourses: FakeTripCourses(links: [link('sea')]),
    );
    await unlock(tester);
    expect(offer, findsNothing);
  });

  testWidgets('a trip added has no days, and days chosen on the other trip '
      'stay', (tester) async {
    final stored = FakeTripCourses(
      links: [
        link('sea', [june(2)]),
      ],
    );
    final harness = await pumpCoursePage(
      tester,
      trips: [redSea, someday],
      tripCourses: stored,
    );
    await unlock(tester);
    await openCard(tester);
    await tester.tap(add);
    await tester.pumpAndSettle();

    Finder tile(String name) => find.descendant(
      of: find.byType(TripPickerSheet),
      matching: find.widgetWithText(ListTile, name),
    );
    expect(tester.widget<ListTile>(tile('Red Sea')).enabled, isFalse);
    expect(find.text(l.courses_trips_alreadyAdded), findsOneWidget);
    // A trip not dated yet is the point of planning ahead.
    await tester.tap(tile('Someday'));
    await tester.pumpAndSettle();
    expect(find.byType(TripPickerSheet), findsNothing);
    expect(find.text('Someday'), findsOneWidget);
    expect(stored.saves, isEmpty, reason: 'held until Save');

    await save(tester);
    expect(harness.save.calls.single.cards, {'trips'});
    expect(
      {for (final l in stored.saves.single.current) l.tripId: l.days},
      {
        'sea': [june(2)],
        'someday': <DateTime>[],
      },
    );
  });

  for (final (name, created) in [
    ('a trip created from the picker is added', 'someday'),
    ('a new trip given up adds none', null),
  ]) {
    testWidgets(name, (tester) async {
      GoRouter? router;
      final stored = FakeTripCourses(links: [link('sea')]);
      await pumpCoursePage(
        tester,
        trips: [redSea, someday],
        tripCourses: stored,
        wrap: (page) {
          router ??= GoRouter(
            routes: [
              GoRoute(path: '/', builder: (_, _) => page),
              GoRoute(
                path: '/trips/new',
                builder: (context, _) => Scaffold(
                  body: TextButton(
                    onPressed: () => context.pop(created),
                    child: const Text('leave the new trip'),
                  ),
                ),
              ),
            ],
          );
          return Router.withConfig(config: router!);
        },
      );
      await unlock(tester);
      await openCard(tester);
      await tester.tap(add);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.trips_picker_newTrip));
      await tester.pumpAndSettle();
      await tester.tap(find.text('leave the new trip'));
      await tester.pumpAndSettle();

      expect(remove('sea'), findsOneWidget);
      expect(
        remove('someday'),
        created == null ? findsNothing : findsOneWidget,
      );
      if (created == null) return;
      await save(tester);
      expect(stored.saves.single.current.map((l) => l.tripId), [
        'sea',
        'someday',
      ]);
    });
  }

  test("the course's own values never call the card empty", () {
    expect(courseEditCards[CourseCardId.trips]!.isEmpty(rescue), isFalse);
  });

  testWidgets('Remove takes the trip off at Save, and a trip there only '
      'through dives has none', (tester) async {
    final stored = FakeTripCourses(
      links: [link('sea')],
      dives: [(courseId: rescue.id, tripId: 'malta', day: june(16))],
    );
    await pumpCoursePage(tester, trips: [redSea, malta], tripCourses: stored);
    await unlock(tester);
    await openCard(tester);
    expect(find.text('Malta'), findsOneWidget);
    expect(remove('malta'), findsNothing);

    expect(find.byTooltip('Remove Red Sea'), findsOneWidget);
    await tester.tap(remove('sea'));
    await tester.pumpAndSettle();
    await save(tester);
    expect(stored.saves.single.loaded, hasLength(1));
    expect(stored.saves.single.current, isEmpty);
  });

  testWidgets('trips that cannot be read say so, and Retry reads them', (
    tester,
  ) async {
    final stored = FakeTripCourses(links: [link('sea')]);
    await pumpCoursePage(tester, trips: [redSea], tripCourses: stored);
    stored.failRead = true;
    await unlock(tester);
    await openCard(tester);
    expect(find.text(l.courses_trips_errorLoading), findsOneWidget);
    expect(add, findsNothing);

    stored.failRead = false;
    await tester.tap(find.text(l.common_action_retry));
    await tester.pumpAndSettle();
    expect(find.text(l.courses_trips_errorLoading), findsNothing);
    expect(remove('sea'), findsOneWidget);
  });

  testWidgets('25 trips with long names fit a phone, read and open', (
    tester,
  ) async {
    final trips = [
      for (var i = 0; i < 25; i++)
        trip('t$i', 'Trip $i ${'with a very long name ' * 3}', day: i + 1),
    ];
    await pumpCoursePage(
      tester,
      size: const Size(360, 4000),
      trips: trips,
      tripCourses: FakeTripCourses(links: [for (final t in trips) link(t.id)]),
    );
    expect(tester.takeException(), isNull);
    expect(row('t24'), findsOneWidget);

    await unlock(tester);
    await openCard(tester);
    expect(tester.takeException(), isNull);
    expect(remove('t24'), findsOneWidget);
  });
}
