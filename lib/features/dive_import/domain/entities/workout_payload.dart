import 'dart:typed_data';

import 'package:equatable/equatable.dart';

/// One reading of a workout series, [offsetSeconds] after the workout start.
class WorkoutSample extends Equatable {
  const WorkoutSample(this.offsetSeconds, this.value);

  final int offsetSeconds;
  final double value;

  WorkoutSample copyWith({int? offsetSeconds, double? value}) =>
      WorkoutSample(offsetSeconds ?? this.offsetSeconds, value ?? this.value);

  @override
  List<Object?> get props => [offsetSeconds, value];
}

/// A dive as Apple Health stores it: an Underwater Diving workout between two
/// real instants, with its depth (metres), water temperature (degrees
/// Celsius) and heart rate (beats per minute) series.
///
/// Health keeps SI units whatever the diver reads, so nothing here follows
/// the diver's unit settings.
class WorkoutPayload extends Equatable {
  const WorkoutPayload({
    required this.diveId,
    required this.start,
    required this.end,
    required this.syncVersion,
    int? diveVersion,
    this.activeKilocalories,
    this.energyOmitted = false,
    this.depth = const [],
    this.temperature = const [],
    this.heartRate = const [],
  }) : diveVersion = diveVersion ?? syncVersion;

  /// The workout's sync identifier: Health replaces an earlier workout with
  /// the same one rather than adding a second.
  final String diveId;

  /// UTC instants.
  final DateTime start;
  final DateTime end;

  /// The workout's version: the dive's, or higher once its calories were
  /// corrected. A workout saved with a lower version is the one that gets
  /// replaced.
  final int syncVersion;

  /// The dive's own version (see `healthExportRowVersion`), so Health can
  /// tell a later edit of the dive from a correction of its calories.
  final int diveVersion;

  final double? activeKilocalories;

  /// True when the dive has calories Submersion may not share: the workout
  /// is saved without them, and energy already in Health is left alone.
  final bool energyOmitted;
  final List<WorkoutSample> depth;
  final List<WorkoutSample> temperature;
  final List<WorkoutSample> heartRate;

  WorkoutPayload copyWith({
    String? diveId,
    DateTime? start,
    DateTime? end,
    int? syncVersion,
    int? diveVersion,
    double? activeKilocalories,
    bool? energyOmitted,
    List<WorkoutSample>? depth,
    List<WorkoutSample>? temperature,
    List<WorkoutSample>? heartRate,
  }) => WorkoutPayload(
    diveId: diveId ?? this.diveId,
    start: start ?? this.start,
    end: end ?? this.end,
    syncVersion: syncVersion ?? this.syncVersion,
    diveVersion: diveVersion ?? this.diveVersion,
    activeKilocalories: activeKilocalories ?? this.activeKilocalories,
    energyOmitted: energyOmitted ?? this.energyOmitted,
    depth: depth ?? this.depth,
    temperature: temperature ?? this.temperature,
    heartRate: heartRate ?? this.heartRate,
  );

  /// The `saveDive` arguments of the `app.submersion/health_export` channel.
  /// Series travel as typed columns, so a long profile crosses in one
  /// message.
  Map<String, Object> toChannelArguments() => {
    'diveId': diveId,
    'start': start.millisecondsSinceEpoch,
    'end': end.millisecondsSinceEpoch,
    'syncVersion': syncVersion,
    'diveVersion': diveVersion,
    'activeKilocalories': ?activeKilocalories,
    if (energyOmitted) 'energyOmitted': true,
    'depth': _columns(depth),
    'temperature': _columns(temperature),
    'heartRate': _columns(heartRate),
  };

  static Map<String, Object> _columns(List<WorkoutSample> samples) => {
    'offsets': Int32List.fromList([for (final s in samples) s.offsetSeconds]),
    'values': Float64List.fromList([for (final s in samples) s.value]),
  };

  @override
  List<Object?> get props => [
    diveId,
    start,
    end,
    syncVersion,
    diveVersion,
    activeKilocalories,
    energyOmitted,
    depth,
    temperature,
    heartRate,
  ];
}
