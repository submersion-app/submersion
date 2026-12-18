import 'package:submersion/core/deco/deco_model.dart';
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

/// Surface liters for an OC bailout from loop failure: the
/// problem-solving hold at [fromDepth] (issue #5628), the travel legs at
/// the rates [policy] defines, the stops themselves, and the final
/// surfacing leg. Measuring the legs through the policy is what keeps the
/// gas estimate honest about the slow final stretch, which is where a
/// bailout spends a surprising share of its volume.
///
/// Every span is charged at the rate [phases] sets for its time since the
/// loop failed: hypercapnia, stressed until the end of the first deco
/// stop, then deco (issues #3743, #5628).
double bailoutAscentLiters(
  DecoSchedule schedule, {
  required double fromDepth,
  required int holdSeconds,
  required BailoutRmvPhases phases,
  required SchedulePolicy policy,
  required DiveEnvironment environment,
}) {
  var liters = bailoutSpanLiters(
    startSecondsSinceBailout: 0,
    durationSeconds: holdSeconds.toDouble(),
    fromDepth: fromDepth,
    toDepth: fromDepth,
    phases: phases,
    environment: environment,
  );
  var depth = fromDepth;
  var phase = AscentPhase.toFirstStop;
  var elapsed = holdSeconds.toDouble();
  for (final stop in schedule.stops) {
    final legSeconds = policy.ascentSeconds(
      fromDepth: depth,
      toDepth: stop.depthMeters,
      phase: phase,
    );
    liters += bailoutSpanLiters(
      startSecondsSinceBailout: elapsed,
      durationSeconds: legSeconds.toDouble(),
      fromDepth: depth,
      toDepth: stop.depthMeters,
      phases: phases,
      environment: environment,
    );
    elapsed += legSeconds;
    liters += bailoutSpanLiters(
      startSecondsSinceBailout: elapsed,
      durationSeconds: stop.durationSeconds.toDouble(),
      fromDepth: stop.depthMeters,
      toDepth: stop.depthMeters,
      phases: phases,
      environment: environment,
    );
    elapsed += stop.durationSeconds;
    depth = stop.depthMeters;
    phase = phase.afterStop(gasSwitchOnly: stop.isGasSwitchOnly);
  }
  if (depth > 0) {
    final legSeconds = policy.ascentSeconds(
      fromDepth: depth,
      toDepth: 0,
      phase: AscentPhase.surfacingAfter(phase),
    );
    liters += bailoutSpanLiters(
      startSecondsSinceBailout: elapsed,
      durationSeconds: legSeconds.toDouble(),
      fromDepth: depth,
      toDepth: 0,
      phases: phases,
      environment: environment,
    );
  }
  return liters;
}

/// Which breathing rate, or the problem-solving hold, a stretch of the
/// bailout belongs to (issue #5646).
enum BailoutRmvPhaseKind { problemSolving, hypercapnia, stressed, deco }

/// One stretch of the bailout at one rate, in seconds since the loop failed.
class BailoutRmvSpan {
  final BailoutRmvPhaseKind kind;
  final int startSeconds;
  final int endSeconds;

  /// The RMV charged over this stretch, surface liters per minute.
  final double amv;

  const BailoutRmvSpan({
    required this.kind,
    required this.startSeconds,
    required this.endSeconds,
    required this.amv,
  });
}

/// The bailout from loop failure to the surface ([ttsSeconds]) cut where
/// [phases] changes rate or the problem-solving hold ([holdSeconds]) ends,
/// in order (issue #5646). The hold is its own kind even where it shares
/// the hypercapnia rate, and splits where that rate ends inside it.
List<BailoutRmvSpan> bailoutRmvSpans({
  required BailoutRmvPhases phases,
  required int holdSeconds,
  required int ttsSeconds,
}) {
  if (ttsSeconds <= 0) return const [];
  final until = phases.stressedUntilSeconds;
  final cuts = <int>{
    0,
    ttsSeconds,
    for (final boundary in [holdSeconds, phases.hypercapniaSeconds, ?until])
      if (boundary > 0 && boundary < ttsSeconds) boundary,
  }.toList()..sort();

  BailoutRmvPhaseKind kindAt(int seconds) {
    if (seconds < holdSeconds) return BailoutRmvPhaseKind.problemSolving;
    if (seconds < phases.hypercapniaSeconds) {
      return BailoutRmvPhaseKind.hypercapnia;
    }
    if (until == null || seconds < until) return BailoutRmvPhaseKind.stressed;
    return BailoutRmvPhaseKind.deco;
  }

  final spans = <BailoutRmvSpan>[];
  for (var i = 0; i < cuts.length - 1; i++) {
    final start = cuts[i];
    final kind = kindAt(start);
    final amv = phases.rateAt(start.toDouble());
    final last = spans.lastOrNull;
    if (last != null && last.kind == kind && last.amv == amv) {
      spans[spans.length - 1] = BailoutRmvSpan(
        kind: kind,
        startSeconds: last.startSeconds,
        endSeconds: cuts[i + 1],
        amv: amv,
      );
    } else {
      spans.add(
        BailoutRmvSpan(
          kind: kind,
          startSeconds: start,
          endSeconds: cuts[i + 1],
          amv: amv,
        ),
      );
    }
  }
  return spans;
}
