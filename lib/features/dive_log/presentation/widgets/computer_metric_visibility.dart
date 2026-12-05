import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';

/// The diver's source for [metric] in [state].
MetricDataSource computerMetricSource(
  ProfileLegendState state,
  ComputerMetric metric,
) => switch (metric) {
  ComputerMetric.ndl => state.ndlSource,
  ComputerMetric.tts => state.ttsSource,
  ComputerMetric.cns => state.cnsSource,
  ComputerMetric.gtr => state.gtrSource,
};

/// The lines a source leaves out of the profile. Beside a source whose
/// computer recorded a metric the switch stays on DC, so the calculated line
/// of a source whose computer did not ([recorded]) is not drawn (#5299).
/// [others] are the recorded metrics of every source shown.
Set<ComputerMetric> hiddenComputerMetrics({
  required Set<ComputerMetric>? recorded,
  required ProfileLegendState state,
  required Iterable<Set<ComputerMetric>?> others,
}) {
  if (recorded == null) return const {};
  return {
    for (final metric in ComputerMetric.values)
      if (!recorded.contains(metric) &&
          computerMetricSource(state, metric) == MetricDataSource.computer &&
          others.any((o) => o?.contains(metric) ?? false))
        metric,
  };
}

/// Whether DC can be chosen for [metric]: the active source's computer
/// ([recorded]) or an overlaid one ([others]) recorded it, or it is unknown.
bool canUseComputerMetric(
  ComputerMetric metric, {
  required Set<ComputerMetric>? recorded,
  required Iterable<Set<ComputerMetric>?> others,
}) =>
    (recorded?.contains(metric) ?? true) ||
    others.any((o) => o?.contains(metric) ?? false);

/// The computer metric lines a profile draws for its active source and for
/// each overlaid one, worked out once per set of inputs (#5299).
class ComputerMetricLines {
  ComputerMetricLines({
    required this.state,
    required this.activeRecorded,
    required Iterable<ProfileAnalysis?> overlays,
  }) : _recorded = List.unmodifiable([
         activeRecorded,
         for (final analysis in overlays) analysis?.recordedComputerMetrics,
       ]);

  /// The diver's sources.
  final ProfileLegendState state;

  /// The lines the active source's computer recorded; null when unknown.
  final Set<ComputerMetric>? activeRecorded;

  /// The recorded metrics of every source shown, the active one first.
  final List<Set<ComputerMetric>?> _recorded;

  final Map<Set<ComputerMetric>?, Set<ComputerMetric>> _hidden = Map.identity();

  /// The lines a source with [recorded] leaves out.
  Set<ComputerMetric> hiddenOf(Set<ComputerMetric>? recorded) =>
      _hidden.putIfAbsent(
        recorded,
        () => hiddenComputerMetrics(
          recorded: recorded,
          state: state,
          others: _recorded,
        ),
      );

  /// The lines the active source leaves out.
  Set<ComputerMetric> get hiddenActive => hiddenOf(activeRecorded);

  bool hidesActive(ComputerMetric metric) => hiddenActive.contains(metric);

  bool hidesOverlay(ProfileAnalysis? analysis, ComputerMetric metric) =>
      hiddenOf(analysis?.recordedComputerMetrics).contains(metric);

  /// Changes whenever a source's line is shown or left out.
  String get signature =>
      [for (final recorded in _recorded) hiddenOf(recorded)].join('|');

  /// An overlaid source's lines, as drawn.
  List<int?>? overlayNdl(ProfileAnalysis? analysis) =>
      hidesOverlay(analysis, ComputerMetric.ndl)
      ? null
      : analysis?.displayNdlCurve;
  List<int?>? overlayTts(ProfileAnalysis? analysis) =>
      hidesOverlay(analysis, ComputerMetric.tts)
      ? null
      : analysis?.displayTtsCurve;
  List<int?>? overlayGtr(ProfileAnalysis? analysis) =>
      hidesOverlay(analysis, ComputerMetric.gtr) ? null : analysis?.gtrCurve;
  List<double?>? overlayCns(ProfileAnalysis? analysis) =>
      hidesOverlay(analysis, ComputerMetric.cns)
      ? null
      : analysis?.displayCnsCurve;
}

/// Every value of a metric's lines as drawn, the [active] source's and the
/// [overlays]', so a hidden active line does not reset the shared scale.
List<num> drawnMetricValues(
  List<num?>? active,
  Iterable<List<num?>?> overlays,
) => [...?active?.nonNulls, for (final curve in overlays) ...?curve?.nonNulls];
