import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/courses/presentation/providers/course_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/trips/data/repositories/trip_course_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/entities/trip_course.dart';
import 'package:submersion/features/trips/domain/entities/trip_course_link.dart';
import 'package:submersion/features/trips/domain/services/trip_course_days.dart';
import 'package:submersion/features/trips/domain/services/trip_course_merge.dart';
import 'package:submersion/features/trips/domain/services/trip_dive_days.dart';
import 'package:submersion/features/trips/domain/services/trip_story_builder.dart';
import 'package:submersion/features/trips/presentation/providers/liveaboard_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';

/// A trip a course is on (issue #5913). [link] is null when only the
/// course's logged dives put it there; [days] are the chosen and the dived.
typedef CourseTrip = ({Trip trip, TripCourseLink? link, Set<DateTime> days});

final tripCourseRepositoryProvider = Provider<TripCourseRepository>(
  (ref) => TripCourseRepository(),
);

/// The active diver's courses on a trip and its side trips, chosen or dived,
/// as `mergeTripCourses` orders them. None without an active diver.
final tripCoursesProvider = FutureProvider.family<List<TripCourse>, String>((
  ref,
  tripId,
) async {
  final repository = ref.watch(tripCourseRepositoryProvider);
  ref
    ..invalidateSelfWhen(repository.watchChanges())
    ..invalidateSelfWhen(repository.watchDiveCourseChanges());
  final diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
  if (diverId == null) return const [];
  final courses = await ref.watch(allCoursesProvider.future);
  return mergeTripCourses(
    tripId: tripId,
    courses: courses,
    links: await repository.getWithSideTrips(tripId, diverId: diverId),
    dives: await repository.diveDaysForTrip(tripId, diverId: diverId),
  );
});

/// The days a trip's own pages show, which its courses' days are numbered
/// from. Null for a trip with no dates and no dives.
final tripDaySpanProvider = FutureProvider.family<DaySpan?, String>((
  ref,
  tripId,
) async {
  final trip = await ref.watch(tripByIdProvider(tripId).future);
  if (trip == null) return null;
  return tripStoryDaySpan(
    trip: trip,
    dives: await ref.watch(divesForTripProvider(tripId).future),
    itineraryDays: await ref.watch(itineraryDaysProvider(tripId).future),
  );
});

/// The trips a course is on, chosen or dived, that the active diver can see:
/// those without dates first, then by start, the newest first.
final courseTripsProvider = FutureProvider.family<List<CourseTrip>, String>((
  ref,
  courseId,
) async {
  final repository = ref.watch(tripCourseRepositoryProvider);
  ref
    ..invalidateSelfWhen(repository.watchChanges())
    ..invalidateSelfWhen(repository.watchDiveCourseChanges());
  final trips = await ref.watch(allTripsProvider.future);
  return courseTripsOf(
    trips: trips,
    links: await repository.getByCourseId(courseId),
    dives: await repository.diveDaysForCourse(courseId),
  );
});

/// Pure. Those of [trips] with a link in [links] or a dive in [dives], one
/// course's both, each once.
List<CourseTrip> courseTripsOf({
  required List<Trip> trips,
  required List<TripCourseLink> links,
  required List<CourseDiveDay> dives,
}) {
  final linkOf = {for (final l in links) l.tripId: l};
  final divedOf = <String, Set<DateTime>>{};
  for (final d in dives) {
    divedOf.putIfAbsent(d.tripId, () => {}).add(tripDay(d.day));
  }
  return [
    for (final trip in trips)
      if (linkOf.containsKey(trip.id) || divedOf.containsKey(trip.id))
        (
          trip: trip,
          link: linkOf[trip.id],
          days: {...?linkOf[trip.id]?.days.map(tripDay), ...?divedOf[trip.id]},
        ),
  ]..sort(_newestFirst);
}

int _newestFirst(CourseTrip a, CourseTrip b) {
  final start = a.trip.startDate, other = b.trip.startDate;
  if (start != null && other != null && start != other) {
    return other.compareTo(start);
  }
  if ((start == null) != (other == null)) return start == null ? -1 : 1;
  final byName = a.trip.name.toLowerCase().compareTo(b.trip.name.toLowerCase());
  return byName != 0 ? byName : a.trip.id.compareTo(b.trip.id);
}
