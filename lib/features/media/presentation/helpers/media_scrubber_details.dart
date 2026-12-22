import 'package:flutter/painting.dart';
import 'package:submersion/features/media/domain/entities/media_scrubber_entry.dart';
import 'package:submersion/shared/widgets/list_scrubber/scrubber_marker.dart';

/// The slots of favourite photos, in slot order, ticked on the track as the
/// Dives scrubber ticks favourite dives (issue #5449).
List<int> mediaScrubberFavoriteSlots(List<MediaScrubberEntry> entries) => [
  for (var i = 0; i < entries.length; i++)
    if (entries[i].isFavorite) i,
];

/// A stripe per run of consecutive photos from one dive, in [color], as the
/// Dives scrubber stripes a trip's dives.
List<ScrubberSegment> mediaScrubberDiveRuns(
  List<MediaScrubberEntry> entries,
  Color color,
) => [
  for (final run in _runs(entries, (e) => e.diveId))
    ScrubberSegment(
      firstSlot: run.firstSlot,
      lastSlot: run.lastSlot,
      color: color,
    ),
];

/// The photos per calendar month, one bar per run of slots in one month.
List<ScrubberDensityBin> mediaScrubberMonthBins(
  List<MediaScrubberEntry> entries,
) => [
  for (final run in _runs(
    entries,
    (e) => e.takenAt.year * 12 + e.takenAt.month - 1,
  ))
    ScrubberDensityBin(
      firstSlot: run.firstSlot,
      lastSlot: run.lastSlot,
      count: run.lastSlot - run.firstSlot + 1,
    ),
];

/// The runs of consecutive entries with the same non-null key.
List<({int firstSlot, int lastSlot})> _runs<K extends Object>(
  List<MediaScrubberEntry> entries,
  K? Function(MediaScrubberEntry) keyOf,
) {
  final runs = <({int firstSlot, int lastSlot})>[];
  K? key;
  var start = 0;
  for (var i = 0; i <= entries.length; i++) {
    final next = i < entries.length ? keyOf(entries[i]) : null;
    if (i < entries.length && next == key && key != null) continue;
    if (key != null) runs.add((firstSlot: start, lastSlot: i - 1));
    key = next;
    start = i;
  }
  return runs;
}
