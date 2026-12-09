import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/data/immich/immich_api.dart';
import 'package:submersion/features/media/domain/services/dive_media_clock.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';

/// The dive from entry to exit, widened by the buffers and moved onto the
/// camera's clock by the dive's media time shift.
ImmichWindow immichDiveWindow(
  Dive dive, {
  required int minutesBefore,
  required int minutesAfter,
}) {
  final entry = dive.entryTime ?? dive.dateTime;
  final exit =
      dive.exitTime ??
      entry.add(dive.effectiveRuntime ?? const Duration(minutes: 60));
  return (
    start: DiveMediaClock.onCameraClock(
      dive,
      entry.subtract(Duration(minutes: minutesBefore)),
    ),
    end: DiveMediaClock.onCameraClock(
      dive,
      exit.add(Duration(minutes: minutesAfter)),
    ),
  );
}

/// The trip's days, from the first day's start to the last day's end.
ImmichWindow immichTripWindow(Trip trip) {
  final first = trip.startDate;
  final last = trip.endDate;
  return (
    start: DateTime.utc(first.year, first.month, first.day),
    end: DateTime.utc(
      last.year,
      last.month,
      last.day,
    ).add(const Duration(days: 1)).subtract(const Duration(milliseconds: 1)),
  );
}
