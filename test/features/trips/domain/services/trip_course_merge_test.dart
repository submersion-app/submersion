import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/trips/domain/entities/trip_course.dart';
import 'package:submersion/features/trips/domain/entities/trip_course_link.dart';
import 'package:submersion/features/trips/domain/services/trip_course_merge.dart';

/// Which courses a trip has (issue #5913): those put on it, and those with a
/// dive logged there.
void main() {
  final stamp = DateTime(2026);
  DateTime mar(int day) => DateTime(2027, 3, day);

  Course course(String id, [String? name]) => Course(
    id: id,
    diverId: 'd1',
    name: name ?? id,
    agency: 'padi',
    startDate: DateTime(2027),
    createdAt: stamp,
    updatedAt: stamp,
  );

  TripCourseLink link(
    String courseId, {
    String tripId = 't',
    List<DateTime> days = const [],
  }) => TripCourseLink(
    id: '$tripId-$courseId',
    tripId: tripId,
    courseId: courseId,
    days: days,
    createdAt: stamp,
    updatedAt: stamp,
  );

  CourseDiveDay dive(String courseId, int day, {String tripId = 't'}) =>
      (courseId: courseId, tripId: tripId, day: mar(day));

  List<TripCourse> merge({
    List<Course>? courses,
    List<TripCourseLink> links = const [],
    List<CourseDiveDay> dives = const [],
  }) => mergeTripCourses(
    tripId: 't',
    courses: courses ?? [course('a'), course('b'), course('c')],
    links: links,
    dives: dives,
  );

  test('a linked course carries its chosen days', () {
    final only = merge(
      links: [
        link('a', days: [mar(15)]),
      ],
    ).single;

    expect(only.course.id, 'a');
    expect(only.link?.id, 't-a');
    expect(only.fromDivesOnly, isFalse);
    expect(only.sideTripId, isNull);
    expect(only.days, {mar(15)});
  });

  test('a course with only dives is from the dives', () {
    final only = merge(dives: [dive('a', 13), dive('a', 13)]).single;

    expect(only.link, isNull);
    expect(only.fromDivesOnly, isTrue);
    expect(only.diveDays, {mar(13)});
    expect(only.chosenDays, isEmpty);
    expect(only.sideTripId, isNull);
  });

  test('chosen days and dive days join', () {
    final only = merge(
      links: [
        link('a', days: [mar(15)]),
      ],
      dives: [dive('a', 13)],
    ).single;

    expect(only.days, {mar(13), mar(15)});
    expect(only.fromDivesOnly, isFalse);
  });

  test("a side trip's course names its side trip and is not this trip's", () {
    final only = merge(
      links: [
        link('a', tripId: 'side', days: [mar(16)]),
      ],
    ).single;

    expect(only.link, isNull);
    expect(only.sideTripId, 'side');
    expect(only.fromDivesOnly, isFalse);
    expect(only.days, {mar(16)});
  });

  test("this trip's own link wins over a side trip's, with both days", () {
    final only = merge(
      links: [
        link('a', tripId: 'side', days: [mar(16)]),
        link('a', days: [mar(15)]),
      ],
    ).single;

    expect(only.link?.tripId, 't');
    expect(only.sideTripId, isNull);
    expect(only.days, {mar(15), mar(16)});
  });

  test("a course dived only on a side trip names it", () {
    final only = merge(dives: [dive('a', 16, tripId: 'side')]).single;

    expect(only.fromDivesOnly, isTrue);
    expect(only.sideTripId, 'side');
  });

  test("a course dived on the trip and a side trip is the trip's", () {
    final only = merge(
      dives: [
        dive('a', 16, tripId: 'side'),
        dive('a', 13),
      ],
    ).single;

    expect(only.sideTripId, isNull);
    expect(only.days, {mar(13), mar(16)});
  });

  test("a side trip's course dived on the trip still names the side trip", () {
    final only = merge(
      links: [link('a', tripId: 'side')],
      dives: [dive('a', 13)],
    ).single;

    expect(only.sideTripId, 'side');
    expect(only.fromDivesOnly, isFalse);
  });

  test("a link to a course not listed is left out", () {
    expect(merge(links: [link('gone')]), isEmpty);
  });

  test('an accented name sorts with its letter', () {
    final merged = merge(
      courses: [course('z', 'Zenobie'), course('e', 'Épave')],
      links: [link('z'), link('e')],
    );

    expect(merged.map((c) => c.course.id), ['e', 'z']);
  });

  test('ordered by first day, then no days, then name without case', () {
    final merged = merge(
      courses: [
        course('late', 'Alpha'),
        course('none2', 'bravo'),
        course('none1', 'Alpine'),
        course('early', 'Zulu'),
        course('same', 'Able'),
      ],
      links: [
        link('late', days: [mar(16)]),
        link('none2'),
        link('none1'),
        link('early', days: [mar(12), mar(19)]),
        link('same', days: [mar(16)]),
      ],
    );

    expect(
      [for (final c in merged) c.course.id],
      ['early', 'same', 'late', 'none1', 'none2'],
    );
  });

  test('coursesOnDay keeps those running that day, in order', () {
    final merged = merge(
      links: [
        link('a', days: [mar(15), mar(16)]),
        link('b', days: [mar(16)]),
        link('c'),
      ],
    );

    expect(
      [
        for (final c in coursesOnDay(merged, DateTime(2027, 3, 16, 14)))
          c.course.id,
      ],
      ['a', 'b'],
    );
    expect(coursesOnDay(merged, mar(17)), isEmpty);
  });
}
