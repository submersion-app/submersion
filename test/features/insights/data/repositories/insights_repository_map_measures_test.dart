import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';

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

  test('aggregates carry first and last dive dates', () async {
    final s = await seed.site();
    await seed.dive(siteId: s, at: DateTime.utc(2019, 5, 2));
    await seed.dive(siteId: s, at: DateTime.utc(2024, 8, 9));
    await seed.dive(siteId: s, at: DateTime.utc(2021, 1, 1));

    final rows = await repository.getSiteMapAggregates();
    expect(rows.single.values.firstDive, DateTime.utc(2019, 5, 2));
    expect(rows.single.values.lastDive, DateTime.utc(2024, 8, 9));
  });

  test('species are distinct per site and follow the filter', () async {
    final s = await seed.site();
    final other = await seed.site();
    final grouper = await seed.species('Grouper');
    final turtle = await seed.species('Turtle');
    final shark = await seed.species('Shark');
    final d1 = await seed.dive(siteId: s);
    final d2 = await seed.dive(siteId: s);
    final excluded = await seed.dive(siteId: s, excluded: true);
    final d3 = await seed.dive(siteId: other);
    await seed.sighting(d1, grouper);
    await seed.sighting(d2, grouper);
    await seed.sighting(d2, turtle);
    await seed.sighting(excluded, shark);
    await seed.sighting(d3, shark);

    final species = await repository.getSiteMapSpecies();
    expect(species[s], {grouper, turtle});
    expect(species[other], {shark});
  });

  group('year change', () {
    final now = DateTime.utc(2026, 12, 18, 12);

    test('counts the last 12 months and the 12 before', () async {
      final s = await seed.site();
      for (final at in [
        DateTime.utc(2026, 6, 1), // recent
        DateTime.utc(2025, 12, 19), // recent
        DateTime.utc(2025, 12, 17), // prior
        DateTime.utc(2024, 12, 19), // prior
        DateTime.utc(2024, 12, 17), // neither
      ]) {
        await seed.dive(siteId: s, at: at);
      }
      final change = await repository.getSiteMapYearChange(now: now);
      expect(change[s], (recent: 2, prior: 2));
    });

    test("ignores the filter's date range but keeps its other parts", () async {
      final kept = await seed.site();
      final dropped = await seed.site();
      await seed.dive(siteId: kept, at: DateTime.utc(2026, 3, 1));
      await seed.dive(siteId: kept, at: DateTime.utc(2025, 3, 1));
      await seed.dive(siteId: dropped, at: DateTime.utc(2025, 3, 1));

      final change = await repository.getSiteMapYearChange(
        now: now,
        filter: DiveFilterState(
          startDate: DateTime.utc(2026, 1, 1),
          siteIds: [kept],
        ),
      );
      expect(change[kept], (recent: 1, prior: 1));
      expect(change.containsKey(dropped), isFalse);
    });

    test('leaves out sites with no dives in either period', () async {
      final s = await seed.site();
      await seed.dive(siteId: s, at: DateTime.utc(2010, 1, 1));
      final change = await repository.getSiteMapYearChange(now: now);
      expect(change, isEmpty);
    });
  });
}
