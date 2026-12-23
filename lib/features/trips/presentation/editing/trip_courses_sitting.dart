import 'package:submersion/features/trips/data/repositories/trip_course_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/entities/trip_course_link.dart';
import 'package:submersion/features/trips/domain/services/trip_course_days.dart';
import 'package:submersion/features/trips/domain/services/trip_dive_days.dart';
import 'package:submersion/features/trips/presentation/editing/trip_card_ids.dart';
import 'package:submersion/shared/widgets/record_editing/sitting_list.dart';

/// The active diver's courses on a trip (issue #5913), held in its sitting:
/// changed on the Courses card and on the itinerary days, and written at
/// Save. [viewer] answers the active diver, whose courses alone are read, so
/// another profile's on a shared trip are never written.
///
/// What the list holds lives in the sitting under its key, so every list
/// made by this function is the same list.
SittingList<Trip, TripCourseLink> tripCourseLinks({
  required TripCourseRepository repository,
  required Future<String?> Function() viewer,
}) => SittingList<Trip, TripCourseLink>(
  key: 'trip.courses',
  cardId: TripCardId.courses.name,
  read: (trip) async {
    final diverId = await viewer();
    if (diverId == null) return const [];
    return repository.getByTripId(trip.id, diverId: diverId);
  },
  write: (trip, loaded, current) => repository.applyChanges(loaded, current),
);

/// [links] with exactly the courses [courseIds]: those that stay keep their
/// days, new ones have none.
List<TripCourseLink> withCoursesSet(
  List<TripCourseLink> links,
  List<String> courseIds, {
  required String tripId,
  required String Function() newId,
  required DateTime now,
}) {
  final wanted = courseIds.toSet();
  final held = {for (final l in links) l.courseId};
  return [
    for (final l in links)
      if (wanted.contains(l.courseId)) l,
    for (final id in wanted)
      if (!held.contains(id)) _newLink(newId(), tripId, id, const [], now),
  ];
}

/// [links] with the calendar day [day] of course [courseId] on or off. Its
/// other days stay, those outside the trip's dates among them. A course not
/// on the trip yet, there through its dives, joins it with that day.
List<TripCourseLink> withCourseDay(
  List<TripCourseLink> links,
  String courseId,
  DateTime day, {
  required bool on,
  required String tripId,
  required String Function() newId,
  required DateTime now,
}) => [
  for (final l in links)
    if (l.courseId == courseId)
      l.copyWith(days: _withDay(l.days, day, on: on))
    else
      l,
  if (on && !links.any((l) => l.courseId == courseId))
    _newLink(newId(), tripId, courseId, [tripDay(day)], now),
];

/// The courses [links] have on the calendar day [day], for a choice of them
/// that [withDayCourses] then takes.
Set<String> courseIdsOnDay(List<TripCourseLink> links, DateTime day) => {
  for (final l in links)
    if (l.days.contains(tripDay(day))) l.courseId,
};

/// [links] with exactly the courses [courseIds] on the calendar day [day]. A
/// course not on the trip yet joins it with that day; one taken off the day
/// stays on the trip.
List<TripCourseLink> withDayCourses(
  List<TripCourseLink> links,
  DateTime day,
  List<String> courseIds, {
  required String tripId,
  required String Function() newId,
  required DateTime now,
}) {
  final wanted = courseIds.toSet();
  final held = {for (final l in links) l.courseId};
  return [
    for (final l in links)
      if (l.days.contains(tripDay(day)) == wanted.contains(l.courseId))
        l
      else
        l.copyWith(
          days: _withDay(l.days, day, on: wanted.contains(l.courseId)),
        ),
    for (final id in wanted)
      if (!held.contains(id))
        _newLink(newId(), tripId, id, [tripDay(day)], now),
  ];
}

List<DateTime> _withDay(List<DateTime> days, DateTime day, {required bool on}) {
  final date = tripDay(day);
  return normalizedCourseDays([
    for (final d in days)
      if (tripDay(d) != date) d,
    if (on) date,
  ]);
}

TripCourseLink _newLink(
  String id,
  String tripId,
  String courseId,
  List<DateTime> days,
  DateTime now,
) => TripCourseLink(
  id: id,
  tripId: tripId,
  courseId: courseId,
  days: days,
  createdAt: now,
  updatedAt: now,
);
