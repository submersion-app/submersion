import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/map_arrow_records.dart';
import 'package:submersion/features/insights/domain/map/map_ring_records.dart';

import '../../../../helpers/test_database.dart';
import 'map_test_seed.dart';
import 'map_test_seed_buddies.dart';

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

  group('scope', () {
    late String me;
    late String site;
    late String badSite;
    const deep = DiveFilterState(minDepth: 20);

    /// One dive that counts, and one of each kind that must not, every one
    /// with a buddy, a current and a wind.
    setUp(() async {
      me = await seed.diver();
      final other = await seed.diver(name: 'Other');
      site = await seed.site();
      badSite = await seed.site(lat: 95);
      final kim = await seed.buddy('Kim');
      Future<void> dive({
        String? at,
        String? diver,
        bool noSite = false,
        bool planned = false,
        bool excluded = false,
        double depth = 30,
      }) async => seed.diveBuddy(
        await seed.dive(
          siteId: noSite ? null : at ?? site,
          diverId: diver ?? me,
          planned: planned,
          excluded: excluded,
          maxDepth: depth,
          currentDirection: 'north',
          windDirection: 'north',
        ),
        kim,
      );
      await dive();
      await dive(planned: true);
      await dive(excluded: true);
      await dive(noSite: true);
      await dive(at: badSite);
      await dive(diver: other);
      await dive(depth: 10);
    });

    test('months', () async {
      final months = await repository.getMapSiteMonths(
        diverId: me,
        filter: deep,
      );
      expect(months.keys, [site]);
      expect(addMonths(months.values).fold<int>(0, (n, m) => n + m), 1);
    });

    test('buddies', () async {
      final data = await repository.getMapBuddies(diverId: me, filter: deep);
      expect(data.diverId, me);
      expect(data.bySite.keys, [site]);
      expect(data.bySite[site]!.dives, 1);
      expect(data.bySite[site]!.byBuddy.values, [1]);
      // No site, and a site the map cannot draw.
      expect(data.offMapDives, 2);
    });

    test('currents and winds', () async {
      for (final data in [
        await repository.getMapCurrents(diverId: me, filter: deep),
        await repository.getMapWinds(diverId: me, filter: deep),
      ]) {
        expect(data.diverId, me);
        expect(data.bySite.keys, [site]);
        expect(data.bySite[site]!.dives, 1);
        expect(data.offMap.headingDives, 2);
      }
    });
  });

  group('months', () {
    test('a site\'s twelve counts add up to its dives', () async {
      final site = await seed.site();
      for (var i = 0; i < 9; i++) {
        await seed.dive(siteId: site, at: DateTime.utc(2024, 1 + i * 2, 5));
      }
      final months = (await repository.getMapSiteMonths())[site]!;
      expect(months, hasLength(12));
      expect(months.fold<int>(0, (n, m) => n + m), 9);
    });

    test('a month matches getDivesBySeason for the same dives', () async {
      final site = await seed.site();
      await seed.dive(siteId: site, at: DateTime.utc(2025, 1, 31, 23, 30));
      await seed.dive(siteId: site, at: DateTime.utc(2025, 2, 1, 0, 30));
      final months = (await repository.getMapSiteMonths())[site]!;
      expect(months.sublist(0, 3), [1, 1, 0]);
      for (final row in await repository.getDivesBySeason()) {
        expect(months[row.month - 1], row.count, reason: '${row.month}');
      }
    });
  });

  group('buddies', () {
    test('an Other Diver link is not a buddy', () async {
      final site = await seed.site();
      final dive = await seed.dive(siteId: site);
      await seed.diveBuddy(
        dive,
        await seed.buddy('Kim'),
        role: DiveRole.otherDiverId,
      );
      final data = await repository.getMapBuddies();
      expect(data.bySite[site], const MapBuddySite(noBuddy: 1, dives: 1));
      expect(data.buddies, isEmpty);
    });

    test('a buddy linked twice on one dive counts once', () async {
      final site = await seed.site();
      final dive = await seed.dive(siteId: site);
      final kim = await seed.buddy('Kim');
      await seed.diveBuddy(dive, kim);
      await seed.diveBuddy(dive, kim);
      final data = await repository.getMapBuddies();
      expect(data.bySite[site], MapBuddySite(byBuddy: {kim: 1}, dives: 1));
    });

    test('a buddy excluded from rankings is not named and counts as '
        'unnamed', () async {
      final site = await seed.site();
      final unknown = await seed.buddy('Unknown', excluded: true);
      final kim = await seed.buddy('Kim');
      await seed.diveBuddy(await seed.dive(siteId: site), unknown);
      final both = await seed.dive(siteId: site);
      await seed.diveBuddy(both, unknown);
      await seed.diveBuddy(both, kim);
      final data = await repository.getMapBuddies();
      expect(
        data.bySite[site],
        MapBuddySite(byBuddy: {kim: 1}, unnamed: 1, dives: 2),
      );
      expect([for (final b in data.buddies) b.label], ['Kim']);
    });

    test('labels carry the suffix', () async {
      final site = await seed.site();
      await seed.diveBuddy(
        await seed.dive(siteId: site),
        await seed.buddy('Alex', suffix: 'Sydney'),
      );
      final data = await repository.getMapBuddies();
      expect(data.buddies.single.label, 'Alex (Sydney)');
      expect(data.buddies.single.dives, 1);
    });

    test('text-only buddies are counted by the Solo vs Buddy rule', () async {
      final site = await seed.site();
      await seed.dive(siteId: site, buddyText: 'Kim');
      await seed.dive(siteId: site, buddyText: 'None');
      await seed.dive(siteId: site, buddyText: '  ');
      // The text only repeats someone who was on the dive, not a buddy.
      final repeats = await seed.dive(siteId: site, buddyText: 'Lee');
      await seed.diveBuddy(
        repeats,
        await seed.buddy('Lee'),
        role: DiveRole.otherDiverId,
      );
      // A linked buddy is no text-only buddy, whatever the text says.
      final linked = await seed.dive(siteId: site, buddyText: 'Sam');
      await seed.diveBuddy(linked, await seed.buddy('Pat'));
      final data = await repository.getMapBuddies();
      expect(data.textOnlyDives, 1);
      expect(data.bySite[site]!.noBuddy, 4);
    });

    test('the counts match the Top buddies ranking', () async {
      final site = await seed.site();
      final kim = await seed.buddy('Kim');
      final sam = await seed.buddy('Sam');
      for (var i = 0; i < 5; i++) {
        final dive = await seed.dive(siteId: site);
        await seed.diveBuddy(dive, kim);
        if (i.isEven) await seed.diveBuddy(dive, sam);
      }
      final data = await repository.getMapBuddies();
      final top = await repository.getTopBuddies();
      expect(
        [for (final b in data.buddies) (b.id, b.label, b.dives)],
        [for (final t in top) (t.id, t.name, t.count)],
      );
    });
  });

  group('current and wind', () {
    test('current readings are tallied per site', () async {
      final site = await seed.site();
      for (var i = 0; i < 2; i++) {
        await seed.dive(
          siteId: site,
          currentDirection: 'northEast',
          currentStrength: 'moderate',
        );
      }
      await seed.dive(siteId: site, currentDirection: 'none');
      await seed.dive(siteId: site);
      final tally = (await repository.getMapCurrents()).bySite[site]!;
      expect(
        tally,
        const MapArrowTally(
          headings: {
            CurrentDirection.northEast: MapHeadingTally(
              dives: 2,
              strengths: {CurrentStrength.moderate: 2},
            ),
          },
          none: 1,
          notRecorded: 1,
        ),
      );
    });

    test('current on a dive with no site is tallied off the map', () async {
      await seed.dive(siteId: null, currentDirection: 'south');
      await seed.dive(siteId: null);
      final data = await repository.getMapCurrents();
      expect(data.bySite, isEmpty);
      expect(data.offMap.recorded, 1);
    });

    test('wind sums speed for a mean', () async {
      final site = await seed.site();
      await seed.dive(siteId: site, windDirection: 'north', windSpeed: 4);
      await seed.dive(siteId: site, windDirection: 'north', windSpeed: 8);
      await seed.dive(siteId: site, windDirection: 'north');
      final data = await repository.getMapWinds();
      expect(
        data.bySite[site]!.headings[CurrentDirection.north],
        const MapHeadingTally(dives: 3, speedSum: 12, speedDives: 2),
      );
    });

    // What the weather lookup stores for still air: it never stores "None"
    // as the direction.
    test('a wind speed of 0 is calm, whatever the direction', () async {
      final site = await seed.site();
      for (final direction in ['north', 'variable', 'none', null]) {
        await seed.dive(siteId: site, windDirection: direction, windSpeed: 0);
      }
      await seed.dive(siteId: site, windDirection: 'north', windSpeed: 4);
      final data = await repository.getMapWinds();
      expect(
        data.bySite[site],
        const MapArrowTally(
          headings: {
            CurrentDirection.north: MapHeadingTally(
              dives: 1,
              speedSum: 4,
              speedDives: 1,
            ),
          },
          none: 4,
        ),
      );
      expect(await repository.getMapWindDiveIds(siteIds: [site]), hasLength(5));
    });
  });

  test('the id loaders return exactly the dives a card counts', () async {
    final a = await seed.site();
    final b = await seed.site(lat: 13);
    final elsewhere = await seed.site(lat: 14);
    final kim = await seed.buddy('Kim');
    const readings = [
      ('north', 'light', 'north', 4.0),
      ('upwelling', null, 'upwelling', null),
      ('upwelling', 'strong', 'upwelling', 3.0),
      (null, 'none', 'none', null),
      (null, 'violent', null, null),
      ('variable', null, null, 6.0),
      (null, null, null, null),
    ];
    for (final site in [a, b, elsewhere]) {
      for (final (i, r) in readings.indexed) {
        final dive = await seed.dive(
          siteId: site,
          currentDirection: r.$1,
          currentStrength: r.$2,
          windDirection: r.$3,
          windSpeed: r.$4,
        );
        if (i < 3) await seed.diveBuddy(dive, kim);
        if (i == 0) await seed.diveBuddy(dive, kim);
      }
    }
    final currents = await repository.getMapCurrents();
    final winds = await repository.getMapWinds();
    final buddies = await repository.getMapBuddies();
    for (final sites in [
      [a],
      [a, b],
    ]) {
      final current = MapArrowTally.combine([
        for (final s in sites) currents.bySite[s]!,
      ]);
      final wind = MapArrowTally.combine([
        for (final s in sites) winds.bySite[s]!,
      ]);
      final buddy = MapBuddySite.combine([
        for (final s in sites) buddies.bySite[s]!,
      ]);
      expect(current.recorded, 4 * sites.length);
      expect(wind.recorded, 4 * sites.length);
      final all = await repository.getMapSitesDiveIds(siteIds: sites);
      expect(all.toSet(), hasLength(current.dives));
      expect(all, hasLength(current.dives));
      expect(
        await repository.getMapCurrentDiveIds(siteIds: sites),
        hasLength(current.recorded),
      );
      expect(
        await repository.getMapWindDiveIds(siteIds: sites),
        hasLength(wind.recorded),
      );
      final withKim = await repository.getMapBuddyDiveIds(
        siteIds: sites,
        buddyId: kim,
      );
      expect(withKim, hasLength(buddy.byBuddy[kim]!));
      expect(withKim.toSet(), hasLength(withKim.length));
    }
    expect(await repository.getMapSitesDiveIds(siteIds: const []), isEmpty);
  });

  // A read that failed must not come back empty: the legend would say "None
  // in this view" where it should offer Retry.
  test('a read that fails says so', () async {
    await db.customStatement('ALTER TABLE dive_sites RENAME TO moved_sites');
    for (final read in <Future<Object?> Function()>[
      repository.getMapSiteMonths,
      repository.getMapBuddies,
      repository.getMapCurrents,
      repository.getMapWinds,
    ]) {
      await expectLater(read(), throwsException);
    }
  });
}
