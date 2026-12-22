import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';
import 'package:submersion/features/trips/domain/entities/trip_gallery_group.dart';
import 'package:submersion/features/trips/domain/entities/trip_media_preview.dart';

/// The trip gallery's groups in time order (issue #1746): each dive with
/// photos, and between them the runs of the photos on the trip itself.
///
/// A run of trip photos ends where a dive starts between two of them, and at
/// midnight, so each run sits between the dives it falls between and under
/// one day. Times compare by wall clock: a dive's time and a photo's capture
/// time are both the local time they were logged at.
List<TripGalleryGroup> buildTripGalleryGroups({
  required List<Dive> dives,
  required List<MediaItem> items,
}) {
  final byDive = <String, List<MediaItem>>{};
  final tripRows = <MediaItem>[];
  final tripDiveIds = {for (final dive in dives) dive.id};
  for (final item in items) {
    // Under the first of its dives that is the trip's: a photo can be on a
    // dive off the trip as well (issue #5272).
    final diveIds = item.owners.idsOf(MediaOwnerKind.dive);
    if (diveIds.isEmpty) {
      tripRows.add(item);
    } else {
      final diveId = diveIds.firstWhere(
        tripDiveIds.contains,
        orElse: () => diveIds.first,
      );
      (byDive[diveId] ??= []).add(item);
    }
  }

  final anchored = <(DateTime, TripGalleryGroup)>[];
  for (final dive in dives) {
    final media = byDive[dive.id];
    if (media == null || media.isEmpty) continue;
    final sorted = [...media]..sort(compareMediaChronologically);
    // At its entry, or at its first photo when that is earlier (one in the
    // pre-dive buffer), so no trip photo taken after it is drawn above it.
    final entry = _wall(dive.effectiveEntryTime);
    final first = _wall(sorted.first.takenAt);
    anchored.add((
      first.isBefore(entry) ? first : entry,
      DiveGalleryGroup(dive, sorted),
    ));
  }

  final starts = [for (final dive in dives) _wall(dive.effectiveEntryTime)];
  tripRows.sort(compareMediaChronologically);
  var run = <MediaItem>[];
  void close() {
    if (run.isEmpty) return;
    anchored.add((
      _wall(run.first.takenAt),
      TripDayGalleryGroup(tripMediaDay(run.first), run),
    ));
    run = [];
  }

  for (final item in tripRows) {
    if (run.isNotEmpty) {
      final previous = _wall(run.last.takenAt);
      final current = _wall(item.takenAt);
      final newDay = tripMediaDay(run.last) != tripMediaDay(item);
      // A dive starting at the earlier photo's very instant still falls
      // between them; two photos at one instant never split.
      final diveBetween =
          previous.isBefore(current) &&
          starts.any((s) => !s.isBefore(previous) && !s.isAfter(current));
      if (newDay || diveBetween) close();
    }
    run.add(item);
  }
  close();

  anchored.sort((a, b) {
    final byTime = a.$1.compareTo(b.$1);
    return byTime != 0 ? byTime : a.$2.key.compareTo(b.$2.key);
  });
  return [for (final (_, group) in anchored) group];
}

/// [time]'s wall-clock fields as a UTC instant, so a local-flagged dive time
/// and a UTC-flagged capture time compare by the clock they show.
DateTime _wall(DateTime time) => DateTime.utc(
  time.year,
  time.month,
  time.day,
  time.hour,
  time.minute,
  time.second,
  time.millisecond,
);
