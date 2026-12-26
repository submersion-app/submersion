import 'package:submersion/core/deco/ascent/loop_ascent_gas.dart';
import 'package:submersion/core/deco/entities/breathing_config.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/core/deco/entities/setpoint_stage.dart';

/// The closed-circuit loop expressed as a depth-dependent ascent gas: the
/// constant-ppO2 inspired pressures of [ClosedCircuit], at the setpoint in
/// force at each depth (see [LoopAscentGas]).
class CcrLoopAscentGas extends LoopAscentGas {
  CcrLoopAscentGas({
    required this.environment,
    required this.setpointLow,
    required this.setpointHigh,
    required this.switchDepth,
    required this.diluentFO2,
    this.diluentFHe = 0.0,
    List<SetpointStage> ascentStages = const [],
  }) : ascentStages = SetpointStage.normalize(ascentStages);

  @override
  final DiveEnvironment environment;
  final double setpointLow;
  final double setpointHigh;

  /// Deeper than this the loop runs [setpointHigh]; at or above it,
  /// [setpointLow].
  final double switchDepth;
  final double diluentFO2;
  final double diluentFHe;

  /// The setpoints the diver raises to on the way up (#5923), deepest first.
  /// From the first stage's depth up they win over [switchDepth].
  final List<SetpointStage> ascentStages;

  /// Whether travel between the two depths passes [switchDepth] rather than
  /// only reaching it, with slack for float noise in an interpolated depth.
  static bool crossesSwitch(
    double switchDepth, {
    required double deeperDepth,
    required double shallowerDepth,
  }) => switchDepth > shallowerDepth + 1e-9 && switchDepth < deeperDepth - 1e-9;

  /// Setpoint in force at [depthMeters].
  double setpointAt(double depthMeters) =>
      SetpointStage.inForceAt(ascentStages, depthMeters) ??
      (depthMeters > switchDepth ? setpointHigh : setpointLow);

  @override
  double get supplyFO2 => diluentFO2;

  @override
  double get supplyFHe => diluentFHe;

  /// A stage below what the diluent alone gives is breathed as the diluent,
  /// which is what the plan warns of there.
  @override
  BreathingConfig breathingAt(double depthMeters) => ClosedCircuit(
    setpoint: setpointAt(depthMeters),
    diluentFO2: diluentFO2,
    diluentFHe: diluentFHe,
    atLeastDiluent: SetpointStage.inForceAt(ascentStages, depthMeters) != null,
  );

  @override
  List<double> switchDepthsBetween(double deeperDepth, double shallowerDepth) {
    // A setpoint change is a gas change: split ascent legs at the switch
    // and at every stage that changes the setpoint. From the first stage up
    // the stages decide, so a switch there changes nothing, and neither does
    // one between two equal setpoints.
    bool crossed(double depth) => crossesSwitch(
      depth,
      deeperDepth: deeperDepth,
      shallowerDepth: shallowerDepth,
    );
    final firstStage = ascentStages.isEmpty
        ? null
        : ascentStages.first.depthMeters;
    return [
      if (setpointLow != setpointHigh &&
          (firstStage == null || switchDepth > firstStage) &&
          crossed(switchDepth))
        switchDepth,
      for (final stage in ascentStages)
        // A leg leaving from the stage's own depth is on it already.
        if (stage.depthMeters + SetpointStage.depthSlackMeters < deeperDepth &&
            crossed(stage.depthMeters) &&
            setpointAt(stage.depthMeters + _justDeeper) != stage.setpointBar)
          stage.depthMeters,
    ];
  }

  /// How far below a stage to read the setpoint it takes over from: past the
  /// slack within which the stage itself is still in force.
  static const double _justDeeper = 2 * SetpointStage.depthSlackMeters;
}
