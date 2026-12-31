import 'package:clock/clock.dart';
import 'package:flutter/widgets.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/presentation/course_status_text.dart';
import 'package:submersion/features/courses/presentation/providers/course_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// A course reads as upcoming until its start date (issue #5281).
void main() {
  final today = DateTime(2026, 5, 27, 20);
  final en = lookupAppLocalizations(const Locale('en'));

  Course course(int day, {DateTime? completed}) => Course(
    id: 'k1',
    diverId: 'd1',
    name: 'Rescue',
    agency: 'padi',
    startDate: DateTime(2026, 5, day, 9),
    completionDate: completed,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  (String, String?, String) texts(Course c) {
    final text = CourseStatusText(en, c, today: today);
    return (text.status, text.timing, text.date((_) => 'D'));
  }

  test('before the start', () {
    expect(texts(course(30)), ('Upcoming', 'Starts in 3 days', 'Starts D'));
    expect(texts(course(28)), ('Upcoming', 'Starts tomorrow', 'Starts D'));
  });

  test('on the day and after it', () {
    expect(texts(course(27)), ('In Progress', 'Starts today', 'Started D'));
    expect(texts(course(26)), (
      'In Progress',
      '1 day since start',
      'Started D',
    ));
    expect(texts(course(17)), (
      'In Progress',
      '10 days since start',
      'Started D',
    ));
  });

  test('completed', () {
    expect(texts(course(20, completed: DateTime(2026, 5, 20))), (
      'Completed',
      '1 day',
      'Started D',
    ));
    expect(texts(course(20, completed: DateTime(2026, 5, 22))), (
      'Completed',
      '3 days',
      'Started D',
    ));
    // Marked complete ahead of its start: no duration to show.
    expect(texts(course(30, completed: today)), (
      'Completed',
      null,
      'Started D',
    ));
  });

  test('an undated course has no invented timing', () {
    final c = Course(
      id: 'k1',
      diverId: 'd1',
      name: 'Rescue',
      agency: 'padi',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    final text = CourseStatusText(en, c, today: today);
    expect(text.status, 'Not Dated Yet');
    expect(text.timing, isNull);
    expect(text.date((_) => 'fake date'), 'Dates not set');
  });

  test('a completed course with no start names its completion date', () {
    final c = Course(
      id: 'k1',
      diverId: 'd1',
      name: 'Rescue',
      agency: 'padi',
      completionDate: DateTime(2026, 5, 20),
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    final text = CourseStatusText(en, c, today: today);
    expect(text.status, 'Completed');
    expect(text.date((d) => 'day ${d.day}'), 'Completion Date: day 20');
  });

  test('reads the day it is given, not the clock', () {
    final late = withClock(
      Clock.fixed(DateTime(2026, 5, 28, 8)),
      () => CourseStatusText(en, course(28), today: today),
    );
    expect(
      (late.isUpcoming, late.status, late.timing, late.date((_) => 'D')),
      (true, 'Upcoming', 'Starts tomorrow', 'Starts D'),
    );
  });

  test('courseTodayProvider moves on at midnight', () {
    fakeAsync((async) {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final days = <int>[];
      container.listen(
        courseTodayProvider,
        (_, day) => days.add(day.day),
        fireImmediately: true,
      );

      async.elapse(const Duration(minutes: 30));
      expect(days, [27]);

      async.elapse(const Duration(hours: 1));
      async.flushMicrotasks();
      expect(days, [27, 28]);
    }, initialTime: DateTime(2026, 5, 27, 23, 15));
  });

  test('no language shows a negative number', () {
    for (final locale in AppLocalizations.supportedLocales) {
      final l10n = lookupAppLocalizations(locale);
      withClock(Clock.fixed(today), () {
        for (var day = 1; day <= 31; day++) {
          for (final c in [course(day), course(day, completed: today)]) {
            expect(
              CourseStatusText(l10n, c, today: today).timing ?? '',
              isNot(contains('-')),
              reason: '$locale, day $day, completed: ${c.isCompleted}',
            );
          }
        }
      });
    }
  });
}
