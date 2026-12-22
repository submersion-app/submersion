import 'dart:math' as math;

/// The longest stretch between two readings that [holdShortReadingGaps]
/// always bridges, in seconds.
const int minBrokenReadingGapSeconds = 60;

/// [readings] (one per sample, null where the computer logged none) with
/// each short stretch of blanks holding the reading before it (#5299).
///
/// Many computers log NDL or TTS only every few samples, and the FIT and
/// MacDive importers keep them only where a record has them. A blank there
/// is the computer between two readings, not the computer going quiet, so
/// the line must not break at every one. A stretch of blanks stays blank
/// only when the readings either side of it are more than
/// [minBrokenReadingGapSeconds] apart, or more than three of the computer's
/// usual reading intervals for one that reads less often than that.
///
/// Samples before the first reading stay blank. Samples after the last one
/// hold it for the same span, then go blank. [timestamps] are the samples'
/// times in seconds, parallel to [readings].
List<T?> holdShortReadingGaps<T extends num>(
  List<T?> readings,
  List<int> timestamps,
) {
  final n = math.min(readings.length, timestamps.length);
  final present = [
    for (var i = 0; i < n; i++)
      if (readings[i] != null) i,
  ];
  if (present.isEmpty) return readings;

  final intervals = [
    for (var k = 1; k < present.length; k++)
      timestamps[present[k]] - timestamps[present[k - 1]],
  ]..sort();
  final usualInterval = intervals.isEmpty
      ? 0
      : intervals[intervals.length ~/ 2];
  final maxHeld = math.max(minBrokenReadingGapSeconds, 3 * usualInterval);

  // Index of the reading each sample holds, or -1 where it stays blank.
  final source = List<int>.filled(readings.length, -1);
  for (var k = 0; k < present.length; k++) {
    final from = present[k];
    source[from] = from;
    final next = k + 1 < present.length ? present[k + 1] : null;
    if (next != null && timestamps[next] - timestamps[from] > maxHeld) {
      continue;
    }
    for (var i = from + 1; i < (next ?? n); i++) {
      if (next == null && timestamps[i] - timestamps[from] > maxHeld) break;
      source[i] = from;
    }
  }
  return List<T?>.unmodifiable([
    for (var i = 0; i < readings.length; i++)
      source[i] >= 0 ? readings[source[i]] : null,
  ]);
}
