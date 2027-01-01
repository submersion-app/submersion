import 'package:submersion/core/opening_hours/opening_hours.dart';

/// The days that cannot be saved, as (schedule index, weekday): a range
/// that does not close after it opens, or ranges that overlap. Ranges that
/// touch (12:00 to 13:00, then 13:00 on) are fine.
Set<(int, int)> invalidOpeningDays(OpeningHours hours) {
  final invalid = <(int, int)>{};
  for (var i = 0; i < hours.schedules.length; i++) {
    final schedule = hours.schedules[i];
    for (var d = DateTime.monday; d <= DateTime.sunday; d++) {
      final ranges = schedule.dayHours(d).ranges;
      var lastClose = -1;
      for (final range in ranges) {
        if (!range.isValid || range.opensAt < lastClose) {
          invalid.add((i, d));
          break;
        }
        lastClose = range.closesAt;
      }
    }
  }
  return invalid;
}
