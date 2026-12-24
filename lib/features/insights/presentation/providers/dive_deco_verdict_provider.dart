import 'package:submersion/core/providers/provider.dart';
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
        return verdicts[diveId];
      } finally {
        link.close();
      }
    });
