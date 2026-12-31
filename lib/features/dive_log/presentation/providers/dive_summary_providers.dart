import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/local_day_changes.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/query/dive_filter_query.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/domain/career_totals.dart';
import 'package:submersion/features/insights/presentation/providers/career_totals_provider.dart';

/// Overview totals for the Dive Log Summary pane, scoped by the dive list's
/// filter (issue #1078): the pane sits beside the list, so it describes the
/// dives the list shows. With no filter active it covers the whole log.
///
/// Kept apart from [diveStatisticsProvider], which the home dashboard and the
/// career totals read and which must stay lifetime, and from the Insights
/// tab's filtered totals, which follow that tab's own independent filter.
final diveListScopedStatisticsProvider = FutureProvider<DiveStatistics>((
  ref,
) async {
  final repository = ref.watch(diveRepositoryProvider);
  final currentDiverId = ref.watch(diveListDiverIdProvider);
  final filter = ref.watch(diveFilterProvider);
  final prepared = await _refreshOnFilterTables(ref, repository, filter);
  // "Dives This Year" reads the clock once per build (#2600), so a date
  // change has to rebuild it too.
  ref.invalidateSelfWhen(localDayChanges());
  return prepared.getStatistics(diverId: currentDiverId, filter: filter);
});

/// Personal records for the Dive Log Summary pane, scoped by the dive list's
/// filter for the same reason as [diveListScopedStatisticsProvider]: a
/// deepest or longest dive the list has filtered out would contradict the
/// totals shown above it.
final diveListScopedRecordsProvider = FutureProvider<DiveRecords>((ref) async {
  final repository = ref.watch(diveRepositoryProvider);
  final currentDiverId = ref.watch(diveListDiverIdProvider);
  final filter = ref.watch(diveFilterProvider);
  final prepared = await _refreshOnFilterTables(
    ref,
    repository,
    filter,
    queryTables: DiveRepository.recordsTickTables,
  );
  return prepared.getRecords(diverId: currentDiverId, filter: filter);
});

/// Unfiltered totals of the diver a pushed list shows: the listed diver's
/// counterpart of `diveStatisticsProvider`. Null without another diver's list.
final otherDiverStatisticsProvider =
    FutureProvider.autoDispose<DiveStatistics?>((ref) async {
      final owner = ref.watch(otherDiveListOwnerProvider);
      if (owner == null) return null;
      final repository = ref.watch(diveRepositoryProvider);
      ref.invalidateSelfWhen(
        repository.watchTables(DiveRepository.statisticsTickTables),
      );
      ref.invalidateSelfWhen(localDayChanges());
      return repository.getStatistics(diverId: owner);
    });

/// Career totals of the diver a pushed list shows, for the unfiltered pane:
/// the listed diver's counterpart of `careerTotalsProvider`, prior dives
/// included. Null without another diver's list.
final otherDiverCareerTotalsProvider =
    FutureProvider.autoDispose<CareerTotals?>((ref) async {
      final owner = ref.watch(otherDiveListOwnerProvider);
      if (owner == null) return null;
      final (stats, diver) = await (
        ref.watch(diveListScopedStatisticsProvider.future),
        ref.watch(diverByIdProvider(owner).future),
      ).wait;
      return careerTotalsOf(stats, diver);
    });

/// ONE debounced tick over every table the query reads (`dives` and the
/// `dive_sites` name join) plus every table [filter] joins (#2365), so a site
/// rename, or an attribute-only or junction-only write (a buddy link under a
/// buddy filter, a gear attribute under an attribute condition), refreshes
/// the summary once, never twice, and never leaves it stale. [queryTables]
/// are the tables the query itself reads.
Future<DiveRepository> _refreshOnFilterTables(
  Ref ref,
  DiveRepository repository,
  DiveFilterState filter, {
  Set<String> queryTables = DiveRepository.statisticsTickTables,
}) async {
  final touched = diveFilterTablesTouched(filter);
  final prepared = await prepareDiveListQuery(
    ref,
    repository,
    ref.read(diveListDiverIdProvider),
    touched,
  );
  ref.invalidateSelfWhen(repository.watchTables({...queryTables, ...touched}));
  return prepared;
}
