import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/map_dive_records.dart';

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

  DateTime day(int d) => DateTime.utc(2025, 3, d, 9);

  group('getMapDiveFixes', () {
    test('a dive with an entry fix is returned with its site name', () async {
      final site = await seed.site(name: 'Salt Pier');
      final dive = await seed.dive(
        siteId: site,
        at: day(1),
        diveNumber: 7,
        entryFix: (12.08, -68.28),
      );

      final result = await repository.getMapDiveFixes();
      expect(result.fixes, hasLength(1));
      final fix = result.fixes.single;
      expect(fix.diveId, dive);
      expect(fix.diveNumber, 7);
      expect(fix.date, day(1));
      expect(fix.siteName, 'Salt Pier');
      expect(fix.entry, const LatLng(12.08, -68.28));
      expect(fix.exit, isNull);
    });

    test('a dive with only an exit fix is returned, with no site', () async {
      await seed.dive(siteId: null, exitFix: (12.1, -68.3));
      final fix = (await repository.getMapDiveFixes()).fixes.single;
      expect(fix.entry, isNull);
      expect(fix.exit, const LatLng(12.1, -68.3));
      expect(fix.siteName, isNull);
    });

    test('a 0, 0 fix and an out-of-range fix are dropped', () async {
      // Entry is the 0, 0 a device writes with no fix; exit is real.
      await seed.dive(siteId: null, entryFix: (0, 0), exitFix: (12.1, -68.3));
      // Both unusable: the dive has no fix at all.
      await seed.dive(siteId: null, entryFix: (0, 0), exitFix: (95, 10));

      final result = await repository.getMapDiveFixes();
      expect(result.fixes, hasLength(1));
      expect(result.fixes.single.entry, isNull);
      expect(result.fixes.single.exit, const LatLng(12.1, -68.3));
    });

    test('divesInScope counts every in-scope dive, fixed or not', () async {
      await seed.dive(siteId: null, entryFix: (12.08, -68.28));
      await seed.dive(siteId: null);
      await seed.dive(siteId: null);

      final result = await repository.getMapDiveFixes();
      expect(result.fixes, hasLength(1));
      expect(result.divesInScope, 3);
    });

    test("another diver's, a planned and an excluded dive are left "
        'out', () async {
      final me = await seed.diver();
      final other = await seed.diver(name: 'Other');
      final mine = await seed.dive(
        siteId: null,
        diverId: me,
        entryFix: (12.08, -68.28),
      );
      await seed.dive(siteId: null, diverId: other, entryFix: (12.1, -68.2));
      await seed.dive(
        siteId: null,
        diverId: me,
        planned: true,
        entryFix: (12.2, -68.2),
      );
      await seed.dive(
        siteId: null,
        diverId: me,
        excluded: true,
        entryFix: (12.3, -68.2),
      );

      final result = await repository.getMapDiveFixes(diverId: me);
      expect([for (final f in result.fixes) f.diveId], [mine]);
      expect(result.divesInScope, 1);
    });

    test('the filter narrows the fixes and the count', () async {
      final early = await seed.dive(
        siteId: null,
        at: day(1),
        entryFix: (12.08, -68.28),
      );
      await seed.dive(siteId: null, at: day(20), entryFix: (12.1, -68.2));

      final result = await repository.getMapDiveFixes(
        filter: DiveFilterState(startDate: day(1), endDate: day(5)),
      );
      expect([for (final f in result.fixes) f.diveId], [early]);
      expect(result.divesInScope, 1);
    });

    test('fixes come newest first', () async {
      final older = await seed.dive(
        siteId: null,
        at: day(1),
        entryFix: (12.08, -68.28),
      );
      final newer = await seed.dive(
        siteId: null,
        at: day(9),
        entryFix: (12.1, -68.2),
      );
      final result = await repository.getMapDiveFixes();
      expect([for (final f in result.fixes) f.diveId], [newer, older]);
    });
  });

  group('getMapDivePlaces', () {
    test('returns only dives whose site is drawable', () async {
      final placed = await seed.site(
        name: 'Salt Pier',
        lat: 12.08,
        lon: -68.28,
      );
      final unplaced = await seed.site(lat: null, lon: null);
      final wild = await seed.site(lat: 95, lon: 10);
      final a = await seed.dive(siteId: placed);
      final b = await seed.dive(siteId: unplaced);
      final c = await seed.dive(siteId: wild);
      final d = await seed.dive(siteId: null);

      final places = await repository.getMapDivePlaces([a, b, c, d]);
      expect(places.keys, [a]);
      expect(places[a]!.siteName, 'Salt Pier');
      expect(places[a]!.position, const LatLng(12.08, -68.28));
    });

    test('no ids ask nothing', () async {
      expect(await repository.getMapDivePlaces(const []), isEmpty);
    });
  });

  group('getMapExtremes', () {
    Map<MapRecordKind, MapRecordEntry> byKind(List<MapRecordEntry> entries) => {
      for (final e in entries) e.kind: e,
    };

    test('picks the northernmost and southernmost sites\' dives', () async {
      final north = await seed.site(name: 'Silfra', lat: 64.25, lon: -21.12);
      final middle = await seed.site(lat: 12.08, lon: -68.28);
      final south = await seed.site(
        name: 'Poor Knights',
        lat: -35.47,
        lon: 174.73,
      );
      final n = await seed.dive(siteId: north, at: day(3), diveNumber: 3);
      await seed.dive(siteId: middle, at: day(4));
      final s = await seed.dive(siteId: south, at: day(5));

      final extremes = byKind(await repository.getMapExtremes());
      expect(extremes[MapRecordKind.northernmost]!.diveId, n);
      expect(extremes[MapRecordKind.northernmost]!.diveNumber, 3);
      expect(extremes[MapRecordKind.northernmost]!.siteName, 'Silfra');
      expect(
        extremes[MapRecordKind.northernmost]!.position,
        const LatLng(64.25, -21.12),
      );
      expect(extremes[MapRecordKind.northernmost]!.value, isNull);
      expect(extremes[MapRecordKind.southernmost]!.diveId, s);
      expect(extremes[MapRecordKind.southernmost]!.siteName, 'Poor Knights');
    });

    test('a tie takes the earliest dive', () async {
      final north = await seed.site(lat: 64.25, lon: -21.12);
      final south = await seed.site(lat: 12.0, lon: -68.0);
      await seed.dive(siteId: north, at: day(9));
      final first = await seed.dive(siteId: north, at: day(2));
      await seed.dive(siteId: north, at: day(5));
      await seed.dive(siteId: south, at: day(6));

      final extremes = byKind(await repository.getMapExtremes());
      expect(extremes[MapRecordKind.northernmost]!.diveId, first);
    });

    test('dives all at one latitude have no northernmost or southernmost: '
        'there is no extreme to flag', () async {
      final site = await seed.site(lat: 12.0, lon: -68.0, altitude: 300);
      final beside = await seed.site(lat: 12.0, lon: -68.5);
      await seed.dive(siteId: site, at: day(2));
      await seed.dive(siteId: beside, at: day(3));

      final extremes = byKind(await repository.getMapExtremes());
      expect(extremes.containsKey(MapRecordKind.northernmost), isFalse);
      expect(extremes.containsKey(MapRecordKind.southernmost), isFalse);
      // The altitude record does not depend on them.
      expect(extremes.containsKey(MapRecordKind.highestAltitude), isTrue);
    });

    test('highest altitude prefers the dive\'s own altitude and ignores '
        'zero', () async {
      final lake = await seed.site(lat: 46.0, lon: 7.0, altitude: 1500);
      final sea = await seed.site(lat: 12.0, lon: -68.0, altitude: 0);
      // The site says 1500 m, this dive's own reading says 2100 m.
      final own = await seed.dive(siteId: lake, at: day(2), altitude: 2100);
      await seed.dive(siteId: lake, at: day(3));
      await seed.dive(siteId: sea, at: day(4));

      final extremes = byKind(await repository.getMapExtremes());
      expect(extremes[MapRecordKind.highestAltitude]!.diveId, own);
      expect(extremes[MapRecordKind.highestAltitude]!.value, 2100);
    });

    test('no altitude above zero gives no altitude record', () async {
      final sea = await seed.site(lat: 12.0, lon: -68.0, altitude: 0);
      await seed.dive(siteId: sea);
      await seed.dive(siteId: await seed.site(lat: 13.0));

      final extremes = byKind(await repository.getMapExtremes());
      expect(extremes.containsKey(MapRecordKind.highestAltitude), isFalse);
      expect(extremes.containsKey(MapRecordKind.northernmost), isTrue);
    });

    test('follows the filter and the diver, and skips undrawable '
        'sites', () async {
      final me = await seed.diver();
      final other = await seed.diver(name: 'Other');
      final far = await seed.site(lat: 70, lon: 20);
      final near = await seed.site(lat: 12, lon: -68);
      final wild = await seed.site(lat: 95, lon: 10);
      await seed.dive(siteId: far, diverId: other, at: day(1));
      await seed.dive(siteId: far, diverId: me, at: day(20));
      await seed.dive(siteId: wild, diverId: me, at: day(2));
      final mid = await seed.site(lat: 30, lon: 35);
      final mine = await seed.dive(siteId: near, diverId: me, at: day(3));
      final north = await seed.dive(siteId: mid, diverId: me, at: day(4));
      await seed.dive(siteId: far, diverId: me, at: day(4), planned: true);
      await seed.dive(siteId: far, diverId: me, at: day(4), excluded: true);

      final extremes = byKind(
        await repository.getMapExtremes(
          diverId: me,
          filter: DiveFilterState(startDate: day(1), endDate: day(5)),
        ),
      );
      // The dives at the far site are another diver's, outside the dates,
      // planned or excluded, and the wild site cannot be drawn.
      expect(extremes[MapRecordKind.northernmost]!.diveId, north);
      expect(extremes[MapRecordKind.southernmost]!.diveId, mine);
    });

    test('an empty log has no extremes', () async {
      expect(await repository.getMapExtremes(), isEmpty);
    });
  });

  group('getMapPlannedSites', () {
    test('a planned dive at a drawable site is counted there with its '
        'date', () async {
      final site = await seed.site(name: 'Elphinstone', lat: 25.3, lon: 34.86);
      await seed.dive(siteId: site, at: day(20), planned: true);
      await seed.dive(siteId: site, at: day(12), planned: true);

      final result = await repository.getMapPlannedSites(now: day(1));
      final planned = result.sites.single;
      expect(planned.siteId, site);
      expect(planned.name, 'Elphinstone');
      expect(planned.position, const LatLng(25.3, 34.86));
      expect(planned.count, 2);
      expect(planned.next, day(12));
      expect(result.unplaced, 0);
    });

    test('next is the earliest plan from now on, and nothing when every '
        'plan there is in the past', () async {
      final site = await seed.site();
      final stale = await seed.site(lat: 13.0);
      await seed.dive(siteId: site, at: day(3), planned: true);
      await seed.dive(siteId: site, at: day(20), planned: true);
      await seed.dive(siteId: site, at: day(25), planned: true);
      await seed.dive(siteId: stale, at: day(3), planned: true);

      final result = await repository.getMapPlannedSites(now: day(10));
      final bySite = {for (final s in result.sites) s.siteId: s};
      expect(bySite[site]!.count, 3);
      expect(bySite[site]!.next, day(20));
      expect(bySite[stale]!.count, 1);
      expect(bySite[stale]!.next, isNull);
    });

    test('a dive planned for earlier today is still next: it is not dived '
        'yet', () async {
      final site = await seed.site();
      await seed.dive(siteId: site, at: day(10), planned: true);
      await seed.dive(siteId: site, at: day(20), planned: true);

      final result = await repository.getMapPlannedSites(
        now: day(10).add(const Duration(hours: 5)),
      );
      expect(result.sites.single.next, day(10));
    });

    test('a logged dive and a draft are left out', () async {
      final site = await seed.site();
      await seed.dive(siteId: site);
      await seed.dive(siteId: site, draft: true);
      await seed.dive(siteId: site, planned: true, draft: true);

      final result = await repository.getMapPlannedSites();
      expect(result.sites, isEmpty);
      expect(result.unplaced, 0);
    });

    test('a planned dive on an outing with a logged dive is left out, as '
        'it was really dived', () async {
      final site = await seed.site();
      // Mirrored from a buddy: still planned, but its outing was dived.
      await seed.dive(siteId: site, planned: true, outingId: 'outing-1');
      await seed.dive(siteId: site, outingId: 'outing-1');
      // A plan on an outing nobody has dived yet stays.
      await seed.dive(siteId: site, planned: true, outingId: 'outing-2');

      final result = await repository.getMapPlannedSites();
      expect(result.sites.single.count, 1);
    });

    test('a planned dive with no site, or an undrawable one, counts as '
        'unplaced', () async {
      await seed.dive(siteId: null, planned: true);
      await seed.dive(
        siteId: await seed.site(lat: null, lon: null),
        planned: true,
      );
      await seed.dive(siteId: await seed.site(lat: 95, lon: 10), planned: true);

      final result = await repository.getMapPlannedSites();
      expect(result.sites, isEmpty);
      expect(result.unplaced, 3);
    });

    test('a date range that leaves the plan out hides it, and one that '
        'holds it keeps it', () async {
      final site = await seed.site();
      await seed.dive(siteId: site, at: day(20), planned: true);

      final past = await repository.getMapPlannedSites(
        filter: DiveFilterState(startDate: day(1), endDate: day(5)),
      );
      expect(past.sites, isEmpty);
      expect(past.unplaced, 0);

      final around = await repository.getMapPlannedSites(
        filter: DiveFilterState(startDate: day(15), endDate: day(25)),
      );
      expect(around.sites.single.count, 1);
    });

    test('a planned dive excluded from statistics still shows: it is a '
        'plan', () async {
      final site = await seed.site();
      await seed.dive(siteId: site, planned: true, excluded: true);
      expect((await repository.getMapPlannedSites()).sites.single.count, 1);
    });

    test("another diver's plan is left out", () async {
      final me = await seed.diver();
      final other = await seed.diver(name: 'Other');
      final site = await seed.site();
      await seed.dive(siteId: site, diverId: me, planned: true);
      await seed.dive(siteId: site, diverId: other, planned: true);

      final result = await repository.getMapPlannedSites(diverId: me);
      expect(result.sites.single.count, 1);
    });

    test('getMapPlannedDiveIds returns exactly the counted dives, soonest '
        'first', () async {
      final site = await seed.site();
      final elsewhere = await seed.site();
      final later = await seed.dive(siteId: site, at: day(20), planned: true);
      final sooner = await seed.dive(siteId: site, at: day(12), planned: true);
      await seed.dive(siteId: site, at: day(1));
      await seed.dive(siteId: elsewhere, at: day(14), planned: true);

      expect(await repository.getMapPlannedDiveIds(siteId: site), [
        sooner,
        later,
      ]);
    });
  });
}
