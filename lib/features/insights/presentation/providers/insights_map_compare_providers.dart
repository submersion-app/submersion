import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/providers/retain_for.dart';
import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/dive_log/query/dive_filter_query.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/map_compare.dart';
import 'package:submersion/features/insights/domain/map/map_time_range.dart';
import 'package:submersion/features/insights/presentation/insights_saved_group.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';
import 'package:submersion/features/query/domain/saved_query_load.dart';
import 'package:submersion/features/query/presentation/providers/query_cache_awaits.dart';
import 'package:submersion/features/query/presentation/providers/saved_query_providers.dart';

/// The Insights map's comparison of two groups of dives (issue #6431). The
/// first group is what the map shows; the second is one of the diver's
/// saved groups, or all dives, read over the whole log and narrowed by the
/// time slider as the first is.

/// The id of the group that is every dive.
const String kMapCompareAllDives = 'all';

/// A group the map can be compared with. [name] is null for all dives,
/// which each language names.
typedef MapCompareGroup = ({String id, String? name, DiveFilterState filter});

/// The group the diver picked; null until they pick one. Session only. A
/// group belongs to a diver, so switching divers starts again.
final siteMapCompareGroupChoiceProvider = StateProvider<String?>((ref) {
  ref.watch(currentDiverIdProvider);
  return null;
});

/// The active diver's saved dive groups that can be applied. Checked
/// against the diver: the list keeps the last diver's rows while it reloads
/// for the next one.
final _groupsProvider = Provider<AsyncValue<List<SavedQueryLoad>>>((ref) {
  final diverId = ref.watch(currentDiverIdProvider);
  final loads = ref.watch(savedQueryLoadsProvider(QuerySubject.dives.name));
  if (!loads.hasValue) {
    // Failed counts as none: there is no group to wait for.
    return loads.hasError ? const AsyncData([]) : const AsyncLoading();
  }
  return AsyncData([
    for (final l in loads.requireValue)
      if (l.isApplicable &&
          (l.saved.diverId == null || l.saved.diverId == diverId))
        l,
  ]);
});

/// What the map's own group is: a saved group's name, all dives ([id] is
/// [kMapCompareAllDives]), or a filter that is neither ([id] is null).
final mapFirstGroupProvider = Provider<({String? id, String? name})>((ref) {
  final filter = ref.watch(mapScopeFilterProvider(MapReadScope.ruler));
  if (!filter.hasActiveFilters) return (id: kMapCompareAllDives, name: null);
  final active = activeSavedGroup(
    filter,
    ref.watch(_groupsProvider).value ?? const [],
  );
  return (id: active?.saved.id, name: active?.saved.name);
});

/// The groups on offer: all dives, then the saved groups in their own
/// order, without the one the map already shows.
final siteMapCompareGroupsProvider =
    Provider<AsyncValue<List<MapCompareGroup>>>((ref) {
      final saved = ref.watch(_groupsProvider);
      if (!saved.hasValue) return const AsyncLoading();
      final first = ref.watch(mapFirstGroupProvider).id;
      return AsyncData([
        for (final g in <MapCompareGroup>[
          (
            id: kMapCompareAllDives,
            name: null,
            filter: const DiveFilterState(),
          ),
          for (final l in saved.requireValue)
            (
              id: l.saved.id,
              name: l.saved.name,
              filter: DiveFilterState(query: l.node),
            ),
        ])
          if (g.id != first) g,
      ]);
    });

/// The group compared with: the pick while it is on offer, else the first
/// on offer. Null with none, or while they load.
final siteMapCompareGroupProvider = Provider<MapCompareGroup?>((ref) {
  final groups = ref.watch(siteMapCompareGroupsProvider).value ?? const [];
  final choice = ref.watch(siteMapCompareGroupChoiceProvider);
  return groups.where((g) => g.id == choice).firstOrNull ?? groups.firstOrNull;
});

/// The second group's filter in each scope; null with no group.
final siteMapCompareFilterProvider =
    Provider.family<DiveFilterState?, MapReadScope>((ref, scope) {
      final group = ref.watch(siteMapCompareGroupProvider);
      if (group == null) return null;
      return switch (scope) {
        MapReadScope.shown => narrowFilter(
          group.filter,
          ref.watch(mapShownTimeRangeProvider),
        ),
        MapReadScope.ruler => group.filter,
      };
    });

/// Waits for and follows what a read under [second] depends on: the map's
/// own reads follow the Insights filter's tables and caches, which are not
/// this group's.
Future<void> _followGroup(Ref ref, DiveFilterState second) {
  final repository = ref.watch(insightsRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: second));
  return awaitQueryCachesIfRead(ref, diveFilterTablesTouched(second));
}

/// Each site of either group with both groups' dives, for one
/// [MapReadKey]; null with no group to compare with. Show
/// [siteMapCompareProvider], never this.
final siteMapCompareReadProvider =
    FutureProvider.family<List<SiteCompareRow>?, MapReadKey>((ref, key) async {
      final repository = ref.watch(insightsRepositoryProvider);
      final first = ref.watch(mapScopeFilterProvider(key.scope));
      final second = ref.watch(siteMapCompareFilterProvider(key.scope));
      if (second == null) return null;
      ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: first));
      retainFor(ref, const Duration(minutes: 5));
      await awaitInsightsFilterCaches(ref);
      await _followGroup(ref, second);
      return repository.getSiteMapCompare(
        diverId: key.diverId,
        first: first,
        second: second,
      );
    });

/// The comparison for the active diver, in each scope.
final siteMapCompareProvider =
    Provider.family<AsyncValue<List<SiteCompareRow>?>, MapReadScope>(
      (ref, scope) => ref.watch(
        siteMapCompareReadProvider((
          diverId: ref.watch(currentDiverIdProvider),
          scope: scope,
        )),
      ),
    );

/// How many of the second group's dives the map cannot draw, for one diver.
/// Show [siteMapCompareOffMapProvider], never this.
final siteMapCompareOffMapReadProvider = FutureProvider.family<int, String?>((
  ref,
  diverId,
) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final second = ref.watch(siteMapCompareFilterProvider(MapReadScope.shown));
  if (second == null) return 0;
  retainFor(ref, const Duration(minutes: 5));
  await _followGroup(ref, second);
  final ids = await repository.getOffMapDiveIds(
    diverId: diverId,
    filter: second,
  );
  return ids.length;
});

/// How many of the second group's dives the map cannot draw.
final siteMapCompareOffMapProvider = Provider<int>(
  (ref) =>
      ref
          .watch(
            siteMapCompareOffMapReadProvider(ref.watch(currentDiverIdProvider)),
          )
          .value ??
      0,
);
