import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/trips/domain/entities/trip_course.dart';
import 'package:submersion/features/trips/presentation/helpers/trip_course_day_text.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

/// What a trip says of a course's days (issue #5913).
void main() {
  final l10n = AppLocalizationsEn();
  DateTime mar(int day) => DateTime(2027, 3, day);
  final span = (start: mar(12), end: mar(20));

  TripCourse course({
    List<DateTime> chosen = const [],
    List<DateTime> dived = const [],
  }) => TripCourse(
    course: Course(
      id: 'c',
      diverId: 'ana',
      name: 'Rescue',
      agency: 'padi',
      startDate: mar(1),
      createdAt: mar(1),
      updatedAt: mar(1),
    ),
    chosenDays: chosen.toSet(),
    diveDays: dived.toSet(),
  );

  String? text(TripCourse c, {bool dated = true}) =>
      tripCourseDayText(l10n, c, dated ? span : null, dated: dated);

  test('runs of days read as ranges', () {
    expect(
      text(course(chosen: [mar(13), mar(14), mar(15), mar(17)])),
      'Days 2 to 4, 6',
    );
  });

  test('one day reads as one', () {
    expect(text(course(chosen: [mar(14)])), 'Day 3');
  });

  test('two days next to each other are listed, not a range', () {
    expect(text(course(chosen: [mar(13), mar(14)])), 'Days 2, 3');
  });

  test('dived days count with the chosen', () {
    expect(text(course(chosen: [mar(12)], dived: [mar(14)])), 'Days 1, 3');
  });

  test('none chosen says so', () {
    expect(text(course()), 'No days chosen');
  });

  test('days the trip left behind say so', () {
    expect(
      text(course(chosen: [DateTime(2027, 5, 1)])),
      "Its days are outside the trip's dates",
    );
  });

  test('an undated trip says nothing of days', () {
    expect(text(course(chosen: [mar(14)]), dated: false), isNull);
  });
}
