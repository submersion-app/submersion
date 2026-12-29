import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/presentation/editing/course_card_ids.dart';
import 'package:submersion/features/trips/data/repositories/trip_course_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip_course_link.dart';
import 'package:submersion/shared/widgets/record_editing/sitting_list.dart';

/// The trips a course is on (issue #5913), held in its page's sitting: added
/// and removed on the Trips card, and written at Save. A link keeps the days
/// chosen on its trip, which are not changed here.
///
/// What the list holds lives in the sitting under its key, so every list
/// made by this function is the same list.
SittingList<Course, TripCourseLink> courseTripLinks(
  TripCourseRepository repository,
) => SittingList<Course, TripCourseLink>(
  key: 'course.trips',
  cardId: CourseCardId.trips.name,
  read: (course) => repository.getByCourseId(course.id),
  write: (course, loaded, current) => repository.applyChanges(loaded, current),
);
