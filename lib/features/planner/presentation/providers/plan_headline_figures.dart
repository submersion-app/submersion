import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/planner/domain/services/schedule_minutes.dart';
import 'package:submersion/features/planner/presentation/providers/plan_background_results.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_results_providers.dart';

/// The headline figures the planner shows around its chart: the plan's, or
/// in Bailout view the bailout's the chart draws (issue #4983).
class PlanHeadlineFigures {
  const PlanHeadlineFigures({
    required this.runtimeSeconds,
    required this.ndlSeconds,
    required this.owesDecompression,
    required this.ttsSeconds,
    required this.decoSeconds,
    required this.cnsEnd,
    required this.runtimeMinutes,
    required this.ttsMinutes,
    required this.decoMinutes,
    required this.ndlMinutes,
    this.isBailout = false,
    this.stale = false,
  });

  final int runtimeSeconds;

  /// NDL at the bottom, -1 in deco ([PlanOutcome.ndlAtBottom]'s convention).
  /// Always -1 for the bailout, which shows its TTS.
  final int ndlSeconds;
  final bool owesDecompression;
  final int ttsSeconds;

  /// Time on decompression stops, switch-only stops left out.
  final int decoSeconds;
  final double cnsEnd;

  /// The figures in the whole minutes the runtime table prints, so they add
  /// up with it and with the stop tags (#5038).
  final int runtimeMinutes;
  final int ttsMinutes;
  final int decoMinutes;

  /// NDL in whole minutes, rounded down; -1 in deco.
  final int ndlMinutes;

  /// Whether these are the worst-case bailout's figures.
  final bool isBailout;

  /// Whether a newer bailout result is on its way.
  final bool stale;

  PlanHeadlineFigures copyWith({
    int? runtimeSeconds,
    int? ndlSeconds,
    bool? owesDecompression,
    int? ttsSeconds,
    int? decoSeconds,
    double? cnsEnd,
    int? runtimeMinutes,
    int? ttsMinutes,
    int? decoMinutes,
    int? ndlMinutes,
    bool? isBailout,
    bool? stale,
  }) => PlanHeadlineFigures(
    runtimeSeconds: runtimeSeconds ?? this.runtimeSeconds,
    ndlSeconds: ndlSeconds ?? this.ndlSeconds,
    owesDecompression: owesDecompression ?? this.owesDecompression,
    ttsSeconds: ttsSeconds ?? this.ttsSeconds,
    decoSeconds: decoSeconds ?? this.decoSeconds,
    cnsEnd: cnsEnd ?? this.cnsEnd,
    runtimeMinutes: runtimeMinutes ?? this.runtimeMinutes,
    ttsMinutes: ttsMinutes ?? this.ttsMinutes,
    decoMinutes: decoMinutes ?? this.decoMinutes,
    ndlMinutes: ndlMinutes ?? this.ndlMinutes,
    isBailout: isBailout ?? this.isBailout,
    stale: stale ?? this.stale,
  );

  @override
  bool operator ==(Object other) =>
      other is PlanHeadlineFigures &&
      other.runtimeSeconds == runtimeSeconds &&
      other.ndlSeconds == ndlSeconds &&
      other.owesDecompression == owesDecompression &&
      other.ttsSeconds == ttsSeconds &&
      other.decoSeconds == decoSeconds &&
      other.cnsEnd == cnsEnd &&
      other.runtimeMinutes == runtimeMinutes &&
      other.ttsMinutes == ttsMinutes &&
      other.decoMinutes == decoMinutes &&
      other.ndlMinutes == ndlMinutes &&
      other.isBailout == isBailout &&
      other.stale == stale;

  @override
  int get hashCode => Object.hash(
    runtimeSeconds,
    ndlSeconds,
    owesDecompression,
    ttsSeconds,
    decoSeconds,
    cnsEnd,
    runtimeMinutes,
    ttsMinutes,
    decoMinutes,
    ndlMinutes,
    isBailout,
    stale,
  );
}

/// [PlanHeadlineFigures] for the readouts, status chips and Results tiles:
/// the bailout's while the chart draws the bailout picture, else the plan's.
final planHeadlineFiguresProvider = Provider<PlanHeadlineFigures>((ref) {
  // The previewed deviation's bailout while it has a picture (#5020), else
  // the plan's; still dimmed while a preview is on its way.
  final preview = ref.watch(planChartBailoutPreviewProvider);
  final base = ref.watch(planChartBailoutProvider);
  final chart = preview.picture != null ? preview : base;
  final picture = chart.picture;
  if (picture != null) {
    final worst = picture.worstCase;
    final minutes = bailoutScheduleMinutes(picture);
    return PlanHeadlineFigures(
      runtimeSeconds: worst.runtimeSeconds + worst.ttsSeconds,
      ndlSeconds: -1,
      owesDecompression: true,
      ttsSeconds: worst.ttsSeconds,
      decoSeconds: picture.ocStops
          .where((stop) => !stop.isGasSwitchOnly)
          .fold(0, (sum, stop) => sum + stop.durationSeconds),
      cnsEnd: picture.worstCaseCnsEnd,
      runtimeMinutes: minutes.runtime,
      ttsMinutes: minutes.tts,
      decoMinutes: minutes.deco,
      ndlMinutes: -1,
      isBailout: true,
      // A failed preview has nothing on its way: the figures shown are the
      // plan's, and current.
      stale:
          chart.status != null ||
          (preview.status != null && preview.status != PlanResultStatus.failed),
    );
  }
  final outcome = ref.watch(activePlanOutcomeProvider);
  final minutes = planScheduleMinutes(outcome);
  return PlanHeadlineFigures(
    runtimeSeconds: outcome.runtimeSeconds,
    ndlSeconds: outcome.ndlAtBottom,
    owesDecompression: outcome.owesDecompression,
    ttsSeconds: outcome.ttsAtBottom,
    decoSeconds: outcome.totalDecoSeconds,
    cnsEnd: outcome.cnsEnd,
    runtimeMinutes: minutes.runtime,
    ttsMinutes: minutes.tts,
    decoMinutes: minutes.deco,
    ndlMinutes: ndlMinutes(outcome.ndlAtBottom),
  );
});
