import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';

/// One headed group of the trip gallery: a dive's photos, or a run of the
/// photos on the trip itself (issue #1746) between two dives on one day.
sealed class TripGalleryGroup {
  const TripGalleryGroup(this.items);

  /// In chronological order; never empty.
  final List<MediaItem> items;

  /// Stable across rebuilds, so a collapsed group stays collapsed.
  String get key;
}

/// A dive's photos.
final class DiveGalleryGroup extends TripGalleryGroup {
  const DiveGalleryGroup(this.dive, super.items);

  final Dive dive;

  @override
  String get key => 'dive:${dive.id}';
}

/// A run of the trip's own photos on [day] (midnight UTC of the wall-clock
/// date). Keyed by its day and its first photo, so two runs on one day
/// (before the first dive, after the last) keep distinct keys, and a run
/// that appears ahead of another leaves that one its key.
final class TripDayGalleryGroup extends TripGalleryGroup {
  const TripDayGalleryGroup(this.day, super.items);

  final DateTime day;

  @override
  String get key {
    String two(int n) => n.toString().padLeft(2, '0');
    return 'day:${day.year}-${two(day.month)}-${two(day.day)}:'
        '${items.first.id}';
  }
}
