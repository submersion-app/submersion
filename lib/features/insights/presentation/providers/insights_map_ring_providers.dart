import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/providers/retain_for.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/map_ring_records.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';

/// The data of the Insights map's Seasons and Buddies layers (issue
/// #6412), as the map's other providers: each follows the Insights filter
/// and the diver, stays alive five minutes and waits for the filter's
/// caches. Each is read for the id the Sites layer reads with, so a ring's
/// counts are about the same dives as the bubble it surrounds.

/// [value] as the map may show it: only a result read for the diver now
/// active, [current]. A provider keeps its last value while it re-reads and
/// after a failed read, so without this a ring would show the previous
/// diver's dives. [diverOf] is the diver a result was read for.
AsyncValue<T> mapShownFor<T>(
  AsyncValue<T> value,
  String? Function(T data) diverOf,
  String? current,
) {
  if (value.hasValue && diverOf(value.requireValue) == current) return value;
  return value.hasError
      ? AsyncError(value.error!, value.stackTrace ?? StackTrace.empty)
      : const AsyncLoading();
}

/// Each site's dives by month. Show [mapSeasonsShownProvider], never this.
final mapSeasonsProvider = FutureProvider<MapSeasons>((ref) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final diverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsMapFilterProvider);
  ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter));
  retainFor(ref, const Duration(minutes: 5));
  await awaitInsightsFilterCaches(ref);
  return MapSeasons(
    diverId: diverId,
    bySite: await repository.getMapSiteMonths(diverId: diverId, filter: filter),
  );
});

/// [mapSeasonsProvider] for the active diver only ([mapShownFor]).
final mapSeasonsShownProvider = Provider<AsyncValue<MapSeasons>>(
  (ref) => mapShownFor(
    ref.watch(mapSeasonsProvider),
    (data) => data.diverId,
    ref.watch(currentDiverIdProvider),
  ),
);

/// The sites the Seasons layer draws a ring at.
final mapSeasonsDrawnProvider = Provider<Set<String>>((ref) {
  final data = ref.watch(mapSeasonsShownProvider).value;
  return {
    if (data != null)
      for (final MapEntry(:key, :value) in data.bySite.entries)
        if (monthsWithDives(value) > 0) key,
  };
});

/// Who each site's dives were with. Show [mapBuddiesShownProvider], never
/// this.
final mapBuddiesProvider = FutureProvider<MapBuddies>(
  (ref) => _readBuddies(ref, MapReadScope.shown),
);

/// As [mapBuddiesProvider], over the whole time track.
final mapTrackBuddiesProvider = FutureProvider<MapBuddies>(
  (ref) => _readBuddies(ref, MapReadScope.ruler),
);

Future<MapBuddies> _readBuddies(Ref ref, MapReadScope scope) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final diverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(mapScopeFilterProvider(scope));
  ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter));
  retainFor(ref, const Duration(minutes: 5));
  await awaitInsightsFilterCaches(ref);
  return repository.getMapBuddies(diverId: diverId, filter: filter);
}

/// [mapBuddiesProvider] for the active diver only ([mapShownFor]).
///
/// While the time range is narrowed the list of buddies is the whole
/// track's: it is what the picker offers and what gives each buddy a
/// color, and neither may change because time moved.
final mapBuddiesShownProvider = Provider<AsyncValue<MapBuddies>>((ref) {
  final current = ref.watch(currentDiverIdProvider);
  final shown = mapShownFor(
    ref.watch(mapBuddiesProvider),
    (data) => data.diverId,
    current,
  );
  if (ref.watch(mapRulerScopeProvider) == MapReadScope.shown) return shown;
  final track = mapShownFor(
    ref.watch(mapTrackBuddiesProvider),
    (data) => data.diverId,
    current,
  );
  final data = shown.value;
  final list = track.value?.buddies;
  if (data == null) return shown;
  if (list == null) return track;
  return AsyncData(data.withBuddies(list));
});

/// The buddy the diver picked in the Buddies layer; null is all buddies.
/// Session only, like the map's other choices. A buddy belongs to a diver,
/// so switching divers starts again from all buddies.
final mapBuddyChoiceProvider = StateProvider<String?>((ref) {
  ref.watch(currentDiverIdProvider);
  return null;
});

/// The picked buddy while they are on the map, else null: a choice the
/// filter has emptied falls back to all buddies, so the layer never shows
/// an empty map for a buddy who is no longer in the picker.
final mapBuddyPickedProvider = Provider<String?>((ref) {
  final choice = ref.watch(mapBuddyChoiceProvider);
  if (choice == null) return null;
  final buddies = ref.watch(mapBuddiesShownProvider).value?.buddies;
  return buddies != null && buddies.any((b) => b.id == choice) ? choice : null;
});

/// The sites the Buddies layer draws a ring at, for the picked buddy when
/// there is one.
final mapBuddiesDrawnProvider = Provider<Set<String>>((ref) {
  final data = ref.watch(mapBuddiesShownProvider).value;
  final picked = ref.watch(mapBuddyPickedProvider);
  return {
    if (data != null)
      for (final MapEntry(:key, :value) in data.bySite.entries)
        if (value.drawsFor(picked)) key,
  };
});
