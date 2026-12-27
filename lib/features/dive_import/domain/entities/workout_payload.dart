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
    this.activeKilocalories,
    this.depth = const [],
    this.temperature = const [],
    this.heartRate = const [],
  });

  /// The workout's sync identifier: Health replaces an earlier workout with
  /// the same one rather than adding a second.
  final String diveId;

  /// UTC instants.
  final DateTime start;
  final DateTime end;

  /// The dive's version (see `healthExportRowVersion`). A workout saved
  /// with a lower version is the one that gets replaced.
  final int syncVersion;

  final double? activeKilocalories;
  final List<WorkoutSample> depth;
  final List<WorkoutSample> temperature;
  final List<WorkoutSample> heartRate;

  WorkoutPayload copyWith({
    String? diveId,
    DateTime? start,
    DateTime? end,
    int? syncVersion,
    double? activeKilocalories,
    List<WorkoutSample>? depth,
    List<WorkoutSample>? temperature,
    List<WorkoutSample>? heartRate,
  }) => WorkoutPayload(
    diveId: diveId ?? this.diveId,
    start: start ?? this.start,
    end: end ?? this.end,
    syncVersion: syncVersion ?? this.syncVersion,
    activeKilocalories: activeKilocalories ?? this.activeKilocalories,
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
    'activeKilocalories': ?activeKilocalories,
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
    activeKilocalories,
    depth,
    temperature,
    heartRate,
  ];
}
