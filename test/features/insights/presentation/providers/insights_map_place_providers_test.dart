import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/domain/map/map_place_records.dart';
import 'package:submersion/features/insights/presentation/providers/insights_filter_provider.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_place_providers.dart';
import 'package:submersion/features/safety/data/services/emergency_data_service.dart';
import 'package:submersion/features/safety/domain/entities/emergency_info.dart';
import 'package:submersion/features/safety/presentation/providers/emergency_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import '../../data/repositories/map_test_seed.dart';

EmergencyChamber _bundled(String id, {required double lon}) => EmergencyChamber(
  id: id,
  name: 'Chamber $id',
  country: 'BQ',
  phone: '+599-0000',
  latitude: 0,
  longitude: lon,
  capability: ChamberCapability.divingEmergency,
  lastVerified: DateTime.utc(2026, 8),
  isBuiltIn: true,
);

/// The places providers read the real repository for the current diver
/// (issue #6306): some under the Insights filter, some on purpose not.
/// Every widget test overrides them with fixtures, so this is where their
/// own wiring runs.
void main() {
  late MapTestSeed seed;

  setUp(() async {
    seed = MapTestSeed(await setUpTestDatabase());
    // The directory is process-wide: no test here reads the shipped one,
    // and none leaves its own behind.
    EmergencyDataService.setBundledChambersForTesting(const []);
    addTearDown(EmergencyDataService.resetCacheForTesting);
  });

  tearDown(tearDownTestDatabase);

  DateTime day(int d) => DateTime.utc(2025, 3, d, 9);
  const deepOnly = DiveFilterState(minDepth: 20);

  Future<ProviderContainer> containerFor(
    String diverId, {
    AppSettings settings = const AppSettings(),
  }) async {
    final container = ProviderContainer(
      overrides: await getBaseOverrides(
        settingsNotifier: MockSettingsNotifier(settings),
      ),
    );
    addTearDown(container.dispose);
    await container
        .read(currentDiverIdProvider.notifier)
        .setCurrentDiver(diverId);
    return container;
  }

  /// Polls until [read] gives [expected], or gives up: a refresh follows a
  /// table tick, so it is never immediate.
  Future<T> settle<T>(Future<T> Function() read, T expected) async {
    var value = await read();
    for (var i = 0; i < 200 && value != expected; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      value = await read();
    }
    return value;
  }

  test("the diver's dive centers are read with the dives in the "
      'filter', () async {
    final me = await seed.diver();
    final other = await seed.diver(name: 'Other');
    final centre = await seed.diveCentre(name: 'Dive Friends', diverId: me);
    await seed.diveCentre(name: 'Theirs', diverId: other);
    await seed.dive(
      siteId: null,
      diverId: me,
      maxDepth: 30,
      diveCenterId: centre,
    );
    await seed.dive(
      siteId: null,
      diverId: me,
      maxDepth: 10,
      diveCenterId: centre,
    );
    final container = await containerFor(me);
    final sub = container.listen(mapDiveCentresProvider, (_, _) {});
    addTearDown(sub.close);

    final all = await container.read(mapDiveCentresProvider.future);
    expect(all.centres.single.id, centre);
    expect(all.centres.single.name, 'Dive Friends');
    expect(all.centres.single.dives, 2);

    container.read(insightsFilterProvider.notifier).state = deepOnly;

    final narrowed = await container.read(mapDiveCentresProvider.future);
    expect(narrowed.centres.single.dives, 1);
  });

  test('a dive center added while the map is open is drawn', () async {
    final me = await seed.diver();
    await seed.diveCentre(diverId: me);
    final container = await containerFor(me);
    final sub = container.listen(mapDiveCentresProvider, (_, _) {});
    addTearDown(sub.close);
    final before = await container.read(mapDiveCentresProvider.future);
    expect(before.centres, hasLength(1));

    await seed.diveCentre(diverId: me, lat: 25.3, lon: 34.9);

    final count = await settle(
      () async =>
          (await container.read(mapDiveCentresProvider.future)).centres.length,
      2,
    );
    expect(count, 2);
  });

  test('the chambers are the directory without the ones the diver hid, '
      "measured from the diver's sites", () async {
    final me = await seed.diver();
    final site = await seed.site(
      name: 'Home reef',
      diverId: me,
      lat: 0,
      lon: 0,
    );
    await seed.dive(siteId: site, diverId: me);
    EmergencyDataService.setBundledChambersForTesting([
      _bundled('hidden-near', lon: 0.5),
      _bundled('shown-far', lon: 2.2),
    ]);
    final container = await containerFor(
      me,
      settings: const AppSettings(hiddenChamberIds: {'hidden-near'}),
    );
    final sub = container.listen(mapChambersProvider, (_, _) {});
    addTearDown(sub.close);

    final chambers = await container.read(mapChambersProvider.future);
    final only = chambers.chambers.single;
    expect(only.key, 'shown-far');
    expect(only.treatsDivers, isTrue);
    expect(only.nearestSite?.siteId, site);
    expect(chambers.siteCount, 1);
  });

  test("the diver's own chamber joins the directory as soon as it is "
      'added', () async {
    final me = await seed.diver();
    final site = await seed.site(diverId: me, lat: 0, lon: 0);
    await seed.dive(siteId: site, diverId: me);
    EmergencyDataService.setBundledChambersForTesting([
      _bundled('listed', lon: 0.5),
    ]);
    final container = await containerFor(me);
    final sub = container.listen(mapChambersProvider, (_, _) {});
    addTearDown(sub.close);
    final before = await container.read(mapChambersProvider.future);
    expect(before.chambers.map((c) => c.key), ['listed']);

    final mine = await container
        .read(emergencyChamberRepositoryProvider)
        .createChamber(
          name: 'Island clinic',
          country: 'BQ',
          phone: '+599-1111',
          latitude: 0,
          longitude: 0.1,
          diverId: me,
        );

    final count = await settle(
      () async =>
          (await container.read(mapChambersProvider.future)).chambers.length,
      2,
    );
    expect(count, 2);
    final after = await container.read(mapChambersProvider.future);
    final own = after.chambers.firstWhere((c) => c.key == mine.id);
    expect(own.chamber.isBuiltIn, isFalse);
    expect(own.treatsDivers, isTrue);
  });

  test("a site is out of reach by the outer ring of the diver's distance "
      'unit', () async {
    final me = await seed.diver();
    final site = await seed.site(diverId: me, lat: 0, lon: 0);
    await seed.dive(siteId: site, diverId: me);
    // About 245 km east along the equator: inside the 250 km ring, outside
    // the 150 mile one (241 km).
    EmergencyDataService.setBundledChambersForTesting([
      _bundled('edge', lon: 2.2),
    ]);
    final settings = MockSettingsNotifier();
    final container = ProviderContainer(
      overrides: await getBaseOverrides(settingsNotifier: settings),
    );
    addTearDown(container.dispose);
    await container.read(currentDiverIdProvider.notifier).setCurrentDiver(me);
    final sub = container.listen(mapChambersProvider, (_, _) {});
    addTearDown(sub.close);

    final inKm = await container.read(mapChambersProvider.future);
    expect(inKm.sitesBeyond, 0);

    await settings.setDistanceUnit(DistanceUnit.miles);

    final inMiles = await container.read(mapChambersProvider.future);
    expect(inMiles.sitesBeyond, 1);
    // The nearest chamber is drawn all the same: a remote site is never
    // left with nothing.
    expect(inMiles.chambers.single.key, 'edge');
  });

  test('wishes and sites not dived do not follow the filter', () async {
    final me = await seed.diver();
    final wished = await seed.site(name: 'Elphinstone', diverId: me);
    final never = await seed.site(name: 'Never', diverId: me, lat: 13);
    final dived = await seed.site(name: 'Dived', diverId: me, lat: 14);
    await seed.dive(siteId: dived, diverId: me, maxDepth: 10);
    final trip = await seed.trip(
      diverId: me,
      name: 'Red Sea',
      start: day(1),
      end: day(8),
    );
    await seed.wish(trip, wished);
    final container = await containerFor(me);
    final wishSub = container.listen(mapWishesProvider, (_, _) {});
    addTearDown(wishSub.close);
    final undivedSub = container.listen(mapUndivedSitesProvider, (_, _) {});
    addTearDown(undivedSub.close);
    // A filter no dive meets: a wish is about a dive that has not happened,
    // and "not dived" means never.
    container.read(insightsFilterProvider.notifier).state =
        const DiveFilterState(minDepth: 100);

    final wishes = await container.read(mapWishesProvider.future);
    expect(wishes.sites.single.siteId, wished);
    expect(wishes.sites.single.trips.single.name, 'Red Sea');

    final undived = await container.read(mapUndivedSitesProvider.future);
    expect(
      undived.sites.map((s) => s.siteId),
      unorderedEquals([wished, never]),
    );
    expect(undived.sites.firstWhere((s) => s.siteId == wished).wished, isTrue);
  });

  test("a shared library's sites leave the map when the diver leaves the "
      'library', () async {
    final me = await seed.diver();
    final other = await seed.diver(name: 'Other');
    await seed.site(name: 'Theirs', diverId: other, sharedLibraryId: 'lib');
    final membership = await seed.libraryMembership(me, 'lib');
    final container = await containerFor(me);
    final sub = container.listen(mapUndivedSitesProvider, (_, _) {});
    addTearDown(sub.close);
    final before = await container.read(mapUndivedSitesProvider.future);
    expect(before.sites.map((s) => s.name), ['Theirs']);

    // Leaving writes only the membership row: no site changes.
    await (seed.db.delete(
      seed.db.sharedLibraryMemberships,
    )..where((t) => t.id.equals(membership))).go();

    final count = await settle(
      () async =>
          (await container.read(mapUndivedSitesProvider.future)).sites.length,
      0,
    );
    expect(count, 0);
  });

  test('landmarks are those of the sites with a dive in the filter', () async {
    final me = await seed.diver();
    final deepSite = await seed.site(name: 'Wall', diverId: me);
    final shallowSite = await seed.site(name: 'Reef', diverId: me, lat: 13);
    await seed.dive(siteId: deepSite, diverId: me, maxDepth: 30);
    await seed.dive(siteId: shallowSite, diverId: me, maxDepth: 10);
    final onWall = await seed.feature(deepSite, name: 'Anchor');
    await seed.feature(shallowSite, name: 'Mooring', lat: 13.0005);
    final container = await containerFor(me);
    final sub = container.listen(mapLandmarksProvider, (_, _) {});
    addTearDown(sub.close);

    final all = await container.read(mapLandmarksProvider.future);
    expect(all.landmarks, hasLength(2));

    container.read(insightsFilterProvider.notifier).state = deepOnly;

    final narrowed = await container.read(mapLandmarksProvider.future);
    expect(narrowed.landmarks.single.id, onWall);
    expect(narrowed.landmarks.single.siteName, 'Wall');
  });

  test('the layer choices start as the map first shows them', () async {
    final me = await seed.diver();
    final container = await containerFor(me);

    expect(container.read(mapCentreSizeByProvider), MapCentreSizeBy.dives);
    expect(container.read(mapChamberRingsProvider), isTrue);
    expect(container.read(mapLandmarksZoomedInProvider), isFalse);
  });
}
