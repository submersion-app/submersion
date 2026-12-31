import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';

import '../../../../helpers/test_database.dart';
import 'map_test_seed.dart';

void main() {
  late InsightsRepository repository;
  late MapTestSeed seed;
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = InsightsRepository();
    seed = MapTestSeed(db);
  });

  tearDown(tearDownTestDatabase);

  DateTime day(int d) => DateTime.utc(2025, 3, d, 9);

  group('getMapSightings', () {
    test('a site carries its sightings, dives and species', () async {
      final site = await seed.site(name: 'Salt Pier', lat: 12.08, lon: -68.28);
      final turtle = await seed.species('Hawksbill Turtle');
      final tarpon = await seed.species('Tarpon');
      final a = await seed.dive(siteId: site);
      final b = await seed.dive(siteId: site);
      await seed.dive(siteId: site); // no sightings
      await seed.sighting(a, turtle);
      await seed.sighting(a, tarpon);
      await seed.sighting(b, turtle);

      final result = await repository.getMapSightings();
      final mapped = result.sites.single;
      expect(mapped.siteId, site);
      expect(mapped.name, 'Salt Pier');
      expect(mapped.position, const LatLng(12.08, -68.28));
      expect(mapped.sightings, 3);
      expect(mapped.dives, 2);
      expect(mapped.speciesCount, 2);
      expect(
        [for (final s in mapped.top) (s.name, s.sightings)],
        [('Hawksbill Turtle', 2), ('Tarpon', 1)],
      );
      expect(result.unplaced, 0);
    });

    test('a species logged twice on one dive is one sighting, and the '
        'count of animals does not multiply it', () async {
      final site = await seed.site();
      final turtle = await seed.species('Hawksbill Turtle');
      final dive = await seed.dive(siteId: site);
      await seed.sighting(dive, turtle);
      await seed.sighting(dive, turtle);
      // Forty animals in one sighting.
      await db
          .into(db.sightings)
          .insert(
            SightingsCompanion(
              id: const Value('many'),
              diveId: Value(dive),
              speciesId: Value(turtle),
              count: const Value(40),
            ),
          );

      final mapped = (await repository.getMapSightings()).sites.single;
      expect(mapped.sightings, 1);
      expect(mapped.top.single.sightings, 1);
    });

    test('top species are ordered by sightings then name, five at '
        'most', () async {
      final site = await seed.site();
      final names = ['Eel', 'Barracuda', 'Angelfish', 'Grouper', 'Wrasse'];
      final ids = <String, String>{
        for (final n in [...names, 'Frogfish', 'Turtle'])
          n: await seed.species(n),
      };
      // Turtle on three dives, Frogfish on two, the rest on one each.
      for (var i = 0; i < 3; i++) {
        final dive = await seed.dive(siteId: site);
        await seed.sighting(dive, ids['Turtle']!);
        if (i < 2) await seed.sighting(dive, ids['Frogfish']!);
        if (i == 0) {
          for (final n in names) {
            await seed.sighting(dive, ids[n]!);
          }
        }
      }

      final mapped = (await repository.getMapSightings()).sites.single;
      expect(mapped.speciesCount, 7);
      expect(
        [for (final s in mapped.top) s.name],
        ['Turtle', 'Frogfish', 'Angelfish', 'Barracuda', 'Eel'],
      );
    });

    test('a picked species narrows sites, counts and dives', () async {
      final a = await seed.site(name: 'A');
      final b = await seed.site(name: 'B');
      final turtle = await seed.species('Turtle');
      final tarpon = await seed.species('Tarpon');
      final a1 = await seed.dive(siteId: a);
      final a2 = await seed.dive(siteId: a);
      final b1 = await seed.dive(siteId: b);
      await seed.sighting(a1, turtle);
      await seed.sighting(a1, tarpon);
      await seed.sighting(a2, tarpon);
      await seed.sighting(b1, tarpon);

      final result = await repository.getMapSightings(speciesId: turtle);
      final mapped = result.sites.single;
      expect(mapped.siteId, a);
      expect(mapped.sightings, 1);
      expect(mapped.dives, 1);
      expect(mapped.speciesCount, 1);
      expect(mapped.top.single.name, 'Turtle');
    });

    test('a group is a sighting and not a species, and is listed after '
        'the species', () async {
      final site = await seed.site();
      final turtles = await seed.species('Turtle', isGroup: true);
      final tarpon = await seed.species('Tarpon');
      final a = await seed.dive(siteId: site);
      final b = await seed.dive(siteId: site);
      await seed.sighting(a, turtles);
      await seed.sighting(b, turtles);
      await seed.sighting(a, tarpon);

      final mapped = (await repository.getMapSightings()).sites.single;
      expect(mapped.sightings, 3);
      expect(mapped.speciesCount, 1);
      expect(mapped.groupCount, 1);
      expect([for (final s in mapped.top) s.name], ['Tarpon', 'Turtle']);

      final picked = (await repository.getMapSightings(
        speciesId: turtles,
      )).sites.single;
      expect(picked.sightings, 2);
      expect(picked.top.single.name, 'Turtle');
    });

    test('sightings on a dive with no drawable site count as '
        'unplaced', () async {
      final turtle = await seed.species('Turtle');
      final tarpon = await seed.species('Tarpon');
      final noSite = await seed.dive(siteId: null);
      final wild = await seed.dive(siteId: await seed.site(lat: 95, lon: 10));
      await seed.sighting(noSite, turtle);
      await seed.sighting(noSite, tarpon);
      await seed.sighting(wild, turtle);

      final result = await repository.getMapSightings();
      expect(result.sites, isEmpty);
      expect(result.unplaced, 3);
    });

    test("planned, excluded and another diver's dives add nothing", () async {
      final me = await seed.diver();
      final other = await seed.diver(name: 'Other');
      final site = await seed.site();
      final turtle = await seed.species('Turtle');
      final mine = await seed.dive(siteId: site, diverId: me);
      await seed.sighting(mine, turtle);
      for (final dive in [
        await seed.dive(siteId: site, diverId: other),
        await seed.dive(siteId: site, diverId: me, planned: true),
        await seed.dive(siteId: site, diverId: me, excluded: true),
      ]) {
        await seed.sighting(dive, turtle);
      }

      final mapped = (await repository.getMapSightings(diverId: me)).sites;
      expect(mapped.single.sightings, 1);
      expect(mapped.single.dives, 1);
    });

    test('the filter narrows it', () async {
      final site = await seed.site();
      final turtle = await seed.species('Turtle');
      await seed.sighting(await seed.dive(siteId: site, at: day(2)), turtle);
      await seed.sighting(await seed.dive(siteId: site, at: day(20)), turtle);

      final mapped = (await repository.getMapSightings(
        filter: DiveFilterState(startDate: day(1), endDate: day(5)),
      )).sites;
      expect(mapped.single.sightings, 1);
    });
  });

  group('getMapSightedSpecies', () {
    test('lists groups after the species, however often seen', () async {
      final turtles = await seed.species('Turtle', isGroup: true);
      final tarpon = await seed.species('Tarpon');
      final a = await seed.dive(siteId: null);
      await seed.sighting(a, turtles);
      await seed.sighting(await seed.dive(siteId: null), turtles);
      await seed.sighting(a, tarpon);

      final species = await repository.getMapSightedSpecies();
      expect(
        [for (final s in species) (s.name, s.sightings)],
        [('Tarpon', 1), ('Turtle', 2)],
      );
    });

    test('lists only species sighted in scope, most sighted first, then '
        'by name', () async {
      final site = await seed.site();
      final turtle = await seed.species('Turtle');
      final eel = await seed.species('Eel');
      final barracuda = await seed.species('Barracuda');
      await seed.species('Never seen');
      final later = await seed.species('Seen later');
      final first = await seed.dive(siteId: site, at: day(2));
      final second = await seed.dive(siteId: null, at: day(3));
      await seed.sighting(first, turtle);
      await seed.sighting(second, turtle);
      await seed.sighting(first, eel);
      await seed.sighting(first, barracuda);
      await seed.sighting(await seed.dive(siteId: site, at: day(20)), later);

      final species = await repository.getMapSightedSpecies(
        filter: DiveFilterState(startDate: day(1), endDate: day(5)),
      );
      expect(
        [for (final s in species) (s.name, s.sightings)],
        [('Turtle', 2), ('Barracuda', 1), ('Eel', 1)],
      );
    });
  });

  group('getMapSightingDiveIds', () {
    test('returns the counted dives, newest first, for all species or '
        'one', () async {
      final site = await seed.site();
      final elsewhere = await seed.site();
      final turtle = await seed.species('Turtle');
      final tarpon = await seed.species('Tarpon');
      final older = await seed.dive(siteId: site, at: day(2));
      final newer = await seed.dive(siteId: site, at: day(4));
      await seed.dive(siteId: site, at: day(5)); // no sighting
      final away = await seed.dive(siteId: elsewhere, at: day(6));
      await seed.sighting(older, turtle);
      await seed.sighting(newer, tarpon);
      await seed.sighting(away, turtle);

      expect(await repository.getMapSightingDiveIds(siteId: site), [
        newer,
        older,
      ]);
      expect(
        await repository.getMapSightingDiveIds(siteId: site, speciesId: turtle),
        [older],
      );
    });
  });

  group('in-scope dive ids', () {
    test('getMapDiveScope holds the dives that count, and says whether a '
        'filter narrowed them', () async {
      final me = await seed.diver();
      final other = await seed.diver(name: 'Other');
      final early = await seed.dive(siteId: null, diverId: me, at: day(2));
      final late = await seed.dive(siteId: null, diverId: me, at: day(20));
      await seed.dive(siteId: null, diverId: other, at: day(2));
      await seed.dive(siteId: null, diverId: me, at: day(3), planned: true);
      await seed.dive(siteId: null, diverId: me, at: day(3), excluded: true);

      final open = await repository.getMapDiveScope(diverId: me);
      expect(open.filtered, isFalse);
      // Planned, excluded and another diver's dives are never in scope.
      expect(open.diveIds, {early, late});

      final narrowed = await repository.getMapDiveScope(
        diverId: me,
        filter: DiveFilterState(startDate: day(1), endDate: day(5)),
      );
      expect(narrowed.filtered, isTrue);
      expect(narrowed.diveIds, {early});
    });

    test('getInScopeDiveIdsAmong drops excluded and filtered-out dives, '
        'newest first', () async {
      final older = await seed.dive(siteId: null, at: day(2));
      final newer = await seed.dive(siteId: null, at: day(4));
      final late = await seed.dive(siteId: null, at: day(20));
      final excluded = await seed.dive(
        siteId: null,
        at: day(3),
        excluded: true,
      );
      final unasked = await seed.dive(siteId: null, at: day(3));

      final ids = await repository.getInScopeDiveIdsAmong([
        older,
        newer,
        late,
        excluded,
      ], filter: DiveFilterState(startDate: day(1), endDate: day(5)));
      expect(ids, [newer, older]);
      expect(ids, isNot(contains(unasked)));
      expect(await repository.getInScopeDiveIdsAmong(const []), isEmpty);
    });
  });
}
