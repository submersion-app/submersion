import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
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
}
