import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/data/immich/immich_api.dart';
import 'package:submersion/features/media/domain/services/dive_media_clock.dart';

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
