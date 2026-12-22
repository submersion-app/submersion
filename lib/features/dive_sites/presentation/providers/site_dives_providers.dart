import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// The most dives the site page's profile overlay draws (issue #5365).
const int kSiteOverlayMaxDives = 200;

/// The newest [limit] dives in the logbook at a site, newest first: the same
/// dives the Dives tab filtered to the site lists, excluded, planned and
/// draft dives included. The site page's dive list and profile overlay both
/// read it (issue #5365).
final siteDiveSummariesProvider = FutureProvider.autoDispose
    .family<List<DiveSummary>, ({String siteId, int limit})>((ref, args) async {
      final repository = ref.watch(diveRepositoryProvider);
      ref.invalidateSelfWhen(repository.watchDiveListChanges());
      final diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
      return repository.getDiveSummaries(
        diverId: diverId,
        filter: DiveFilterState(siteId: args.siteId),
        limit: args.limit,
        disabledSafetyRules: ref.watch(safetyReviewDisabledRulesProvider),
      );
    });

/// How many dives the logbook holds at a site, counted as
/// [siteDiveSummariesProvider] lists them, so the site card's count, its
/// list and the Dives tab it opens agree (issue #5365).
///
/// Unlike the site list's counts (`sitesWithCountsProvider`), which apply the
/// statistics scope and so leave out excluded, planned and draft dives.
final siteLogbookDiveCountProvider = FutureProvider.autoDispose
    .family<int, String>((ref, siteId) async {
      final repository = ref.watch(diveRepositoryProvider);
      ref.invalidateSelfWhen(repository.watchDiveListChanges());
      final diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
      return repository.getDiveCount(
        diverId: diverId,
        filter: DiveFilterState(siteId: siteId),
      );
    });

/// The dives of [summaries] the profile overlay may draw: those the site's
/// statistics count (no excluded, planned or draft dives), in order, at most
/// [kSiteOverlayMaxDives]. A pool or training dive left out of statistics
/// must not shape the band that shows the usual dive at the site.
List<DiveSummary> overlayCandidates(List<DiveSummary> summaries) => summaries
    .where(
      (s) =>
          !s.excludedFromStats && !s.isPlanned && !s.isDraft && !s.isOpenDraft,
    )
    .take(kSiteOverlayMaxDives)
    .toList(growable: false);
