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

/// Whether something on screen or under way still reads [diveId]'s analysis.
bool isDiveAnalysisInUse(Ref ref, String diveId) {
  final memo = profileAnalysisMemoProvider(diveId);
  return ref.exists(memo) && ref.read(memo).isInUse();
}

/// Drops [diveId]'s analysis and the decoded inputs it read, unless something
/// still reads it.
///
/// Each of these holds an unused entry for `diveDataRetention`, so a pass
/// over many dives that shows none of them (the deco classification, the
/// safety review sweep) would otherwise keep every dive it analysed in that
/// window (#4254). Invalidating an entry nothing listens to disposes it at
/// once. A dive with several sources also read its per-source buckets.
///
/// One that something does listen to, such as a page opened during the pass,
/// would rebuild instead, and analyse a long dive and the ones before it all
/// over again (#6050). It is left to free itself once its reader is gone.
void releaseDiveAnalysis(Ref ref, String diveId) {
  if (isDiveAnalysisInUse(ref, diveId)) return;
  ref.invalidate(profileAnalysisProvider(diveId));
  ref.invalidate(profileAnalysisMemoProvider(diveId));
  ref.invalidate(diveAnalysisSeriesProvider(diveId));
  ref.invalidate(analysisDiveProvider(diveId));
  ref.invalidate(sourceProfilesProvider(diveId));
  ref.invalidate(diveDataSourcesProvider(diveId));
}
