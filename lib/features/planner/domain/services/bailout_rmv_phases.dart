import 'package:submersion/core/deco/entities/deco_status.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/core/deco/schedule_policy.dart';

/// The breathing rates of an open-circuit bailout over time since the loop
/// failed (issue #5628): the hypercapnia RMV for the hypercapnia duration,
/// the stressed RMV until the end of the first decompression stop, then the
/// deco RMV to the surface. The end of the first stop is the "point of
/// safety" the UK HSE guidance plans the elevated rate to.
class BailoutRmvPhases {
  /// Hypercapnia-phase RMV, surface liters per minute. Equal to
  /// [stressedAmv] when the phase is off.
  final double hypercapniaAmv;

  /// Seconds after loop failure the hypercapnia phase lasts; 0 when off.
  final int hypercapniaSeconds;

  /// Stressed RMV, surface liters per minute.
  final double stressedAmv;

  /// Deco RMV, surface liters per minute, from the end of the first deco
  /// stop.
  final double decoAmv;

  /// Seconds after loop failure the first decompression stop ends at, where
  /// the stressed RMV gives way to [decoAmv]. Null when the ascent owes no
  /// stop: the stressed RMV then runs to the surface.
  final int? stressedUntilSeconds;

  const BailoutRmvPhases({
    required this.hypercapniaAmv,
    required this.hypercapniaSeconds,
    required this.stressedAmv,
    required this.decoAmv,
    this.stressedUntilSeconds,
  });

  /// The rate in effect [seconds] after loop failure. The hypercapnia phase
  /// wins wherever it lasts, even past the first stop.
  double rateAt(double seconds) {
    if (seconds < hypercapniaSeconds) return hypercapniaAmv;
    final until = stressedUntilSeconds;
    if (until == null || seconds < until) return stressedAmv;
    return decoAmv;
  }

  /// These phases with [stressedUntilSeconds] set from an ascent that starts
  /// [holdSeconds] after loop failure at [fromDepth] and holds [stops]: the
  /// end of the first stop that owes decompression. A stop held only to
  /// switch gas (issue #4160) owes none and is passed over.
  BailoutRmvPhases withFirstDecoStopEnd(
    List<DecoStop> stops, {
    required double fromDepth,
    required int holdSeconds,
    required SchedulePolicy policy,
  }) {
    var seconds = holdSeconds;
    var depth = fromDepth;
    var phase = AscentPhase.toFirstStop;
    int? until;
    for (final stop in stops) {
      seconds += policy.ascentSeconds(
        fromDepth: depth,
        toDepth: stop.depthMeters,
        phase: phase,
      );
      seconds += stop.durationSeconds;
      if (!stop.isGasSwitchOnly) {
        until = seconds;
        break;
      }
      depth = stop.depthMeters;
      phase = phase.afterStop(gasSwitchOnly: stop.isGasSwitchOnly);
    }
    return BailoutRmvPhases(
      hypercapniaAmv: hypercapniaAmv,
      hypercapniaSeconds: hypercapniaSeconds,
      stressedAmv: stressedAmv,
      decoAmv: decoAmv,
      stressedUntilSeconds: until,
    );
  }

  /// The seconds after loop failure where the rate may change, in order.
  List<double> get _boundaries => [
    hypercapniaSeconds.toDouble(),
    if (stressedUntilSeconds != null) stressedUntilSeconds!.toDouble(),
  ]..sort();
}

/// Surface liters for a span of [durationSeconds] starting
/// [startSecondsSinceBailout] after loop failure, split wherever [phases]
/// changes rate (issue #3743, #5628). The span runs linearly from
/// [fromDepth] to [toDepth] (equal for a stop or hold), so each portion is
/// charged at its OWN mean depth: on a travel leg the earlier portion is the
/// deeper one, and charging it at the whole leg's midpoint would undercount
/// the bailout gas.
double bailoutSpanLiters({
  required double startSecondsSinceBailout,
  required double durationSeconds,
  required double fromDepth,
  required double toDepth,
  required BailoutRmvPhases phases,
  required DiveEnvironment environment,
}) {
  if (durationSeconds <= 0) return 0.0;
  final endSeconds = startSecondsSinceBailout + durationSeconds;
  double depthAt(double secondsSinceBailout) =>
      fromDepth +
      (toDepth - fromDepth) *
          ((secondsSinceBailout - startSecondsSinceBailout) / durationSeconds);

  final cuts = [
    startSecondsSinceBailout,
    for (final boundary in phases._boundaries)
      if (boundary > startSecondsSinceBailout && boundary < endSeconds)
        boundary,
    endSeconds,
  ];
  var liters = 0.0;
  for (var i = 0; i < cuts.length - 1; i++) {
    final from = cuts[i];
    final to = cuts[i + 1];
    if (to <= from) continue;
    liters +=
        phases.rateAt(from) *
        ((to - from) / 60.0) *
        environment.pressureAtDepth((depthAt(from) + depthAt(to)) / 2.0);
  }
  return liters;
}
