import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/presentation/providers/active_source_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/computer_metric_visibility.dart';

/// The active source's lines the full chart leaves out on [diveId], so the
/// strip leaves them out too (#5299).
Set<ComputerMetric> watchHiddenComputerMetrics(
  WidgetRef ref,
  String diveId,
  ProfileAnalysis? analysis,
) {
  final recorded = analysis?.recordedComputerMetrics;
  if (recorded == null || recorded.length == ComputerMetric.values.length) {
    return const {};
  }
  final sources = ref.watch(
    profileLegendProvider.select(
      (s) => (
        ndl: s.ndlSource,
        tts: s.ttsSource,
        cns: s.cnsSource,
        gtr: s.gtrSource,
      ),
    ),
  );
  return hiddenComputerMetrics(
    recorded: recorded,
    state: ProfileLegendState(
      ndlSource: sources.ndl,
      ttsSource: sources.tts,
      cnsSource: sources.cns,
      gtrSource: sources.gtr,
    ),
    others: [
      for (final id in ref.watch(overlaySourcesProvider(diveId)))
        ref.watch(
          sourceProfileAnalysisProvider((
            diveId: diveId,
            sourceId: id,
          )).select((a) => a.value?.recordedComputerMetrics),
        ),
    ],
  );
}
