import 'dart:convert';

import 'package:equatable/equatable.dart';

/// One step of a CCR ascent that raises the setpoint as the diver comes up
/// (issue #5923): from [depthMeters] up, the loop runs [setpointBar] until a
/// shallower stage takes over.
class SetpointStage extends Equatable {
  const SetpointStage({required this.depthMeters, required this.setpointBar});

  final double depthMeters;
  final double setpointBar;

  SetpointStage copyWith({double? depthMeters, double? setpointBar}) =>
      SetpointStage(
        depthMeters: depthMeters ?? this.depthMeters,
        setpointBar: setpointBar ?? this.setpointBar,
      );

  /// [stages] as the engine reads them: deepest first, without a stage that
  /// could never apply (a depth or setpoint that is not a positive number),
  /// and with one stage per depth, the later one entered.
  static List<SetpointStage> normalize(Iterable<SetpointStage> stages) {
    final byDepth = <double, SetpointStage>{};
    for (final stage in stages) {
      if (!stage._applies) continue;
      byDepth.remove(stage.depthMillimeters);
      byDepth[stage.depthMillimeters] = stage;
    }
    return List.unmodifiable(
      byDepth.values.toList()
        ..sort((a, b) => b.depthMeters.compareTo(a.depthMeters)),
    );
  }

  /// [depthMeters] on the millimeter grid the Settings store: two stages
  /// with the same one are at the same depth, though a depth typed in feet
  /// and the same one read back from Settings differ by a fraction of it.
  double get depthMillimeters => (depthMeters * 1000).roundToDouble();

  /// Whether a loop could run this stage at all.
  bool get _applies => _positive(depthMeters) && _positive(setpointBar);

  static bool _positive(double v) => v.isFinite && v > 0;

  /// The setpoint [stages] (normalized, deepest first) put in force at
  /// [depthMeters]: the shallowest stage at or below that depth, or null
  /// deeper than every stage.
  static double? inForceAt(List<SetpointStage> stages, double depthMeters) {
    double? setpoint;
    for (final stage in stages) {
      if (stage.depthMeters + depthSlackMeters < depthMeters) break;
      setpoint = stage.setpointBar;
    }
    return setpoint;
  }

  /// How much deeper than a stage a depth still counts as its own. Settings
  /// store a stage's depth to the millimeter while a plan holds its stops
  /// exactly, so a 33 ft stage (10.058 m) sits just above a 33 ft stop
  /// (10.0584 m). Also covers float noise in an interpolated depth.
  static const double depthSlackMeters = 1e-3;

  Map<String, Object?> toJson() => {
    'depthM': depthMeters,
    'setpointBar': setpointBar,
  };

  /// A stage from one decoded JSON entry, or null when it is not one: both
  /// values have to be positive numbers. JSON's 1e999 decodes as infinity,
  /// which could not be written back.
  static SetpointStage? fromJsonValue(Object? value) {
    if (value is! Map) return null;
    final depth = value['depthM'];
    final setpoint = value['setpointBar'];
    if (depth is! num || setpoint is! num) return null;
    final stage = SetpointStage(
      depthMeters: depth.toDouble(),
      setpointBar: setpoint.toDouble(),
    );
    return stage._applies ? stage : null;
  }

  /// Stages from a decoded JSON list, skipping entries that are not stages;
  /// null when [value] is not a list.
  static List<SetpointStage>? listFromJsonValue(Object? value) {
    if (value is! List) return null;
    return [for (final entry in value) ?fromJsonValue(entry)];
  }

  static String listToJson(List<SetpointStage> stages) =>
      jsonEncode([for (final stage in stages) stage.toJson()]);

  /// Stages from stored JSON text; null for null or text that is not a list.
  static List<SetpointStage>? listFromJson(String? text) {
    if (text == null) return null;
    try {
      return listFromJsonValue(jsonDecode(text));
    } on FormatException {
      return null;
    }
  }

  @override
  List<Object?> get props => [depthMeters, setpointBar];
}
