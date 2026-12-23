import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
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

/// What a trip's courses are worked out from: the active diver's courses,
/// and the links and dive days of the trip and its side trips.
typedef TripCourseInputs = ({
  List<Course> courses,
  List<TripCourseLink> links,
  List<CourseDiveDay> dives,
});

/// The stored [TripCourseInputs] of a trip. Its own provider because an
/// unlocked page puts the sitting's links in place of the stored ones. Empty
/// without an active diver.
final tripCourseInputsProvider =
    FutureProvider.family<TripCourseInputs, String>((ref, tripId) async {
      final repository = ref.watch(tripCourseRepositoryProvider);
      ref
        ..invalidateSelfWhen(repository.watchChanges())
        ..invalidateSelfWhen(repository.watchDiveCourseChanges());
      final diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
      if (diverId == null) {
        return const (
          courses: <Course>[],
          links: <TripCourseLink>[],
          dives: <CourseDiveDay>[],
        );
      }
      return (
        courses: await ref.watch(allCoursesProvider.future),
        links: await repository.getWithSideTrips(tripId, diverId: diverId),
        dives: await repository.diveDaysForTrip(tripId, diverId: diverId),
      );
    });

/// The active diver's courses on a trip and its side trips, chosen or dived,
/// as `mergeTripCourses` orders them.
final tripCoursesProvider = FutureProvider.family<List<TripCourse>, String>((
  ref,
  tripId,
) async {
  final inputs = await ref.watch(tripCourseInputsProvider(tripId).future);
  return tripCoursesWith(tripId, inputs);
});

/// Pure. The courses of [tripId] from [inputs]; with [own], the trip's own
/// links are those instead of the stored ones, as its sitting holds them.
List<TripCourse> tripCoursesWith(
  String tripId,
  TripCourseInputs inputs, {
  List<TripCourseLink>? own,
}) => mergeTripCourses(
  tripId: tripId,
  courses: inputs.courses,
  links: own == null
      ? inputs.links
      : [
          ...own,
          for (final l in inputs.links)
            if (l.tripId != tripId) l,
        ],
  dives: inputs.dives,
);

/// The days a trip's own pages show, which its courses' days are numbered
/// from. Null for a trip with no dates and no dives. Reads only when its
/// dives were: a course's page asks this of every trip it lists.
final tripDaySpanProvider = FutureProvider.family<DaySpan?, String>((
  ref,
  tripId,
) async {
  final repository = ref.watch(tripCourseRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchDiveCourseChanges());
  final trip = await ref.watch(tripByIdProvider(tripId).future);
  if (trip == null) return null;
  final dives = await repository.diveSpanForTrip(
    tripId,
    diverId: await ref.watch(validatedCurrentDiverIdProvider.future),
  );
  return tripDaySpanCovering(
    trip: trip,
    diveTimes: [
      if (dives != null) ...[dives.start, dives.end],
    ],
    itineraryDays: await ref.watch(itineraryDaysProvider(tripId).future),
  );
});

/// What a course's trips are worked out from: the trips the active diver can
/// see, and the course's own links and dive days.
typedef CourseTripInputs = ({
  List<Trip> trips,
  List<TripCourseLink> links,
  List<CourseDiveDay> dives,
});

/// The stored [CourseTripInputs] of a course. Its own provider because an
/// unlocked page puts the sitting's links in place of the stored ones.
final courseTripInputsProvider =
    FutureProvider.family<CourseTripInputs, String>((ref, courseId) async {
      final repository = ref.watch(tripCourseRepositoryProvider);
      ref
        ..invalidateSelfWhen(repository.watchChanges())
        ..invalidateSelfWhen(repository.watchDiveCourseChanges());
      return (
        trips: await ref.watch(allTripsProvider.future),
        links: await repository.getByCourseId(courseId),
        dives: await repository.diveDaysForCourse(courseId),
      );
    });

/// The trips a course is on, chosen or dived, that the active diver can see:
/// those without dates first, then by start, the newest first.
final courseTripsProvider = FutureProvider.family<List<CourseTrip>, String>((
  ref,
  courseId,
) async {
  final inputs = await ref.watch(courseTripInputsProvider(courseId).future);
  return courseTripsOf(
    trips: inputs.trips,
    links: inputs.links,
    dives: inputs.dives,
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
  final byName = compareTextForSort(a.trip.name, b.trip.name);
  return byName != 0 ? byName : a.trip.id.compareTo(b.trip.id);
}
