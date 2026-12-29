import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/domain/services/course_trip_cost.dart';
import 'package:submersion/features/courses/presentation/providers/course_query_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/features/trips/presentation/providers/trip_cost_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';

/// What trip cost lines pay for one course, with their trips named (issue
/// #5959).
final courseTripCostsProvider = FutureProvider.family<CourseTripCosts, String>((
  ref,
  courseId,
) async {
  final repository = ref.watch(tripCostRepositoryProvider);
  final trips = ref.watch(tripRepositoryProvider);
  final currency = ref.watch(defaultCurrencyProvider);
  ref.invalidateSelfWhen(repository.watchChanges());
  final lines = await repository.getForCourse(courseId);
  return courseTripCosts(lines, {
    for (final id in {for (final line in lines) line.tripId})
      id: (await trips.getTripById(id))?.name ?? '',
  }, currency);
});

/// The same for every course that has any, by course id and in one read. Its
/// trips have no names: a list only shows the amount.
final allCourseTripCostsProvider = FutureProvider<Map<String, CourseTripCosts>>(
  (ref) async {
    final repository = ref.watch(tripCostRepositoryProvider);
    final currency = ref.watch(defaultCurrencyProvider);
    ref.invalidateSelfWhen(repository.watchChanges());
    final byCourse = <String, List<TripCost>>{};
    for (final line in await repository.getCourseLines()) {
      (byCourse[line.courseId!] ??= []).add(line);
    }
    return {
      for (final MapEntry(key: id, value: lines) in byCourse.entries)
        id: courseTripCosts(lines, const {}, currency),
    };
  },
);

/// The courses as the table shows them, each with the cost its page shows.
/// Kept as one list until something in it changes, as the table sorts a new
/// list again.
final tableCoursesProvider = Provider<AsyncValue<List<Course>>>((ref) {
  final courses = ref.watch(filteredCoursesProvider);
  final costs = ref.watch(allCourseTripCostsProvider).value;
  if (costs == null || costs.isEmpty) return courses;
  return courses.whenData(
    (list) => [
      for (final course in list)
        courseShowingTripCost(course, costs[course.id]),
    ],
  );
});
