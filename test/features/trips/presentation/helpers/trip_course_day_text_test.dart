import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/trips/presentation/helpers/trip_course_day_text.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

/// What a trip says of a course's days (issue #5913).
void main() {
  final l10n = AppLocalizationsEn();
  DateTime mar(int day) => DateTime(2027, 3, day);
  final span = (start: mar(12), end: mar(20));

  Set<DateTime> on(List<int> days) => {for (final d in days) mar(d)};

  String? text(Set<DateTime> days, {bool dated = true}) =>
      tripCourseDayText(l10n, days, dated ? span : null, dated: dated);

  test('runs of days read as ranges', () {
    expect(text(on([13, 14, 15, 17])), 'Days 2 to 4, 6');
  });

  test('one day reads as one', () {
    expect(text(on([14])), 'Day 3');
  });

  test('two days next to each other are listed, not a range', () {
    expect(text(on([13, 14])), 'Days 2, 3');
  });

  test('none chosen says so', () {
    expect(text(const {}), 'No days chosen');
  });

  test('days the trip left behind say so', () {
    expect(
      text({DateTime(2027, 5, 1)}),
      "Its days are outside the trip's dates",
    );
  });

  test('an undated trip says nothing of days', () {
    expect(text(on([14]), dated: false), isNull);
  });
}
