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

  /// [syncVersion] is the dive's version, which Health compares to keep the
  /// latest workout.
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

    final toInstant = instantReader(dive.entryLocation ?? dive.site?.location);
    final start = toInstant(dive.effectiveEntryTime);
    final end = _end(dive, start, toInstant);
    if (end == null) return null;

    final length = end.difference(start).inSeconds;
    final depth = <WorkoutSample>[];
    final temperature = <WorkoutSample>[];
    final heartRate = <WorkoutSample>[];
    // One reading per second in each series, each kept apart: points that
    // share a second can carry different readings (a merged profile keeps
    // them), so a later point's temperature or heart rate still counts when
    // an earlier one already gave that second's depth.
    final seenDepth = <int>{};
    final seenTemperature = <int>{};
    final seenHeartRate = <int>{};
    for (final point in dive.profile) {
      final at = point.timestamp;
      if (at < 0 || at > length) continue;
      if (point.depth >= 0 && seenDepth.add(at)) {
        depth.add(WorkoutSample(at, point.depth));
      }
      final celsius = point.temperature;
      if (celsius != null && seenTemperature.add(at)) {
        temperature.add(WorkoutSample(at, celsius));
      }
      final bpm = point.heartRate;
      if (bpm != null && bpm > 0 && seenHeartRate.add(at)) {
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

  /// Shared by workout export and historical weight selection.
  DateTime Function(DateTime) instantReader(GeoPoint? at) {
    if (at == null) return deviceInstant;
    return (wallClock) =>
        SiteTimeZone.instantFromWallClock(wallClock, at.latitude, at.longitude);
  }

  /// How far an exit wall clock may sit from the start plus the measured
  /// runtime and still be taken as the end.
  static const exitTolerance = Duration(minutes: 2);

  /// The start plus the dive's measured runtime, or the exit when it agrees
  /// with that within [exitTolerance]. Without a measured runtime, the exit
  /// when it reads after the entry, else the start plus the dive's estimated
  /// length.
  ///
  /// The runtime comes first because an exit wall clock can be ambiguous:
  /// when the clocks fall back during the dive, an exit in the repeated hour
  /// resolves to its first occurrence, which reads too early and can even
  /// read before the entry.
  DateTime? _end(
    Dive dive,
    DateTime start,
    DateTime Function(DateTime) toInstant,
  ) {
    final measured = _measuredEnd(dive, start, toInstant);
    if (measured != null) return measured;
    final length = dive.effectiveRuntime;
    if (length == null || length <= Duration.zero) return null;
    return start.add(length);
  }

  /// How long [dive]'s workout lasts, when that was measured. Null when the
  /// length is only an estimate, such as a table dive's bottom time.
  ///
  /// Calories are worked out over this, not `Dive.measuredRuntime`: that
  /// trusts the exit wall clock before the profile, so the two can differ.
  Duration? measuredLength(Dive dive) {
    if (dive.isDraft) return null;
    final toInstant = instantReader(dive.entryLocation ?? dive.site?.location);
    final start = toInstant(dive.effectiveEntryTime);
    return _measuredEnd(dive, start, toInstant)?.difference(start);
  }

  /// [_end] from a reading: the runtime, the profile or the exit.
  DateTime? _measuredEnd(
    Dive dive,
    DateTime start,
    DateTime Function(DateTime) toInstant,
  ) {
    final exitTime = dive.exitTime;
    final exit = exitTime == null ? null : toInstant(exitTime);
    final runtime = _measuredRuntime(dive);
    if (runtime != null && runtime > Duration.zero) {
      final end = start.add(runtime);
      if (exit != null && exit.difference(end).abs() <= exitTolerance) {
        return exit;
      }
      return end;
    }
    return exit != null && exit.isAfter(start) ? exit : null;
  }

  /// The runtime the dive measured, independent of its exit wall clock: the
  /// recorded runtime, else the profile's length.
  static Duration? _measuredRuntime(Dive dive) =>
      dive.runtime ?? dive.calculateRuntimeFromProfile() ?? dive.profileSpan;
}
