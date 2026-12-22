import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_memo.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';

/// Whether [diveId]'s analysis, or the decoded inputs it reads, is loaded.
///
/// A pass over many dives checks this before it starts, so it releases only
/// what it loaded itself and leaves an open page's data alone.
bool isDiveAnalysisLoaded(ProviderContainer container, String diveId) =>
    container.exists(profileAnalysisProvider(diveId)) ||
    container.exists(diveAnalysisSeriesProvider(diveId)) ||
    container.exists(analysisDiveProvider(diveId)) ||
    container.exists(sourceProfilesProvider(diveId));

/// Drops [diveId]'s analysis and the decoded inputs it read.
///
/// Each of these holds an unused entry for `diveDataRetention`, so a pass
/// over many dives that shows none of them (the deco classification, the
/// safety review sweep) would otherwise keep every dive it analysed in that
/// window (#4254). Invalidating an entry nothing listens to disposes it at
/// once; one that something does listen to rebuilds for it instead. A dive
/// with several sources also read its per-source buckets.
///
/// The memo of an analysis still in use is kept, so that rebuild reuses the
/// result: a cancelled sweep can release a dive minutes later, when its page
/// may be open, and a long dive would be analysed all over again (#6050).
void releaseDiveAnalysis(Ref ref, String diveId) {
  final memo = profileAnalysisMemoProvider(diveId);
  // Asked before anything is invalidated: a rebuild lets go of the memo until
  // it reads it again.
  final keepMemo = ref.exists(memo) && ref.read(memo).isInUse();
  ref.invalidate(profileAnalysisProvider(diveId));
  if (!keepMemo) ref.invalidate(memo);
  ref.invalidate(diveAnalysisSeriesProvider(diveId));
  ref.invalidate(analysisDiveProvider(diveId));
  ref.invalidate(sourceProfilesProvider(diveId));
  ref.invalidate(diveDataSourcesProvider(diveId));
}
