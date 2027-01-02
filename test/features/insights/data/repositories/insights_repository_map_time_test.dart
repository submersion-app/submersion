import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/map_compare.dart';
import 'package:submersion/features/insights/domain/map/map_time_range.dart';

import '../../../../helpers/test_database.dart';
import 'map_test_seed.dart';

/// The Insights map's time slider read (issue #6431), on a real database.
void main() {
  late MapTestSeed seed;
  late InsightsRepository repository;
  setUp(() async {
    seed = MapTestSeed(await setUpTestDatabase());
    repository = InsightsRepository();
  });
  tearDown(tearDownTestDatabase);

  DateTime at(int y, int m, int d, [int h = 9, int min = 0]) =>
      DateTime.utc(y, m, d, h, min);

  group('dives per day', () {
    test('one row per day with a dive, earliest first', () async {
      final site = await seed.site();
      await seed.dive(siteId: site, at: at(2024, 5, 2));
      await seed.dive(siteId: site, at: at(2023, 1, 9));
      await seed.dive(siteId: site, at: at(2023, 1, 9, 14));
      expect(await repository.getMapDiveDayCounts(), [
        MapDiveDay(DateTime.utc(2023, 1, 9), 2),
        MapDiveDay(DateTime.utc(2024, 5, 2), 1),
      ]);
    });

    test("the day is the dive's own wall clock day", () async {
      final site = await seed.site();
      await seed.dive(siteId: site, at: at(2023, 1, 31, 23, 30));
      await seed.dive(siteId: site, at: at(2023, 2, 1, 0, 10));
      // Before 1970, where a rounded division would give the next day.
      await seed.dive(siteId: site, at: at(1965, 7, 4, 10));
      expect(
        [for (final d in await repository.getMapDiveDayCounts()) d.day],
        [
          DateTime.utc(1965, 7, 4),
          DateTime.utc(2023, 1, 31),
          DateTime.utc(2023, 2, 1),
        ],
      );
    });

    test('follows the diver, the filter and the statistics scope', () async {
      final me = await seed.diver();
      final other = await seed.diver(name: 'Other');
      final site = await seed.site();
      await seed.dive(
        siteId: site,
        diverId: me,
        at: at(2023, 1, 1),
        maxDepth: 30,
      );
      await seed.dive(
        siteId: site,
        diverId: me,
        at: at(2023, 1, 2),
        maxDepth: 10,
      );
      await seed.dive(siteId: site, diverId: other, at: at(2023, 1, 3));
      await seed.dive(
        siteId: site,
        diverId: me,
        at: at(2023, 1, 4),
        planned: true,
      );
      await seed.dive(
        siteId: site,
        diverId: me,
        at: at(2023, 1, 5),
        excluded: true,
      );
      expect(
        [
          for (final d in await repository.getMapDiveDayCounts(diverId: me))
            d.day.day,
        ],
        [1, 2],
      );
      expect(
        [
          for (final d in await repository.getMapDiveDayCounts(
            diverId: me,
            filter: const DiveFilterState(minDepth: 20),
          ))
            d.day.day,
        ],
        [1],
      );
    });

    test('a dive the map cannot place counts: the slider is about every '
        'dive', () async {
      await seed.dive(siteId: null, at: at(2023, 1, 1));
      final nowhere = await seed.site(lat: null, lon: null);
      await seed.dive(siteId: nowhere, at: at(2023, 1, 1));
      expect((await repository.getMapDiveDayCounts()).single.dives, 2);
    });
  });

  group('two groups by site', () {
    const deep = DiveFilterState(minDepth: 30);
    const shallow = DiveFilterState(maxDepth: 15);

    Future<Map<String, SiteCompareCounts>> compare(
      DiveFilterState first,
      DiveFilterState second, {
      String? diverId,
    }) async => {
      for (final r in await repository.getSiteMapCompare(
        diverId: diverId,
        first: first,
        second: second,
      ))
        r.siteId: r.counts,
    };

    test('a site of either group is there, with what each has dived', () async {
      final wall = await seed.site(name: 'Wall', lat: 12.5, lon: -68.5);
      final reef = await seed.site();
      final middle = await seed.site();
      await seed.dive(siteId: wall, maxDepth: 40);
      await seed.dive(siteId: wall, maxDepth: 35);
      await seed.dive(siteId: wall, maxDepth: 10);
      await seed.dive(siteId: reef, maxDepth: 8);
      await seed.dive(siteId: middle, maxDepth: 20);
      expect(await compare(deep, shallow), {
        wall: const SiteCompareCounts(2, 1, 0),
        reef: const SiteCompareCounts(0, 1, 0),
      });
      final row = (await repository.getSiteMapCompare(
        first: deep,
        second: shallow,
      )).firstWhere((r) => r.siteId == wall);
      expect((row.name, row.latitude, row.longitude), ('Wall', 12.5, -68.5));
    });

    test('a dive in both groups counts for both', () async {
      final site = await seed.site();
      await seed.dive(siteId: site, maxDepth: 40);
      await seed.dive(siteId: site, maxDepth: 25);
      expect(await compare(deep, const DiveFilterState(minDepth: 20)), {
        site: const SiteCompareCounts(1, 2, 1),
      });
    });

    test('a group with no filter is every dive in scope', () async {
      final site = await seed.site();
      await seed.dive(siteId: site, maxDepth: 40);
      await seed.dive(siteId: site, maxDepth: 10);
      await seed.dive(siteId: site, maxDepth: 45, planned: true);
      await seed.dive(siteId: site, maxDepth: 45, excluded: true);
      expect(await compare(const DiveFilterState(), deep), {
        site: const SiteCompareCounts(2, 1, 1),
      });
      expect(await compare(deep, const DiveFilterState()), {
        site: const SiteCompareCounts(1, 2, 1),
      });
    });

    test('both groups are the active diver\'s, at sites the map can '
        'draw', () async {
      final me = await seed.diver();
      final other = await seed.diver(name: 'Other');
      final site = await seed.site();
      final nowhere = await seed.site(lat: null, lon: null);
      final offGlobe = await seed.site(lat: 95, lon: 10);
      await seed.dive(siteId: site, diverId: me, maxDepth: 40);
      await seed.dive(siteId: site, diverId: other, maxDepth: 40);
      await seed.dive(siteId: site, diverId: other, maxDepth: 10);
      for (final at in [nowhere, offGlobe, null]) {
        await seed.dive(siteId: at, diverId: me, maxDepth: 40);
      }
      expect(await compare(deep, shallow, diverId: me), {
        site: const SiteCompareCounts(1, 0, 0),
      });
    });
  });
}
