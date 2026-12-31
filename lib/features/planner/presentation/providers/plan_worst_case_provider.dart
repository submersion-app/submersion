import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/domain/services/bailout_solver.dart';
import 'package:submersion/features/planner/domain/services/schedule_minutes.dart';
import 'package:submersion/features/planner/presentation/providers/plan_background_results.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_results_providers.dart';

/// The worst-case bailout point as the chart marks it (issue #4211): the
/// instant of a loop plan at which an open-circuit bailout needs the most
/// gas, with the figures its card shows.
class PlanChartWorstCase {
  const PlanChartWorstCase({
    required this.runtimeSeconds,
    required this.depthMeters,
    required this.ttsSeconds,
    required this.ttsMinutes,
    required this.atMinutes,
    required this.litersRequired,
    required this.availableLiters,
    double? usableLiters,
    required this.sufficient,
    required this.stale,
    this.onDeviation = false,
  }) : usableLiters = usableLiters ?? availableLiters;

  final int runtimeSeconds;
  final double depthMeters;

  /// Time to surface from this instant on the bailout gases.
  final int ttsSeconds;

  /// [ttsSeconds] in the whole minutes the bailout's runtime table prints
  /// (#5038).
  final int ttsMinutes;

  /// [runtimeSeconds] as the bailout's runtime table prints it.
  final int atMinutes;
  final double litersRequired;
  final double availableLiters;

  /// [availableLiters] less each bailout cylinder's reserve (#5425).
  final double usableLiters;

  /// Whether the carried bailout gas covers this worst case.
  final bool sufficient;

  /// Whether this comes from an earlier revision of the plan while a newer
  /// result is on the way: still marked, but dimmed.
  final bool stale;

  /// Whether this is a previewed deviation's worst case (#5020), marked on
  /// the deviated dive's line (the ghost) rather than on the plan's.
  final bool onDeviation;

  PlanChartWorstCase copyWith({
    int? runtimeSeconds,
    double? depthMeters,
    int? ttsSeconds,
    int? ttsMinutes,
    int? atMinutes,
    double? litersRequired,
    double? availableLiters,
    double? usableLiters,
    bool? sufficient,
    bool? stale,
    bool? onDeviation,
  }) => PlanChartWorstCase(
    runtimeSeconds: runtimeSeconds ?? this.runtimeSeconds,
    depthMeters: depthMeters ?? this.depthMeters,
    ttsSeconds: ttsSeconds ?? this.ttsSeconds,
    ttsMinutes: ttsMinutes ?? this.ttsMinutes,
    atMinutes: atMinutes ?? this.atMinutes,
    litersRequired: litersRequired ?? this.litersRequired,
    availableLiters: availableLiters ?? this.availableLiters,
    usableLiters: usableLiters ?? this.usableLiters,
    sufficient: sufficient ?? this.sufficient,
    stale: stale ?? this.stale,
    onDeviation: onDeviation ?? this.onDeviation,
  );

  @override
  bool operator ==(Object other) =>
      other is PlanChartWorstCase &&
      other.runtimeSeconds == runtimeSeconds &&
      other.depthMeters == depthMeters &&
      other.ttsSeconds == ttsSeconds &&
      other.ttsMinutes == ttsMinutes &&
      other.atMinutes == atMinutes &&
      other.litersRequired == litersRequired &&
      other.availableLiters == availableLiters &&
      other.usableLiters == usableLiters &&
      other.sufficient == sufficient &&
      other.stale == stale &&
      other.onDeviation == onDeviation;

  @override
  int get hashCode => Object.hash(
    runtimeSeconds,
    depthMeters,
    ttsSeconds,
    ttsMinutes,
    atMinutes,
    litersRequired,
    availableLiters,
    usableLiters,
    sufficient,
    stale,
    onDeviation,
  );
}

/// The worst case to mark for [view], or null when there is none to mark: no
/// value, a failed run (an older value would read as current), or a gas gap,
/// whose figures were sized on a gas past its MOD and are no bailout plan
/// (#3961).
PlanChartWorstCase? chartWorstCaseFrom(PlanResultView<BailoutOutcome?> view) {
  if (view.status == PlanResultStatus.failed) return null;
  final outcome = view.value;
  if (outcome == null || outcome.gasGap != null) return null;
  final worst = outcome.worstCase;
  final minutes = bailoutScheduleMinutes(outcome);
  return PlanChartWorstCase(
    runtimeSeconds: worst.runtimeSeconds,
    depthMeters: worst.depthMeters,
    ttsSeconds: worst.ttsSeconds,
    ttsMinutes: minutes.tts,
    atMinutes: minutes.ascentStart,
    litersRequired: outcome.requiredLiters,
    availableLiters: outcome.availableLiters,
    usableLiters: outcome.usableLiters,
    sufficient: outcome.sufficient,
    stale: view.isMarked,
  );
}

/// The worst-case bailout point the chart marks, in the CCR view and the
/// Bailout view alike, since both show the same instant. The gate is read
/// first, so removing the last bailout cylinder drops the marker that frame.
final planChartWorstCaseProvider = Provider<PlanChartWorstCase?>((ref) {
  if (!ref.watch(planMayHaveBailoutProvider)) return null;
  final base = chartWorstCaseFrom(
    planResultView(
      ref.watch(planBailoutProvider),
      ref.watch(divePlanNotifierProvider.select((s) => s.id)),
    ),
  );
  // The deviation's own result: the shown bailout stands the plan's in for
  // it while it computes, and that is no worst case of the deviated dive.
  final preview = ref.watch(planPreviewBailoutViewProvider);
  if (preview == null) return base;
  // A previewed deviation's worst case (#5020) belongs on the deviated dive's
  // line, so it is marked only while that line is drawn and its bailout has
  // a worst case to mark. Otherwise (still computing, a gas gap, or no
  // deviated line under it) the plan's stays marked on the plan's line.
  final lineDrawn = ref.watch(
    contingencyGhostSeriesProvider.select((ghost) => ghost != null),
  );
  if (!lineDrawn) return base;
  final deviated = chartWorstCaseFrom(preview);
  return deviated?.copyWith(onDeviation: true) ?? base;
});
