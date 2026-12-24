import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/trips/domain/entities/itinerary_day.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/providers/side_trip_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../pages/trip_courses_fakes.dart';
import '../../pages/trip_detail_page_unlock_harness.dart';

final _l = AppLocalizationsEn();

/// A day of [redSea], 1 June 2030 being day 1.
DateTime redSeaDay(int number) => DateTime(2030, 6, number);

/// Pumps the trip page for diver `d1`, with [courses] and what [stored] holds
/// of them on its trips.
Future<TripPageHarness> pumpTripCourses(
  WidgetTester tester, {
  required FakeTripCourses stored,
  required List<Course> courses,
  Trip? trip,
  List<Trip> sideTrips = const [],
  List<Dive> dives = const [],
  List<ItineraryDay> days = const [],
  double width = 600,
  Widget Function(Widget page)? wrap,
}) => pumpTripPage(
  tester,
  trip: trip,
  size: Size(width, 2400),
  activeDiverId: 'd1',
  tripCourses: stored,
  courses: courses,
  dives: dives,
  days: days,
  wrap: wrap,
  extraOverrides: [
    sideTripsProvider(
      (trip ?? redSea).id,
    ).overrideWith((ref) async => sideTrips),
  ],
);

/// A dive day row of [redSea]'s itinerary; two rows may share a [number].
ItineraryDay redSeaRow(int number, {String? id}) => ItineraryDay(
  id: id ?? 'row-$number',
  tripId: 't1',
  dayNumber: number,
  date: redSeaDay(number),
  dayType: DayType.diveDay,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

/// Wraps the trip page in a router whose course pages say their id.
/// Handed the same page again, it keeps its router.
Widget Function(Widget page) withCourseRoutes() {
  GoRouter? router;
  return (page) {
    router ??= GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => page),
        GoRoute(
          path: '/courses/:id',
          builder: (_, state) =>
              Scaffold(body: Text('course ${state.pathParameters['id']}')),
        ),
      ],
    );
    return Router.withConfig(config: router!);
  };
}

/// Wraps a page as a list's pane is: gone once the window is narrower than
/// [width], as when a tablet is turned upright.
Widget Function(Widget page) goneBelow(double width) =>
    (page) => Builder(
      builder: (context) => MediaQuery.sizeOf(context).width < width
          ? const SizedBox.shrink()
          : page,
    );

Future<void> unlockTrip(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.lock_outline));
  await tester.pumpAndSettle();
}

/// Opens the Courses card of an unlocked page that shows it.
Future<void> openCourses(WidgetTester tester) async {
  final pencil = find.byTooltip(_l.recordEdit_editCardTooltip(_l.nav_courses));
  await tester.ensureVisible(pencil);
  await tester.tap(pencil);
  await tester.pumpAndSettle();
}

Future<void> saveTrip(WidgetTester tester) async {
  await tester.tap(find.text(_l.forms_save));
  await tester.pumpAndSettle();
}
