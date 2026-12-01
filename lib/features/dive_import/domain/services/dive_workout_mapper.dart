import 'package:submersion/core/util/site_time_zone.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/dive_import/domain/entities/workout_payload.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

/// Reads a wall-clock-UTC value as an instant in this device's zone.
DateTime deviceZoneInstant(DateTime wallClockUtc) =>
    fromWallClockUtc(wallClockUtc).toUtc();

/// Turns a dive into the workout Apple Health stores for it (issue #2931),
/// or null for a dive that must not be saved there.
///
/// Dives keep the wall clock the diver saw, flagged UTC; Health needs real
/// instants. The zone comes from the dive's entry position, else its site,
/// else this device's current zone.
class DiveWorkoutMapper {
  const DiveWorkoutMapper({this.deviceInstant = deviceZoneInstant});

  /// The instant for a wall clock when the dive has no position.
  final DateTime Function(DateTime wallClockUtc) deviceInstant;

  /// [syncVersion] is when the dive last changed, in epoch milliseconds.
  /// [recordedByAppleWatch] is true when the diver's Apple Watch is one of
  /// the dive's sources: the watch's own workout is in Health already.
  WorkoutPayload? map(
    Dive dive, {
    required int syncVersion,
    bool recordedByAppleWatch = false,
  }) {
    if (!isExportable(dive, recordedByAppleWatch: recordedByAppleWatch)) {
      return null;
    }

    final toInstant = _instantReader(dive.entryLocation ?? dive.site?.location);
    final start = toInstant(dive.effectiveEntryTime);
    final end = _end(dive, start, toInstant);
    if (end == null) return null;

    final length = end.difference(start).inSeconds;
    final depth = <WorkoutSample>[];
    final temperature = <WorkoutSample>[];
    final heartRate = <WorkoutSample>[];
    final seen = <int>{};
    for (final point in dive.profile) {
      final at = point.timestamp;
      if (at < 0 || at > length || !seen.add(at)) continue;
      if (point.depth >= 0) depth.add(WorkoutSample(at, point.depth));
      final celsius = point.temperature;
      if (celsius != null) temperature.add(WorkoutSample(at, celsius));
      final bpm = point.heartRate;
      if (bpm != null && bpm > 0) {
        heartRate.add(WorkoutSample(at, bpm.toDouble()));
      }
    }

    return WorkoutPayload(
      diveId: dive.id,
      start: start,
      end: end,
      syncVersion: syncVersion,
      depth: depth,
      temperature: temperature,
      heartRate: heartRate,
    );
  }

  /// Whether [dive] is one Health should hold: a dive that took place, that
  /// did not come from Health, and that is not waiting for its readings.
  static bool isExportable(Dive dive, {bool recordedByAppleWatch = false}) =>
      !dive.isPlanned &&
      !dive.isDraft &&
      dive.importSource != 'appleWatch' &&
      !recordedByAppleWatch;

  DateTime Function(DateTime) _instantReader(GeoPoint? at) {
    if (at == null) return deviceInstant;
    return (wallClock) =>
        SiteTimeZone.instantFromWallClock(wallClock, at.latitude, at.longitude);
  }

  /// The exit when it reads after the entry, else the start plus the dive's
  /// length. An exit can read before the entry when the clocks fell back
  /// during the dive; the length is the honest figure then.
  DateTime? _end(
    Dive dive,
    DateTime start,
    DateTime Function(DateTime) toInstant,
  ) {
    final exit = dive.exitTime;
    if (exit != null) {
      final end = toInstant(exit);
      if (end.isAfter(start)) return end;
    }
    final length = dive.effectiveRuntime;
    if (length == null || length <= Duration.zero) return null;
    return start.add(length);
  }
}
