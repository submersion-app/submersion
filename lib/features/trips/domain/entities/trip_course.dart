import 'package:equatable/equatable.dart';

import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/trips/domain/entities/trip_course_link.dart';

/// A dive logged for a course: the trip it is on, and its calendar day.
typedef CourseDiveDay = ({String courseId, String tripId, DateTime day});

/// A course as a trip shows it (issue #5913): on the trip because the diver
/// put it there, because dives logged there count for it, or both.
class TripCourse extends Equatable {
  final Course course;

  /// The trip's own link. Null when the course is there only through its
  /// dives, or only on a side trip.
  final TripCourseLink? link;

  /// The days chosen for the course, on this trip and on its side trips.
  final Set<DateTime> chosenDays;

  /// The days with a dive logged for the course.
  final Set<DateTime> diveDays;

  /// The side trip the course was put on when this trip itself was not, or,
  /// put on neither, the one it was dived on when this trip was not.
  final String? sideTripId;

  /// Whether only the logged dives put the course here.
  final bool fromDivesOnly;

  const TripCourse({
    required this.course,
    this.link,
    this.chosenDays = const {},
    this.diveDays = const {},
    this.sideTripId,
    this.fromDivesOnly = false,
  });

  /// Every day the course runs, chosen or dived.
  Set<DateTime> get days => {...chosenDays, ...diveDays};

  @override
  List<Object?> get props => [
    course,
    link,
    chosenDays,
    diveDays,
    sideTripId,
    fromDivesOnly,
  ];
}
