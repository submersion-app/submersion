import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/presentation/providers/course_providers.dart';
import 'package:submersion/features/trips/data/repositories/trip_course_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip_course.dart';
import 'package:submersion/features/trips/domain/entities/trip_course_link.dart';
import 'package:submersion/features/trips/domain/services/trip_course_days.dart';

/// The courses of trips without a database (issue #5913): [links] and
/// [dives] as stored, and each save recorded.
class FakeTripCourses implements TripCourseRepository {
  FakeTripCourses({this.links = const [], this.dives = const []});

  List<TripCourseLink> links;
  List<CourseDiveDay> dives;
  final saves =
      <({List<TripCourseLink> loaded, List<TripCourseLink> current})>[];

  /// The reads throw, as a database that cannot be read does.
  bool failRead = false;

  /// Only the read of a trip with its side trips throws, so the page has the
  /// trip's own links and not the courses it draws.
  bool failWithSideTrips = false;

  List<T> _read<T>(Iterable<T> rows) {
    if (failRead) throw StateError('the read failed');
    return rows.toList();
  }

  @override
  Stream<void> watchChanges() => const Stream.empty();

  @override
  Stream<void> watchDiveCourseChanges() => const Stream.empty();

  @override
  Future<List<TripCourseLink>> getByTripId(
    String tripId, {
    required String diverId,
  }) async => _read(links.where((l) => l.tripId == tripId));

  @override
  Future<List<TripCourseLink>> getWithSideTrips(
    String tripId, {
    required String diverId,
  }) async {
    if (failWithSideTrips) throw StateError('the read failed');
    return _read(links);
  }

  @override
  Future<List<TripCourseLink>> getByCourseId(String courseId) async =>
      _read(links.where((l) => l.courseId == courseId));

  @override
  Future<List<CourseDiveDay>> diveDaysForTrip(
    String tripId, {
    required String diverId,
  }) async => _read(dives);

  @override
  Future<List<CourseDiveDay>> diveDaysForCourse(String courseId) async =>
      _read(dives.where((d) => d.courseId == courseId));

  @override
  Future<DaySpan?> diveSpanForTrip(String tripId, {String? diverId}) async =>
      null;

  @override
  Future<bool> applyChanges(
    List<TripCourseLink> loaded,
    List<TripCourseLink> current,
  ) async {
    saves.add((loaded: loaded, current: current));
    links = current;
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The course list the course checklist reads, without a database.
class FakeCourseList extends StateNotifier<AsyncValue<List<Course>>>
    implements CourseListNotifier {
  FakeCourseList(List<Course> courses) : super(AsyncValue.data(courses));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A course of diver `d1`.
Course fakeCourse(String id, String name, {String agency = 'padi'}) => Course(
  id: id,
  diverId: 'd1',
  name: name,
  agency: agency,
  startDate: DateTime(2026, 5, 1),
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

/// Course [courseId] on [tripId], on [days].
TripCourseLink fakeLink(
  String courseId, {
  String tripId = 't1',
  List<DateTime> days = const [],
}) => TripCourseLink(
  id: 'l-$tripId-$courseId',
  tripId: tripId,
  courseId: courseId,
  days: days,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);
