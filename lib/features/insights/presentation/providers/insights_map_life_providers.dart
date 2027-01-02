import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/providers/retain_for.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/map_life_records.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';
import 'package:submersion/features/media/data/repositories/media_library_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/providers/media_library_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';

/// The data of the Insights map's sightings and photo layers (issue
/// #6086), as the map's other providers.

/// The species the diver picked in the Species sightings layer; null is
/// all species. Session only, like the map's other choices.
final mapSightingsSpeciesChoiceProvider = StateProvider<String?>((ref) => null);

/// The species sighted under the Insights filter, most sighted first: the
/// picker's list. The time range does not narrow it, so a picked species
/// stays picked while the slider runs through a month without one.
final mapSightedSpeciesProvider = FutureProvider<List<MapSpeciesCount>>((
  ref,
) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final diverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(mapScopeFilterProvider(MapReadScope.ruler));
  ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter));
  retainFor(ref, const Duration(minutes: 5));
  await awaitInsightsFilterCaches(ref);
  return repository.getMapSightedSpecies(diverId: diverId, filter: filter);
});

/// The picked species while it is still sighted in scope, else null: a
/// choice the filter has emptied falls back to all species, so the layer
/// never shows an empty map for a species the diver can no longer see in
/// the picker.
final mapSightingsSpeciesProvider = FutureProvider<String?>((ref) async {
  final choice = ref.watch(mapSightingsSpeciesChoiceProvider);
  if (choice == null) return null;
  final sighted = await ref.watch(mapSightedSpeciesProvider.future);
  return sighted.any((s) => s.speciesId == choice) ? choice : null;
});

/// The sites with sightings under the Insights filter, for the species in
/// effect.
final mapSightingsProvider = FutureProvider<MapSightings>((ref) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final diverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsMapFilterProvider);
  final speciesId = await ref.watch(mapSightingsSpeciesProvider.future);
  ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter));
  retainFor(ref, const Duration(minutes: 5));
  await awaitInsightsFilterCaches(ref);
  return repository.getMapSightings(
    diverId: diverId,
    filter: filter,
    speciesId: speciesId,
  );
});

/// The photo spots under the Insights filter: the photo library's own
/// placements (so a photo sits where the library's map puts it), narrowed
/// to the dives in scope. The Photos and Photo density layers both read
/// this, so both on cost one read.
final mapPhotosProvider = FutureProvider<MapPhotos>((ref) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final library = ref.watch(mediaLibraryRepositoryProvider);
  final diverId = ref.watch(currentDiverIdProvider);
  final filter = ref.watch(insightsMapFilterProvider);
  ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter));
  ref.invalidateSelfWhen(library.watchMapChanges());
  retainFor(ref, const Duration(minutes: 5));
  await awaitInsightsFilterCaches(ref);
  final scope = await repository.getMapDiveScope(
    diverId: diverId,
    filter: filter,
  );
  final placements = await library.getMapPlacements(diverId: diverId);
  return buildMapPhotos(placements, scope);
});

/// The media items a photo card shows as thumbnails, in the spot's own
/// order, by spot key; for a merged mark's card, by the key of its spots
/// (see mapPhotoSpotsKey) and in the order mergedMapPhotoSpot gives. Read
/// only while a card is open.
// no-tick: rebuilds through mapPhotosProvider, which subscribes to the
// library's map change stream (the media table and its owner links).
final mapPhotoSpotItemsProvider = FutureProvider.autoDispose
    .family<List<MediaItem>, String>((ref, spotKey) async {
      final photos = await ref.watch(mapPhotosProvider.future);
      final spot = mergedMapPhotoSpot(spotsForKey(photos.spots, spotKey));
      if (spot == null) return const [];
      final items = await ref
          .watch(mediaRepositoryProvider)
          .getMediaByIds(spot.sampleIds);
      final byId = {for (final item in items) item.id: item};
      return [for (final id in spot.sampleIds) ?byId[id]];
    });
