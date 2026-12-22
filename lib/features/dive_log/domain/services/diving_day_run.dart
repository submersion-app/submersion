import 'package:submersion/core/deco/entities/otu_run.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_times.dart';

/// The run of consecutive diving days that ends on [lastDay]'s calendar day.
///
/// Days are calendar days in the wall-clock-as-UTC dive-time frame. A dive
/// marks every day from its entry to its exit, and a day without any dive
/// ends the run. The run reaches back at most [OtuRun.maxDays] days;
/// startedEarlier says whether the day before those also had a dive.
({DateTime start, int days, bool startedEarlier}) divingDayRun({
  required Iterable<DiveTimes> dives,
  required DateTime lastDay,
}) {
  final last = _dayOf(lastDay);
  final marked = <DateTime>{};
  for (final dive in dives) {
    final first = _dayOf(dive.effectiveEntryTime);
    if (first.isAfter(last)) continue;
    final end = lastDayOfDive(dive.effectiveEntryTime, dive.effectiveExitTime);
    for (var d = first; !d.isAfter(end); d = _nextDay(d)) {
      marked.add(d);
    }
  }

  var start = last;
  var days = 1;
  while (days < OtuRun.maxDays && marked.contains(_previousDay(start))) {
    start = _previousDay(start);
    days++;
  }
  final startedEarlier =
      days == OtuRun.maxDays && marked.contains(_previousDay(start));
  return (start: start, days: days, startedEarlier: startedEarlier);
}

/// The calendar day a dive from [entry] to [exit] ends on. One surfacing
/// exactly at midnight ends on the day before.
DateTime lastDayOfDive(DateTime entry, DateTime exit) {
  if (!exit.isAfter(entry)) return _dayOf(entry);
  return _dayOf(exit.subtract(const Duration(microseconds: 1)));
}

DateTime _dayOf(DateTime t) => DateTime.utc(t.year, t.month, t.day);

DateTime _nextDay(DateTime d) => DateTime.utc(d.year, d.month, d.day + 1);

DateTime _previousDay(DateTime d) => DateTime.utc(d.year, d.month, d.day - 1);
