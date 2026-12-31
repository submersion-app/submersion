import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';

import '../../../../helpers/test_database.dart';
import 'map_test_seed.dart';

void main() {
  late InsightsRepository repository;
  late MapTestSeed seed;

  setUp(() async {
    final db = await setUpTestDatabase();
    repository = InsightsRepository();
    seed = MapTestSeed(db);
  });

  tearDown(tearDownTestDatabase);

  Future<Map<String, SiteMapAggregate>> bySite({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    final rows = await repository.getSiteMapAggregates(
      diverId: diverId,
      filter: filter,
    );
    return {for (final r in rows) r.siteId: r};
  }

  group('getSiteMapAggregates', () {
    test('one row per on-map site, with its name and coordinates', () async {
      final a = await seed.site(name: 'Alpha', lat: 10, lon: 20);
      final b = await seed.site(name: 'Bravo', lat: -5, lon: 179.5);
      for (var i = 0; i < 3; i++) {
        await seed.dive(siteId: a);
      }
      await seed.dive(siteId: b);

      final rows = await bySite();
      expect(rows.keys, unorderedEquals([a, b]));
      expect(rows[a]!.name, 'Alpha');
      expect(rows[a]!.latitude, 10);
      expect(rows[a]!.longitude, 20);
      expect(rows[a]!.values.diveCount, 3);
      expect(rows[b]!.values.diveCount, 1);
      expect(rows[b]!.longitude, 179.5);
    });

    test('sums and counts skip nulls', () async {
      final a = await seed.site();
      await seed.dive(siteId: a, waterTemp: 20, avgDepth: 10);
      await seed.dive(siteId: a, waterTemp: 22);
      await seed.dive(siteId: a);

      final v = (await bySite())[a]!.values;
      expect(v.waterTemperature, const SumCount(42, 2));
      expect(v.averageDepth, const SumCount(10, 1));
      expect(v.rating, SumCount.zero);
    });

    test('the rating sums the dives own ratings', () async {
      final a = await seed.site();
      await seed.dive(siteId: a, rating: 4);
      await seed.dive(siteId: a, rating: 2);

      expect((await bySite())[a]!.values.rating, const SumCount(6, 2));
    });

    test('a stored rating of 0 means unrated and is left out', () async {
      final a = await seed.site();
      await seed.dive(siteId: a, rating: 0);
      await seed.dive(siteId: a, rating: 4);

      expect((await bySite())[a]!.values.rating, const SumCount(4, 1));
    });

    test('deepest is the maximum max depth, or null when none', () async {
      final a = await seed.site();
      final b = await seed.site();
      await seed.dive(siteId: a, maxDepth: 18);
      await seed.dive(siteId: a, maxDepth: 42);
      await seed.dive(siteId: b);

      final rows = await bySite();
      expect(rows[a]!.values.deepestMeters, 42);
      expect(rows[b]!.values.deepestMeters, isNull);
    });

    test('time underwater adds measured runtime', () async {
      final a = await seed.site();
      await seed.dive(siteId: a, runtime: 600);
      await seed.dive(siteId: a, runtime: 900);
      await seed.dive(siteId: a);

      expect((await bySite())[a]!.values.runtimeSeconds, 1500);
    });

    test('planned and excluded dives are left out', () async {
      final a = await seed.site();
      final b = await seed.site();
      await seed.dive(siteId: a);
      await seed.dive(siteId: a, planned: true);
      await seed.dive(siteId: a, excluded: true);
      await seed.dive(siteId: b, planned: true);
      await seed.dive(siteId: b, excluded: true);

      final rows = await bySite();
      expect(rows.keys, [a]);
      expect(rows[a]!.values.diveCount, 1);
    });

    test('another diver\'s dives are left out', () async {
      final me = await seed.diver(name: 'Me');
      final other = await seed.diver(name: 'Other');
      final a = await seed.site();
      final b = await seed.site();
      await seed.dive(siteId: a, diverId: me);
      await seed.dive(siteId: a, diverId: other);
      await seed.dive(siteId: b, diverId: other);

      final rows = await bySite(diverId: me);
      expect(rows.keys, [a]);
      expect(rows[a]!.values.diveCount, 1);
    });

    test('the filter narrows the dives', () async {
      final a = await seed.site();
      final b = await seed.site();
      await seed.dive(siteId: a, maxDepth: 30);
      await seed.dive(siteId: a, maxDepth: 10);
      await seed.dive(siteId: b, maxDepth: 12);

      final rows = await bySite(filter: const DiveFilterState(minDepth: 20));
      expect(rows.keys, [a]);
      expect(rows[a]!.values.diveCount, 1);
    });

    test('a site without usable coordinates is not on the map', () async {
      final good = await seed.site();
      final noLat = await seed.site(lat: null);
      final noLon = await seed.site(lon: null);
      final badLat = await seed.site(lat: 91);
      final badLon = await seed.site(lon: 181);
      for (final s in [good, noLat, noLon, badLat, badLon]) {
        await seed.dive(siteId: s);
      }

      expect((await bySite()).keys, [good]);
    });
  });

  group('getOffMapDiveIds', () {
    test('returns in-scope dives that cannot be drawn', () async {
      final me = await seed.diver();
      final other = await seed.diver();
      final good = await seed.site();
      final noLat = await seed.site(lat: null);
      final badLon = await seed.site(lon: 181);
      await seed.dive(siteId: good, diverId: me);
      final noSite = await seed.dive(siteId: null, diverId: me);
      final atNoLat = await seed.dive(siteId: noLat, diverId: me);
      final atBadLon = await seed.dive(siteId: badLon, diverId: me);
      await seed.dive(siteId: null, diverId: me, planned: true);
      await seed.dive(siteId: null, diverId: me, excluded: true);
      await seed.dive(siteId: null, diverId: other);

      final ids = await repository.getOffMapDiveIds(diverId: me);
      expect(ids, unorderedEquals([noSite, atNoLat, atBadLon]));
    });

    test('the filter narrows them', () async {
      final deep = await seed.dive(siteId: null, maxDepth: 30);
      await seed.dive(siteId: null, maxDepth: 5);

      final ids = await repository.getOffMapDiveIds(
        filter: const DiveFilterState(minDepth: 20),
      );
      expect(ids, [deep]);
    });
  });

  group('getSiteMapDiveIds', () {
    test('returns that site\'s in-scope dives only', () async {
      final me = await seed.diver();
      final other = await seed.diver();
      final a = await seed.site();
      final b = await seed.site();
      final d1 = await seed.dive(siteId: a, diverId: me, maxDepth: 25);
      await seed.dive(siteId: a, diverId: me, maxDepth: 5);
      await seed.dive(siteId: a, diverId: me, planned: true);
      await seed.dive(siteId: a, diverId: other, maxDepth: 25);
      await seed.dive(siteId: b, diverId: me, maxDepth: 25);

      final ids = await repository.getSiteMapDiveIds(
        siteId: a,
        diverId: me,
        filter: const DiveFilterState(minDepth: 20),
      );
      expect(ids, [d1]);
    });
  });
}
