import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/presentation/providers/course_providers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/providers/side_trip_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../pages/trip_courses_fakes.dart';
import '../../pages/trip_detail_page_unlock_harness.dart';

final _l = AppLocalizationsEn();

/// The course list the checklist reads, without a database.
class _FakeCourseList extends StateNotifier<AsyncValue<List<Course>>>
    implements CourseListNotifier {
  _FakeCourseList(List<Course> courses) : super(AsyncValue.data(courses));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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
  wrap: wrap,
  extraOverrides: [
    courseListNotifierProvider.overrideWith((ref) => _FakeCourseList(courses)),
    sideTripsProvider(
      (trip ?? redSea).id,
    ).overrideWith((ref) async => sideTrips),
  ],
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
