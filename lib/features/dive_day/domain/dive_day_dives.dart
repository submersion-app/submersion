import 'package:submersion/features/dive_log/domain/entities/dive.dart';

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// When [dive] came out of the water, or null when that is not known: its
/// exit time, else its entry plus how long it took.
///
/// A dive logged by hand usually carries a runtime and no exit time, and is
/// out of the water all the same. A draft with no exit is still in it: its
/// only window is its two taps, so a runtime left by the plan it adopted
/// says nothing ([Dive.effectiveRuntime]).
DateTime? surfacedAt(Dive dive) {
  final exit = dive.exitTime;
  if (exit != null) return exit;
  final took = dive.effectiveRuntime;
  return took == null ? null : dive.effectiveEntryTime.add(took);
}

/// The dives of [today]'s dive day (issue #6052), oldest entry first: every
/// dive of [dives] that went in or came out on [today]'s calendar date,
/// drafts and logged dives alike. A plan not yet dived is not one of them.
///
/// Counting when it came out ([surfacedAt]) keeps a dive that crossed
/// midnight, or one left open from the day before and surfaced today, on
/// the day it ended. [today] and the dive times are wall clock flagged UTC,
/// compared as they are.
List<Dive> diveDayDives(Iterable<Dive> dives, {required DateTime today}) {
  bool cameOutToday(Dive dive) {
    final out = surfacedAt(dive);
    return out != null && _sameDay(out, today);
  }

  final day = [
    for (final dive in dives)
      if (!dive.isPlanned &&
          (_sameDay(dive.effectiveEntryTime, today) || cameOutToday(dive)))
        dive,
  ];
  day.sort((a, b) => a.effectiveEntryTime.compareTo(b.effectiveEntryTime));
  return day;
}

/// The dive of [dayDives] that came out of the water last ([surfacedAt]),
/// or null when none has surfaced.
Dive? lastSurfaced(List<Dive> dayDives) {
  Dive? last;
  DateTime? lastOut;
  for (final dive in dayDives) {
    final out = surfacedAt(dive);
    if (out == null) continue;
    if (lastOut == null || out.isAfter(lastOut)) {
      last = dive;
      lastOut = out;
    }
  }
  return last;
}

/// A dive day in three numbers, for the page once the day has dives.
class DiveDaySummary {
  const DiveDaySummary({
    required this.dives,
    required this.withPosition,
    required this.awaitingDownload,
  });

  factory DiveDaySummary.of(List<Dive> dayDives) => DiveDaySummary(
    dives: dayDives.length,
    withPosition: dayDives.where((d) => d.entryLocation != null).length,
    awaitingDownload: dayDives.where((d) => d.isDraft).length,
  );

  final int dives;

  /// How many have the position they went in at.
  final int withPosition;

  /// How many are still drafts: marked at the site, waiting for the dive
  /// computer's readings.
  final int awaitingDownload;
}
