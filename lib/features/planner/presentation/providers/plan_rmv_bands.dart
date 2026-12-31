import 'package:submersion/features/planner/domain/services/bailout_rmv_phases.dart';
import 'package:submersion/features/planner/domain/services/bailout_solver.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';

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

/// One phase's stretch of the bailout profile line, in chart time and depth
/// (issue #5965).
class RmvProfileRun {
  final BailoutRmvPhaseKind kind;
  final List<CanvasPoint> points;

  const RmvProfileRun({required this.kind, required this.points});
}

/// [profile] cut into one run per band of [bands]: the profile points inside
/// the band, plus points interpolated where the band starts and ends, so the
/// colour changes where the rate does even between two profile points. A
/// band is cut to the profile; one with no length on it gives no run.
List<RmvProfileRun> rmvProfileRuns(
  List<CanvasPoint> profile,
  List<CanvasRmvBand> bands,
) {
  if (profile.length < 2) return const [];
  final first = profile.first.timeSeconds;
  final last = profile.last.timeSeconds;
  return [
    for (final band in bands)
      if (_clip(band, first, last) case (
        final start,
        final end,
      ) when end > start)
        RmvProfileRun(
          kind: band.kind,
          points: [
            CanvasPoint(start, _depthAt(profile, start)),
            for (final point in profile)
              if (point.timeSeconds > start && point.timeSeconds < end) point,
            CanvasPoint(end, _depthAt(profile, end)),
          ],
        ),
  ];
}

(double, double) _clip(CanvasRmvBand band, double first, double last) =>
    (band.startSeconds.clamp(first, last), band.endSeconds.clamp(first, last));

/// [PlanCanvasSeries.depthAt] for a bare point list.
double _depthAt(List<CanvasPoint> profile, double timeSeconds) {
  for (var i = 1; i < profile.length; i++) {
    final a = profile[i - 1];
    final b = profile[i];
    if (timeSeconds <= b.timeSeconds) {
      final span = b.timeSeconds - a.timeSeconds;
      if (span <= 0) return b.depth;
      final t = (timeSeconds - a.timeSeconds) / span;
      return a.depth + (b.depth - a.depth) * t;
    }
  }
  return profile.last.depth;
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
