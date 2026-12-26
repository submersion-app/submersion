import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';

Course _course({required DateTime startDate, DateTime? completionDate}) =>
    Course(
      id: 'c1',
      diverId: 'd1',
      name: 'Open Water',
      agency: CertificationAgency.padi.name,
      startDate: startDate,
      completionDate: completionDate,
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

void main() {
  group('Course start', () {
    final midnight = DateTime(2026, 5, 27);
    final lateEvening = DateTime(2026, 5, 27, 23, 59);

    void expectDays(Course course, int days, {required bool upcoming}) {
      for (final now in [midnight, DateTime(2026, 5, 27, 12), lateEvening]) {
        withClock(Clock.fixed(now), () {
          expect(course.daysUntilStartFrom(now), days, reason: '$now');
          expect(course.isUpcoming, upcoming, reason: '$now');
        });
      }
    }

    test('counts calendar days, whatever the time of day', () {
      for (final hour in [0, 9, 23]) {
        Course on(int day) => _course(startDate: DateTime(2026, 5, day, hour));
        expectDays(on(30), 3, upcoming: true);
        expectDays(on(28), 1, upcoming: true);
        expectDays(on(27), 0, upcoming: false);
        expectDays(on(26), -1, upcoming: false);
        expectDays(on(17), -10, upcoming: false);
      }
    });

    test('a completed course is not upcoming', () {
      withClock(Clock.fixed(midnight), () {
        final course = _course(
          startDate: DateTime(2026, 6, 1),
          completionDate: DateTime(2026, 6, 3),
        );
        expect(course.isUpcoming, isFalse);
      });
    });

    test('an undated course is a plan, not an upcoming course', () {
      final course = Course(
        id: 'c1',
        diverId: 'd1',
        name: 'Rescue',
        agency: CertificationAgency.padi.name,
        createdAt: midnight,
        updatedAt: midnight,
      );
      expect(course.isUndated, isTrue);
      expect(course.isInProgress, isTrue);
      expect(course.daysUntilStartFrom(midnight), isNull);
      expect(course.isUpcomingOn(midnight), isFalse);
      expect(course.durationDays, isNull);
      expect(
        course.copyWith(startDate: DateTime(2026, 6, 1)).startDate,
        DateTime(2026, 6, 1),
      );
      expect(course.copyWith(startDate: null).startDate, isNull);
    });

    test('a completed course without dates is not undated', () {
      final course = Course(
        id: 'c1',
        diverId: 'd1',
        name: 'Rescue',
        agency: CertificationAgency.padi.name,
        completionDate: DateTime(2026, 6, 1),
        createdAt: midnight,
        updatedAt: midnight,
      );
      expect(course.isUndated, isFalse);
      expect(course.durationDays, isNull);
    });

    test('counts over a clock change', () {
      withClock(Clock.fixed(DateTime(2026, 3, 28, 12)), () {
        expect(
          _course(
            startDate: DateTime(2026, 3, 30),
          ).daysUntilStartFrom(clock.now()),
          2,
        );
      });
    });
  });

  group('Course.durationDays', () {
    test('is null while in progress (no completion date)', () {
      final c = _course(startDate: DateTime(2026, 5, 27));
      expect(c.durationDays, isNull);
    });

    test('counts a 3-day course inclusively (start, middle, end)', () {
      // The user-reported case: an Open Water course from May 27 through
      // May 29 spans three training days, not two. Plain difference().inDays
      // is exclusive of the start, so this is an off-by-one against the
      // diver's mental model.
      final c = _course(
        startDate: DateTime(2026, 5, 27),
        completionDate: DateTime(2026, 5, 29),
      );
      expect(c.durationDays, 3);
    });

    test('a completion before the start has no duration', () {
      final c = _course(
        startDate: DateTime(2026, 5, 27),
        completionDate: DateTime(2026, 5, 24, 20),
      );
      expect(c.durationDays, isNull);
    });

    test('counts every day over a clock change', () {
      final c = _course(
        startDate: DateTime(2026, 3, 28),
        completionDate: DateTime(2026, 3, 30),
      );
      expect(c.durationDays, 3);
    });

    test('a same-day course is 1 day, not 0', () {
      final c = _course(
        startDate: DateTime(2026, 5, 27),
        completionDate: DateTime(2026, 5, 27),
      );
      expect(c.durationDays, 1);
    });

    test('ignores time-of-day when counting calendar days', () {
      // The edit page seeds _startDate with DateTime.now() (has hh:mm),
      // while showDatePicker returns midnight. So saved courses can mix the
      // two. Duration must count calendar days regardless, not hours.
      final c = _course(
        startDate: DateTime(2026, 5, 27, 14, 0),
        completionDate: DateTime(2026, 5, 29, 9, 0),
      );
      expect(c.durationDays, 3);
    });
  });

  test('Course.empty starts without a date', () {
    expect(Course.empty('d1').startDate, isNull);
  });

  group('Course cost (#5912)', () {
    Course costed() => Course(
      id: 'c1',
      diverId: 'd1',
      name: 'Open Water',
      agency: CertificationAgency.padi.name,
      startDate: DateTime(2026, 3, 3),
      completionDate: DateTime(2026, 3, 6),
      cost: 450.5,
      costCurrency: 'EUR',
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

    test('copyWith keeps the cost', () {
      final c = costed().copyWith(name: 'Rescue');
      expect(c.cost, 450.5);
      expect(c.costCurrency, 'EUR');
    });

    test('copyWith sets a new cost', () {
      final c = costed().copyWith(cost: 99, costCurrency: 'USD');
      expect(c.cost, 99);
      expect(c.costCurrency, 'USD');
    });

    test('clearCompletionDate keeps the cost', () {
      final c = costed().clearCompletionDate();
      expect(c.completionDate, isNull);
      expect(c.cost, 450.5);
      expect(c.costCurrency, 'EUR');
    });

    test('courses differing only in cost are not equal', () {
      expect(costed(), isNot(costed().copyWith(cost: 451)));
      expect(costed(), isNot(costed().copyWith(costCurrency: 'GBP')));
    });
  });
}
