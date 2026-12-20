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

  test('gear dives count dives that used the item', () async {
    final s = await seed.site();
    final other = await seed.site();
    final reg = await seed.equipment('Regulator');
    final d1 = await seed.dive(siteId: s);
    await seed.dive(siteId: s);
    final d3 = await seed.dive(siteId: other);
    await seed.gear(d1, reg);
    await seed.gear(d3, reg);

    final dives = await repository.getSiteMapGearDives(equipmentId: reg);
    expect(dives, {s: 1, other: 1});
  });

  test('gear items rank by dives', () async {
    final s = await seed.site();
    final reg = await seed.equipment('Regulator');
    final fins = await seed.equipment('Fins');
    final d1 = await seed.dive(siteId: s);
    final d2 = await seed.dive(siteId: s);
    await seed.gear(d1, reg);
    await seed.gear(d1, fins);
    await seed.gear(d2, fins);
    final offMap = await seed.dive(siteId: null);
    await seed.gear(offMap, reg);

    final items = await repository.getSiteMapGearItems();
    expect(items, [
      (id: fins, name: 'Fins', dives: 2),
      (id: reg, name: 'Regulator', dives: 1),
    ]);
  });

  test('custom field keys skip blank values', () async {
    final s = await seed.site();
    final d1 = await seed.dive(siteId: s);
    final d2 = await seed.dive(siteId: s);
    await seed.customField(d1, 'Boat', 'Nautilus');
    await seed.customField(d2, 'Boat', 'Aggressor');
    await seed.customField(d1, 'Guide', '   ');

    final keys = await repository.getSiteMapCustomFieldKeys();
    expect(keys, [(key: 'Boat', dives: 2)]);
  });

  test(
    'money dives keep excluded dives and drop planned and draft ones',
    () async {
      final s = await seed.site();
      final t = await seed.trip();
      final kept = await seed.dive(siteId: s, tripId: t);
      final excluded = await seed.dive(siteId: s, excluded: true);
      await seed.dive(siteId: s, planned: true);
      await seed.dive(siteId: s, draft: true);
      await seed.dive(siteId: null);

      final dives = await repository.getSiteMapMoneyDives();
      expect(
        dives,
        unorderedEquals([
          (diveId: kept, siteId: s, tripId: t),
          (diveId: excluded, siteId: s, tripId: null),
        ]),
      );
    },
  );

  group('whether there is money on the map', () {
    Future<void> setCost(String diveId, double cost) => seed.db.customStatement(
      "UPDATE dives SET cost = $cost WHERE id = '$diveId'",
    );

    test('a cost on a dive the map cannot draw does not count', () async {
      final diver = await seed.diver();
      final offMap = await seed.site(lat: null, lon: null);
      final d = await seed.dive(siteId: offMap, diverId: diver);
      await setCost(d, 40);
      expect(await repository.getSiteMapHasMoney(diverId: diver), isFalse);
    });

    test('a cost at a site with no bubble does not count, until the site '
        'has a counted dive', () async {
      final diver = await seed.diver();
      final s = await seed.site();
      final d = await seed.dive(siteId: s, diverId: diver, excluded: true);
      await setCost(d, 40);
      expect(await repository.getSiteMapHasMoney(diverId: diver), isFalse);
      await seed.dive(siteId: s, diverId: diver);
      expect(await repository.getSiteMapHasMoney(diverId: diver), isTrue);
    });

    test('a cost the filter leaves out does not count', () async {
      final diver = await seed.diver();
      final s = await seed.site();
      final d = await seed.dive(siteId: s, diverId: diver, maxDepth: 10);
      await setCost(d, 40);
      expect(await repository.getSiteMapHasMoney(diverId: diver), isTrue);
      expect(
        await repository.getSiteMapHasMoney(
          diverId: diver,
          filter: const DiveFilterState(minDepth: 30),
        ),
        isFalse,
      );
    });

    test('a paid trip line counts through an on-map dive on that trip, or on '
        'a side trip of it', () async {
      final diver = await seed.diver();
      final s = await seed.site();
      final t = await seed.trip();
      await seed.db.customStatement(
        "INSERT INTO trip_costs (id, trip_id, diver_id, kind, description, "
        "quantity, unit_amount, status, notes, sort_order, created_at, "
        "updated_at) VALUES ('c1', '$t', '$diver', 'package', '', 1, 500, "
        "'paid', '', 0, 0, 0)",
      );
      expect(await repository.getSiteMapHasMoney(diverId: diver), isFalse);
      final side = await seed.trip();
      await seed.db.customStatement(
        "UPDATE trips SET parent_trip_id = '$t' WHERE id = '$side'",
      );
      await seed.dive(siteId: s, diverId: diver, tripId: side);
      expect(await repository.getSiteMapHasMoney(diverId: diver), isTrue);
    });
  });
}
