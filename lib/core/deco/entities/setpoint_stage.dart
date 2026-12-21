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
      if (!_positive(stage.depthMeters) || !_positive(stage.setpointBar)) {
        continue;
      }
      byDepth.remove(stage.depthMeters);
      byDepth[stage.depthMeters] = stage;
    }
    return List.unmodifiable(
      byDepth.values.toList()
        ..sort((a, b) => b.depthMeters.compareTo(a.depthMeters)),
    );
  }

  static bool _positive(double v) => v.isFinite && v > 0;

  /// The setpoint [stages] (normalized, deepest first) put in force at
  /// [depthMeters]: the shallowest stage at or below that depth, or null
  /// deeper than every stage.
  static double? inForceAt(List<SetpointStage> stages, double depthMeters) {
    double? setpoint;
    for (final stage in stages) {
      if (stage.depthMeters + _depthSlack < depthMeters) break;
      setpoint = stage.setpointBar;
    }
    return setpoint;
  }

  /// Float slack for a depth interpolated onto a stage's own depth.
  static const double _depthSlack = 1e-9;

  Map<String, Object?> toJson() => {
    'depthM': depthMeters,
    'setpointBar': setpointBar,
  };

  /// A stage from one decoded JSON entry, or null when it is not one.
  static SetpointStage? fromJsonValue(Object? value) {
    if (value is! Map) return null;
    final depth = value['depthM'];
    final setpoint = value['setpointBar'];
    if (depth is! num || setpoint is! num) return null;
    return SetpointStage(
      depthMeters: depth.toDouble(),
      setpointBar: setpoint.toDouble(),
    );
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
