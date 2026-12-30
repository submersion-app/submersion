import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/providers/retain_for.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/map_chamber_records.dart';
import 'package:submersion/features/insights/domain/map/map_place_records.dart';
import 'package:submersion/features/insights/presentation/providers/insights_filter_provider.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';
import 'package:submersion/features/safety/data/services/emergency_data_service.dart';
import 'package:submersion/features/safety/presentation/providers/emergency_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// The data of the Insights map's places layers (issue #6306), as the
/// map's other providers. The tables behind them are not among those
/// Insights follows, so each also ticks on the layers' own change stream.
/// A layer that ignores the Insights filter does not watch it, so changing
/// the filter costs that layer nothing.

/// What a dive centre's mark is sized by. Session only.
final mapCentreSizeByProvider = StateProvider<MapCentreSizeBy>(
  (ref) => MapCentreSizeBy.dives,
);

/// The diver's dive centres with their dives and gas fills under the
/// Insights filter.
final mapDiveCentresProvider = FutureProvider<MapDiveCentres>((ref) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final diverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter));
  ref.invalidateSelfWhen(repository.watchMapPlaceChanges());
  retainFor(ref, const Duration(minutes: 5));
  await awaitInsightsFilterCaches(ref);
  return repository.getMapDiveCentres(diverId: diverId, filter: filter);
});

/// Whether the Emergency chambers layer draws its distance rings. Session
/// only.
final mapChamberRingsProvider = StateProvider<bool>((ref) => true);

/// The chambers to draw for the diver's sites: the emergency card's own
/// list (the bundled directory without the entries the diver hid, plus the
/// ones they added), measured against the sites they have a stake in.
///
/// It reads through what the card and the directory use, so hiding a
/// chamber there removes it here. It does not watch the Insights filter:
/// where a chamber is does not depend on which dives are in view.
final mapChambersProvider = FutureProvider<MapChambers>((ref) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final chamberRepository = ref.watch(emergencyChamberRepositoryProvider);
  final diverId = ref.watch(currentDiverIdProvider);
  final hidden = ref.watch(settingsProvider.select((s) => s.hiddenChamberIds));
  final unit = ref.watch(settingsProvider.select((s) => s.distanceUnit));
  // Dives, sites and trips; wishes and hidden sites; the diver's chambers.
  ref.invalidateSelfWhen(repository.watchInsightsChanges());
  ref.invalidateSelfWhen(repository.watchMapPlaceChanges());
  ref.invalidateSelfWhen(chamberRepository.watchChanges());
  retainFor(ref, const Duration(minutes: 5));
  final bundled = await EmergencyDataService.loadBundledChambers();
  final own = await chamberRepository.getUserChambers(diverId: diverId);
  final sites = await repository.getMapChamberSites(diverId: diverId);
  return selectMapChambers(
    chambers: [...own, ...bundled.where((c) => !hidden.contains(c.id))],
    sites: sites,
    outerMeters: chamberRingMeters(unit).last,
  );
});

/// The sites with a wish that still stands. A wish is about a dive that
/// has not happened, so the Insights filter does not apply.
final mapWishesProvider = FutureProvider<MapWishes>((ref) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final diverId = ref.watch(currentDiverIdProvider);
  ref.invalidateSelfWhen(repository.watchInsightsChanges());
  ref.invalidateSelfWhen(repository.watchMapPlaceChanges());
  retainFor(ref, const Duration(minutes: 5));
  return repository.getMapWishes(diverId: diverId);
});

/// The library sites the diver has not dived. "Not dived" means never, so
/// the Insights filter does not apply.
final mapUndivedSitesProvider = FutureProvider<List<MapUndivedSite>>((
  ref,
) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final diverId = ref.watch(currentDiverIdProvider);
  ref.invalidateSelfWhen(repository.watchInsightsChanges());
  ref.invalidateSelfWhen(repository.watchMapPlaceChanges());
  retainFor(ref, const Duration(minutes: 5));
  return repository.getMapUndivedSites(diverId: diverId);
});

/// The features marked on the sites in scope: with a filter, the sites
/// with a dive in it; with none, every site the diver can see.
final mapLandmarksProvider = FutureProvider<List<MapLandmark>>((ref) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final diverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsFilterProvider);
  ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter));
  ref.invalidateSelfWhen(repository.watchMapPlaceChanges());
  retainFor(ref, const Duration(minutes: 5));
  await awaitInsightsFilterCaches(ref);
  return repository.getMapLandmarks(diverId: diverId, filter: filter);
});

/// Whether the map is zoomed in far enough to draw landmarks. The legend
/// sits outside the map and cannot read its camera, so the layer's map
/// widget reports this as the zoom crosses the line.
final mapLandmarksZoomedInProvider = StateProvider<bool>((ref) => false);
