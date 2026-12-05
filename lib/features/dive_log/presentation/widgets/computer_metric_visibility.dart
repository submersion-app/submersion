import 'package:submersion/core/constants/profile_metrics.dart';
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
