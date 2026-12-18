import 'package:submersion/features/planner/domain/services/bailout_rmv_phases.dart';
import 'package:submersion/features/planner/domain/services/bailout_solver.dart';

/// One stretch of the bailout chart at one breathing rate, on the chart's
/// own runtime axis (issue #5646).
class CanvasRmvBand {
  final double startSeconds;
  final double endSeconds;
  final BailoutRmvPhaseKind kind;

  /// Surface liters per minute charged over the stretch.
  final double amv;

  const CanvasRmvBand({
    required this.startSeconds,
    required this.endSeconds,
    required this.kind,
    required this.amv,
  });
}

/// [worst]'s RMV phases from loop failure to the surface, on the dive's
/// runtime. Empty for a point built without them.
List<CanvasRmvBand> bailoutRmvBands(BailoutPoint worst) {
  final phases = worst.rmvPhases;
  if (phases == null) return const [];
  return [
    for (final span in bailoutRmvSpans(
      phases: phases,
      holdSeconds: worst.holdSeconds,
      ttsSeconds: worst.ttsSeconds,
    ))
      CanvasRmvBand(
        startSeconds: (worst.runtimeSeconds + span.startSeconds).toDouble(),
        endSeconds: (worst.runtimeSeconds + span.endSeconds).toDouble(),
        kind: span.kind,
        amv: span.amv,
      ),
  ];
}

/// The band [bands] holds at [timeSeconds], or null outside them.
CanvasRmvBand? rmvBandAt(List<CanvasRmvBand> bands, double timeSeconds) {
  for (final band in bands) {
    if (timeSeconds >= band.startSeconds && timeSeconds < band.endSeconds) {
      return band;
    }
  }
  final last = bands.lastOrNull;
  return last != null && timeSeconds == last.endSeconds ? last : null;
}
