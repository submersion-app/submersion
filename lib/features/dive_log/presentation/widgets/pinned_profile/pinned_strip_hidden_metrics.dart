import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';
import 'package:submersion/features/dive_log/domain/entities/source_profile.dart';
import 'package:submersion/features/dive_log/presentation/providers/active_source_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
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
      for (final id in _drawnOverlayIds(ref, diveId))
        ref.watch(
          sourceProfileAnalysisProvider((
            diveId: diveId,
            sourceId: id,
          )).select((a) => a.value?.recordedComputerMetrics),
        ),
    ],
  );
}

/// The overlay ids the full chart draws: those with a source row and a
/// profile, other than the active source (see DiveProfileChartHost). An id
/// can outlive its source row, and the active source can be among them.
Iterable<String> _drawnOverlayIds(WidgetRef ref, String diveId) {
  final dataSources =
      ref.watch(diveDataSourcesProvider(diveId).select((a) => a.value)) ??
      const <DiveDataSource>[];
  final profiles =
      ref.watch(sourceProfilesProvider(diveId).select((a) => a.value)) ??
      const <String, SourceProfile>{};
  final activeId = ref.watch(activeDiveSourceProvider(diveId));
  final ids = {for (final s in dataSources) s.id};
  final primary =
      dataSources.where((s) => s.isPrimary).firstOrNull ??
      dataSources.firstOrNull;
  final active = activeId != null && ids.contains(activeId)
      ? activeId
      : primary?.id;
  return ref
      .watch(overlaySourcesProvider(diveId))
      .where((id) => id != active && ids.contains(id) && profiles[id] != null);
}
