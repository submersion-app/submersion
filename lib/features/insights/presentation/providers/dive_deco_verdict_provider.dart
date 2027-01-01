import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/analysis_settings_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_analysis_release.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';
import 'package:submersion/features/insights/data/services/deco_classification_service.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';

/// Whether one dive owed decompression, as Insights answers it: true for a
/// deco dive, false for a no-deco dive, null when the dive has no verdict
/// (no profile, a plan nobody dived, or an analysis that could not judge
/// it).
///
/// The same two steps as the Insights deco card and the `deco` query field:
/// the signal the computer recorded, and where there is none, the dive's
/// own analysis through [DecoClassificationService], which shares its
/// persistent cache with them. So a chart preset's deco rule (issue #5504)
/// cannot disagree with Insights, and a dive either has already analysed
/// costs one cache read here.
///
/// One case has no answer there and still has one here. The classification
/// keeps nothing from an analysis that ran on other inputs than the diver's
/// own settings, and the analysis of a dive on screen runs on the chart's
/// sources, which a diver can switch and which carry over from dive to
/// dive. A source picks which figures are shown, not whether the dive owed
/// decompression, so that analysis answers, uncached.
// no-tick: read once each time a dive is put on screen, to pick its chart
// preset. The answer is not kept on screen, and the chart must not change
// preset under a diver who is looking at it, so a later write is picked up
// the next time the dive is shown.
// autoDispose: one per dive opened; released once the preset is picked.
final diveDecoVerdictProvider = FutureProvider.autoDispose
    .family<bool?, String>((ref, diveId) async {
      // Held until the answer is in. The chart state stops listening the
      // moment another dive is shown, and without the link this provider
      // would be disposed between its awaits and carry on with a dead ref.
      // What it finishes is kept in the classification's own cache.
      final link = ref.keepAlive();
      try {
        final scan = await ref
            .read(insightsRepositoryProvider)
            .scanRecordedDecoSignals(statsScoped: false, onlyDiveIds: {diveId});
        if (scan.recordedDeco.contains(diveId)) return true;
        if (scan.recordedNoDeco.contains(diveId)) return false;
        final revision = scan.needsCompute[diveId];
        if (revision == null) return null;
        final verdicts = await const DecoClassificationService().classify(ref, {
          diveId: revision,
        });
        final classified = verdicts[diveId];
        if (classified != null || !ref.mounted) return classified;
        return await _verdictOfChartAnalysis(ref, diveId);
      } finally {
        link.close();
      }
    });

/// What the analysis the chart draws [diveId] from says, when it ran on
/// exactly the inputs the chart has now. Null when the dive has no usable
/// analysis, or when it ran on anything else (a diver switch or a settings
/// edit under way), which is no verdict.
Future<bool?> _verdictOfChartAnalysis(Ref ref, String diveId) async {
  try {
    final analysis = await ref.container.awaitFuture(
      profileAnalysisProvider(diveId).future,
    );
    if (!ref.mounted || analysis == null || analysis.ndlCurve.isEmpty) {
      return null;
    }
    final chartInputs = ref.read(analysisSettingsProvider).fingerprint;
    if (analysis.inputsFingerprint != chartInputs) return null;
    return analysis.hadDecoObligation;
  } finally {
    if (ref.mounted) releaseDiveAnalysis(ref, diveId);
  }
}
