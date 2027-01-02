import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/insights/domain/map/map_life_records.dart';
import 'package:submersion/features/insights/domain/map/map_time_range.dart';
import 'package:submersion/features/insights/presentation/providers/insights_filter_provider.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_life_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import '../../data/repositories/map_test_seed.dart';

/// The sightings and photo providers read the real repositories under the
/// Insights filter (issue #6086). Every widget test overrides them with
/// fixtures, so this is where their own wiring runs.
void main() {
  late MapTestSeed seed;
  late ProviderContainer container;
  var photoCount = 0;

  setUp(() async {
    seed = MapTestSeed(await setUpTestDatabase());
    container = ProviderContainer(overrides: (await getBaseOverrides()).cast());
    photoCount = 0;
  });

  tearDown(() async {
    container.dispose();
    await tearDownTestDatabase();
  });

  final taken = DateTime.utc(2025, 3, 10, 9);

  Future<String> photo(String diveId) async {
    final saved = await MediaRepository().createMedia(
      MediaItem(
        id: '',
        diveId: diveId,
        filePath: p.join('photos', 'p${photoCount++}.jpg'),
        mediaType: MediaType.photo,
        takenAt: taken,
        createdAt: taken,
        updatedAt: taken,
      ),
    );
    return saved.id;
  }

  group('sightings', () {
    late String wall, reef, turtle, tarpon;

    setUp(() async {
      wall = await seed.site(name: 'Wall', lat: 12.1, lon: -68.3);
      reef = await seed.site(name: 'Reef', lat: 12.4, lon: -68.6);
      turtle = await seed.species('Turtle');
      tarpon = await seed.species('Tarpon');
      final onWall = await seed.dive(siteId: wall);
      final onReef = await seed.dive(siteId: reef);
      await seed.sighting(onWall, turtle);
      await seed.sighting(onWall, tarpon);
      await seed.sighting(onReef, tarpon);
    });

    test('with no species picked every sighting is drawn, and the picker '
        'lists the species most sighted first', () async {
      final species = await container.read(mapSightedSpeciesProvider.future);
      expect([for (final s in species) s.name], ['Tarpon', 'Turtle']);

      expect(await container.read(mapSightingsSpeciesProvider.future), isNull);
      final sightings = await container.read(mapSightingsProvider.future);
      expect(
        {for (final s in sightings.sites) s.siteId: s.sightings},
        {wall: 2, reef: 1},
      );
    });

    test('a picked species narrows the sites', () async {
      container.read(mapSightingsSpeciesChoiceProvider.notifier).state = turtle;

      expect(await container.read(mapSightingsSpeciesProvider.future), turtle);
      final sightings = await container.read(mapSightingsProvider.future);
      expect(sightings.sites.single.siteId, wall);
      expect(sightings.sites.single.sightings, 1);
    });

    test('a picked species stays picked through a stretch of time without '
        'it', () async {
      final sub = container.listen(mapSightingsProvider, (_, _) {});
      addTearDown(sub.close);
      container.read(mapSightingsSpeciesChoiceProvider.notifier).state = turtle;
      container.read(insightsMapTimeRangeProvider.notifier).state =
          MapTimeRange(DateTime.utc(1999), DateTime.utc(1999, 12, 31));

      expect(await container.read(mapSightingsSpeciesProvider.future), turtle);
      expect(
        (await container.read(mapSightingsProvider.future)).sites,
        isEmpty,
      );
    });

    test('a picked species the filter has emptied falls back to all '
        'species', () async {
      final unseen = await seed.species('Frogfish');
      container.read(mapSightingsSpeciesChoiceProvider.notifier).state = unseen;

      expect(await container.read(mapSightingsSpeciesProvider.future), isNull);
      final sightings = await container.read(mapSightingsProvider.future);
      expect(sightings.sites, hasLength(2));
    });
  });

  group('photos', () {
    test("a photo sits at its dive's site, and the filter keeps only the "
        'spots of dives in scope', () async {
      final wall = await seed.site(lat: 12.1, lon: -68.3);
      final reef = await seed.site(lat: 12.4, lon: -68.6);
      final deep = await seed.dive(siteId: wall, maxDepth: 30);
      final shallow = await seed.dive(siteId: reef, maxDepth: 10);
      await photo(deep);
      await photo(shallow);
      final sub = container.listen(mapPhotosProvider, (_, _) {});
      addTearDown(sub.close);

      final all = await container.read(mapPhotosProvider.future);
      expect(
        {for (final s in all.spots) s.position},
        {const LatLng(12.1, -68.3), const LatLng(12.4, -68.6)},
      );

      container.read(insightsFilterProvider.notifier).state =
          const DiveFilterState(minDepth: 20);

      final narrowed = await container.read(mapPhotosProvider.future);
      expect(narrowed.spots.single.position, const LatLng(12.1, -68.3));
      expect(narrowed.spots.single.diveIds, {deep});
    });

    test("a spot's card items are its photos, and an unknown spot has "
        'none', () async {
      final site = await seed.site(lat: 12.1, lon: -68.3);
      final dive = await seed.dive(siteId: site);
      final first = await photo(dive);
      final second = await photo(dive);

      final spot = (await container.read(
        mapPhotosProvider.future,
      )).spots.single;
      expect(spot.count, 2);
      final shown = container.listen(
        mapPhotoSpotItemsProvider(spot.key),
        (_, _) {},
      );
      addTearDown(shown.close);
      final items = await container.read(
        mapPhotoSpotItemsProvider(spot.key).future,
      );
      expect([for (final item in items) item.id], spot.sampleIds);
      expect({for (final item in items) item.id}, {first, second});

      final gone = container.listen(
        mapPhotoSpotItemsProvider('nowhere'),
        (_, _) {},
      );
      addTearDown(gone.close);
      expect(
        await container.read(mapPhotoSpotItemsProvider('nowhere').future),
        isEmpty,
      );
    });

    test("several spots' card items are the photos of them all", () async {
      final wall = await seed.site(lat: 12.1, lon: -68.3);
      final reef = await seed.site(lat: 12.4, lon: -68.6);
      final onWall = await photo(await seed.dive(siteId: wall));
      final onReef = await photo(await seed.dive(siteId: reef));

      final spots = (await container.read(mapPhotosProvider.future)).spots;
      expect(spots, hasLength(2));
      final key = mapPhotoSpotsKey([for (final s in spots) s.key]);
      final shown = container.listen(mapPhotoSpotItemsProvider(key), (_, _) {});
      addTearDown(shown.close);
      final items = await container.read(mapPhotoSpotItemsProvider(key).future);
      expect({for (final item in items) item.id}, {onWall, onReef});
    });
  });
}
