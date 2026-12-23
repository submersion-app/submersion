import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/trips/domain/entities/trip_course_link.dart';
import 'package:submersion/features/trips/presentation/editing/trip_courses_sitting.dart';

final _t0 = DateTime(2026, 12, 1);
final _now = DateTime(2026, 12, 22);
DateTime _mar(int day) => DateTime(2027, 3, day);

TripCourseLink _link(String courseId, [List<DateTime> days = const []]) =>
    TripCourseLink(
      id: 'l-$courseId',
      tripId: 'trip',
      courseId: courseId,
      days: days,
      createdAt: _t0,
      updatedAt: _t0,
    );

/// The courses of a trip as its sitting changes them (issue #5913).
void main() {
  var minted = 0;
  String newId() => 'new-${minted++}';
  setUp(() => minted = 0);

  group('withCoursesSet', () {
    test('keeps the days of courses that stay, adds new ones with none, and '
        'drops the rest', () {
      final next = withCoursesSet(
        [
          _link('rescue', [_mar(13)]),
          _link('nitrox', [_mar(14)]),
        ],
        ['rescue', 'deep'],
        tripId: 'trip',
        newId: newId,
        now: _now,
      );
      expect(next.map((l) => l.courseId), ['rescue', 'deep']);
      expect(next.first, _link('rescue', [_mar(13)]));
      expect(next.last.days, isEmpty);
      expect(next.last.id, 'new-0');
      expect(next.last.tripId, 'trip');
      expect(next.last.createdAt, _now);
    });
  });

  group('withCourseDay', () {
    List<TripCourseLink> set(
      List<TripCourseLink> links,
      String courseId,
      DateTime day, {
      required bool on,
    }) => withCourseDay(
      links,
      courseId,
      day,
      on: on,
      tripId: 'trip',
      newId: newId,
      now: _now,
    );

    test('adds a day in order, and takes one off', () {
      final links = [
        _link('rescue', [_mar(14)]),
        _link('nitrox', [_mar(14)]),
      ];
      final on = set(links, 'rescue', _mar(13), on: true);
      expect(on[0].days, [_mar(13), _mar(14)]);
      expect(on[1], links[1]);

      final off = set(on, 'rescue', _mar(14), on: false);
      expect(off[0].days, [_mar(13)]);
    });

    test('keeps the days outside the dates the trip has now', () {
      final before = [
        _link('rescue', [DateTime(2026, 5, 1), _mar(13)]),
      ];
      final next = set(before, 'rescue', _mar(13), on: false);
      expect(next.single.days, [DateTime(2026, 5, 1)]);
    });

    test('puts a course not on the trip yet on it, with that day', () {
      final next = set([_link('rescue')], 'deep', _mar(13), on: true);
      expect(next.map((l) => l.courseId), ['rescue', 'deep']);
      expect(next.last.days, [_mar(13)]);
      expect(next.last.tripId, 'trip');
    });
  });

  group('withDayCourses', () {
    test('adds a course not on the trip yet, with that day', () {
      final next = withDayCourses(
        [_link('rescue')],
        _mar(13),
        ['rescue', 'deep'],
        tripId: 'trip',
        newId: newId,
        now: _now,
      );
      expect(next.map((l) => l.courseId), ['rescue', 'deep']);
      expect(next[0].days, [_mar(13)]);
      expect(next[1].days, [_mar(13)]);
    });

    test('takes the day off an unticked course and keeps it on the trip', () {
      final next = withDayCourses(
        [
          _link('rescue', [_mar(13), _mar(14)]),
          _link('nitrox', [_mar(15)]),
        ],
        _mar(13),
        const [],
        tripId: 'trip',
        newId: newId,
        now: _now,
      );
      expect(next[0].days, [_mar(14)]);
      expect(next[1], _link('nitrox', [_mar(15)]));
    });
  });
}
