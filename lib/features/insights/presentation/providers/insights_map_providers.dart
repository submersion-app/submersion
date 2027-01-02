import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/providers/retain_for.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/site_map_options.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';
import 'package:submersion/features/insights/presentation/providers/site_map_measure_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// The Insights map's data (issue #5871). Each provider ticks on the tables
/// Insights reads, stays alive five minutes after its last listener and
/// waits for the filter's caches, as the Insights cards do. A layer that is
/// switched off watches none of them, so it fetches nothing.

/// What a map read is for: whose dives, and which of them.
///
/// A provider keeps its last value while it re-reads and after a failed
/// read. Keyed by the diver, a switch reads through a provider that has
/// never held the previous diver's dives, so they are never shown to the
/// next one, while a reload for the same diver still keeps the map drawn
/// (issue #6431).
typedef MapReadKey = ({String? diverId, MapReadScope scope});

/// One aggregate per site with dives on the map, for one [MapReadKey]. Show
/// [siteMapAggregatesProvider], never this.
final siteMapAggregatesReadProvider =
    FutureProvider.family<List<SiteMapAggregate>, MapReadKey>((ref, key) async {
      final repository = ref.watch(insightsRepositoryProvider);
      final filter = ref.watch(mapScopeFilterProvider(key.scope));
      ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter));
      retainFor(ref, const Duration(minutes: 5));
      await awaitInsightsFilterCaches(ref);
      return repository.getSiteMapAggregates(
        diverId: key.diverId,
        filter: filter,
      );
    });

/// The sites with dives the map shows, for the active diver: every bubble,
/// cell and total is drawn from these.
final siteMapAggregatesProvider = Provider<AsyncValue<List<SiteMapAggregate>>>(
  (ref) => ref.watch(
    siteMapAggregatesReadProvider((
      diverId: ref.watch(currentDiverIdProvider),
      scope: MapReadScope.shown,
    )),
  ),
);

/// As [siteMapAggregatesProvider], over the whole time track.
final siteMapTrackAggregatesProvider =
    Provider<AsyncValue<List<SiteMapAggregate>>>(
      (ref) => ref.watch(
        siteMapAggregatesReadProvider((
          diverId: ref.watch(currentDiverIdProvider),
          scope: MapReadScope.ruler,
        )),
      ),
    );

/// The sites the map frames when it opens or starts over: the whole time
/// track's, so narrowing the range does not decide where the map looks.
final mapFramedSitesProvider = Provider<AsyncValue<List<SiteMapAggregate>>>(
  (ref) => switch (ref.watch(mapRulerScopeProvider)) {
    MapReadScope.shown => ref.watch(siteMapAggregatesProvider),
    MapReadScope.ruler => ref.watch(siteMapTrackAggregatesProvider),
  },
);

/// For one category: siteId to value key to dives.
final siteMapCategoryCountsProvider =
    FutureProvider.family<Map<String, Map<String, int>>, SiteMapCategory>(
      (ref, category) => _readCategoryCounts(ref, category, MapReadScope.shown),
    );

/// As [siteMapCategoryCountsProvider], over the whole time track.
final siteMapTrackCategoryCountsProvider =
    FutureProvider.family<Map<String, Map<String, int>>, SiteMapCategory>(
      (ref, category) => _readCategoryCounts(ref, category, MapReadScope.ruler),
    );

Future<Map<String, Map<String, int>>> _readCategoryCounts(
  Ref ref,
  SiteMapCategory category,
  MapReadScope scope,
) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final diverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(mapScopeFilterProvider(scope));
  // Watched, not read: changing the calibration must re-band the sites.
  final scales = ref.watch(settingsProvider.select((s) => s.visibilityScales));
  final fieldKey = category == SiteMapCategory.customField
      ? await ref.watch(siteMapCustomFieldKeyProvider.future)
      : null;
  ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter));
  // Tags, tides, custom fields and courses are not in that stream.
  ref.invalidateSelfWhen(repository.watchSiteMapMeasureChanges());
  retainFor(ref, const Duration(minutes: 5));
  await awaitInsightsFilterCaches(ref);
  return repository.getSiteMapCategoryCounts(
    category: category,
    scales: scales,
    diverId: diverId,
    filter: filter,
    customFieldKey: fieldKey,
  );
}

/// Pairs of sites dived one after the other, oldest first.
final siteJourneyPairsProvider = FutureProvider<List<SiteJourneyPair>>((
  ref,
) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final diverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsMapFilterProvider);
  ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter));
  retainFor(ref, const Duration(minutes: 5));
  await awaitInsightsFilterCaches(ref);
  return repository.getSiteJourneyPairs(diverId: diverId, filter: filter);
});

/// The dives under the map's filter that the map cannot draw, for one diver.
/// Show [offMapDiveIdsProvider], never this.
final offMapDiveIdsReadProvider = FutureProvider.family<List<String>, String?>((
  ref,
  diverId,
) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final filter = ref.watch(insightsMapFilterProvider);
  ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter));
  retainFor(ref, const Duration(minutes: 5));
  await awaitInsightsFilterCaches(ref);
  return repository.getOffMapDiveIds(diverId: diverId, filter: filter);
});

/// The dives the map cannot draw, for the active diver.
final offMapDiveIdsProvider = Provider<AsyncValue<List<String>>>(
  (ref) =>
      ref.watch(offMapDiveIdsReadProvider(ref.watch(currentDiverIdProvider))),
);

// Session-only choices, like the Insights filter: nothing is saved.

/// What a site bubble's area stands for.
final siteMapSizeByProvider = StateProvider<SiteMapSizeBy>(
  (ref) => SiteMapSizeBy.dives,
);

/// How site bubbles are colored.
final siteMapColorByProvider = StateProvider<SiteMapColorBy>(
  (ref) => const SiteMapColorNone(),
);

/// The currency, gear item and custom field the diver picked for the money,
/// Gear used and Custom field choices; null until they pick one.
final siteMapCurrencyChoiceProvider = StateProvider<String?>((ref) => null);
final siteMapGearItemChoiceProvider = StateProvider<String?>((ref) => null);
final siteMapCustomFieldKeyChoiceProvider = StateProvider<String?>(
  (ref) => null,
);

/// The time the 12-month comparison and Last visit read, as a function so
/// each read takes the time afresh. In the dives' own convention: the wall
/// clock written as UTC.
final siteMapClockProvider = Provider<DateTime Function()>((ref) {
  return () {
    final n = DateTime.now();
    return DateTime.utc(n.year, n.month, n.day, n.hour, n.minute, n.second);
  };
});

/// Whether the legend is open where it collapses to a button (a phone's
/// map). Kept here, not in the legend, because the legend leaves the map
/// while a site card is open and would forget it.
final insightsMapLegendOpenProvider = StateProvider<bool>((ref) => false);
