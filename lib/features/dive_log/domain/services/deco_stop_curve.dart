import 'dart:math' as math;

import 'package:submersion/core/deco/entities/deco_status.dart';

/// The deco stop band: at each sample, the deepest stop of the ascent plan
/// from there, or 0.0 when the plan holds none. A ceiling the ascent itself
/// clears owes no stop (#5296). A stop held only to switch gas is not one.
List<double> decoStopCurveFromStatuses(List<DecoStatus> statuses) => [
  for (final status in statuses)
    status.decoStops
        .where((stop) => !stop.isGasSwitchOnly)
        .fold(0.0, (deepest, stop) => math.max(deepest, stop.depthMeters)),
];

/// Indices at which a piecewise-constant curve changes value.
///
/// A stop curve is flat between transitions, so keeping only the transition
/// samples (plus the final index, which anchors the trailing segment) is a
/// lossless compression. The generic profile decimator is unsuitable here
/// because it can drop the exact sample where a step occurs, which would slant
/// the step edge.
List<int> stepTransitionIndices(List<double> curve) {
  if (curve.isEmpty) return const [];
  final indices = <int>[0];
  for (var i = 1; i < curve.length; i++) {
    if (curve[i] != curve[i - 1]) indices.add(i);
  }
  final lastIndex = curve.length - 1;
  if (indices.last != lastIndex) indices.add(lastIndex);
  return indices;
}
