import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/map_place_records.dart';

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
  final recent = DiveFilterState(startDate: DateTime.utc(2025));

  group('getMapDiveCentres', () {
    test('with no filter every centre with a position is read, one with no '
        'dives included', () async {
      final me = await seed.diver();
      final used = await seed.diveCentre(name: 'Used', diverId: me);
      final idle = await seed.diveCentre(
        name: 'Idle',
        diverId: me,
        lat: 25.3,
        lon: 34.9,
      );
      await seed.dive(siteId: null, diverId: me, diveCenterId: used);

      final result = await repository.getMapDiveCentres(diverId: me);
      expect(result.centres.map((c) => c.id), [idle, used]);
      final idleCentre = result.centres.first;
      expect(idleCentre.name, 'Idle');
      expect(idleCentre.position, const LatLng(25.3, 34.9));
      expect(idleCentre.dives, 0);
      expect(idleCentre.firstDive, isNull);
      expect(idleCentre.fills, 0);
      expect(result.noPosition, 0);
    });

    test('dives are counted in scope, with their first and last '
        'date', () async {
      final me = await seed.diver();
      final centre = await seed.diveCentre(diverId: me);
      await seed.dive(
        siteId: null,
        diverId: me,
        at: day(2),
        diveCenterId: centre,
      );
      await seed.dive(
        siteId: null,
        diverId: me,
        at: day(9),
        diveCenterId: centre,
      );
      // Planned, so out of the statistics scope.
      await seed.dive(
        siteId: null,
        diverId: me,
        at: day(20),
        planned: true,
        diveCenterId: centre,
      );

      final c = (await repository.getMapDiveCentres(
        diverId: me,
      )).centres.single;
      expect(c.dives, 2);
      expect(c.firstDive, day(2));
      expect(c.lastDive, day(9));
    });

    test('fills are counted by mix from the trip ledger, and an adjustment '
        'is not a fill', () async {
      final me = await seed.diver();
      final centre = await seed.diveCentre(diverId: me);
      final slot = await seed.tripCylinder(await seed.trip(diverId: me));
      await seed.fill(slot, centreId: centre, o2: 32);
      await seed.fill(slot, centreId: centre, o2: 32);
      await seed.fill(slot, centreId: centre, o2: 21);
      await seed.fill(slot, centreId: centre, analyzedO2: 18, analyzedHe: 45);
      await seed.fill(slot, centreId: centre);
      await seed.fill(slot, centreId: centre, o2: 32, kind: 'adjustment');

      final c = (await repository.getMapDiveCentres(
        diverId: me,
      )).centres.single;
      expect(c.fills, 5);
      expect(c.fillsByMix, {
        MapFillMix.nitrox: 2,
        MapFillMix.air: 1,
        MapFillMix.trimix: 1,
        MapFillMix.unknown: 1,
      });
    });

    test('a fill on a trip the diver cannot see is not counted', () async {
      final me = await seed.diver();
      final other = await seed.diver(name: 'Other');
      final centre = await seed.diveCentre(diverId: me);
      final theirs = await seed.tripCylinder(await seed.trip(diverId: other));
      await seed.fill(theirs, centreId: centre, o2: 32);

      final c = (await repository.getMapDiveCentres(
        diverId: me,
      )).centres.single;
      expect(c.fills, 0);
    });

    test('under a filter a fill counts only when its trip, a side trip or '
        'its parent has a dive in scope', () async {
      final me = await seed.diver();
      final centre = await seed.diveCentre(diverId: me);
      final parent = await seed.trip(diverId: me, name: 'Parent');
      final side = await seed.trip(
        diverId: me,
        name: 'Side',
        parentTripId: parent,
      );
      final old = await seed.trip(diverId: me, name: 'Old');
      await seed.dive(siteId: null, diverId: me, at: day(3), tripId: side);
      await seed.dive(
        siteId: null,
        diverId: me,
        at: DateTime.utc(2019),
        tripId: old,
      );
      // On the parent, whose side trip has the dive in scope.
      await seed.fill(
        await seed.tripCylinder(parent),
        centreId: centre,
        o2: 32,
      );
      // On the side trip itself.
      await seed.fill(await seed.tripCylinder(side), centreId: centre, o2: 21);
      // On a trip whose only dive is out of scope.
      await seed.fill(await seed.tripCylinder(old), centreId: centre, o2: 50);

      final all = await repository.getMapDiveCentres(diverId: me);
      expect(all.centres.single.fills, 3);

      final filtered = await repository.getMapDiveCentres(
        diverId: me,
        filter: recent,
      );
      expect(filtered.centres.single.fills, 2);
      expect(filtered.centres.single.fillsByMix, {
        MapFillMix.nitrox: 1,
        MapFillMix.air: 1,
      });
    });

    test('under a filter a centre with neither a dive nor a fill in scope '
        'is dropped', () async {
      final me = await seed.diver();
      final now = await seed.diveCentre(name: 'Now', diverId: me);
      final then = await seed.diveCentre(name: 'Then', diverId: me);
      await seed.diveCentre(name: 'Never', diverId: me);
      await seed.dive(siteId: null, diverId: me, at: day(3), diveCenterId: now);
      await seed.dive(
        siteId: null,
        diverId: me,
        at: DateTime.utc(2019),
        diveCenterId: then,
      );

      final filtered = await repository.getMapDiveCentres(
        diverId: me,
        filter: recent,
      );
      expect(filtered.centres.map((c) => c.id), [now]);
      expect(filtered.noPosition, 0);
    });

    test('a centre with a bad position is counted, not drawn', () async {
      final me = await seed.diver();
      await seed.diveCentre(diverId: me, lat: 95, lon: 10);
      await seed.diveCentre(diverId: me, lat: 12, lon: null);
      await seed.diveCentre(diverId: me, lat: null, lon: null);
      final good = await seed.diveCentre(diverId: me);

      final result = await repository.getMapDiveCentres(diverId: me);
      expect(result.centres.map((c) => c.id), [good]);
      expect(result.noPosition, 3);
    });

    test('under a filter a centre with no position is counted only when it '
        'would be drawn', () async {
      final me = await seed.diver();
      final used = await seed.diveCentre(diverId: me, lat: null, lon: null);
      await seed.diveCentre(diverId: me, lat: null, lon: null);
      await seed.dive(
        siteId: null,
        diverId: me,
        at: day(3),
        diveCenterId: used,
      );
      final filtered = await repository.getMapDiveCentres(
        diverId: me,
        filter: recent,
      );
      expect(filtered.centres, isEmpty);
      expect(filtered.noPosition, 1);
    });

    test('fills naming no centre are counted apart, and a cylinder\'s own '
        'fills only raise the flag', () async {
      final me = await seed.diver();
      await seed.diveCentre(diverId: me);
      final slot = await seed.tripCylinder(await seed.trip(diverId: me));
      await seed.fill(slot, o2: 32);
      await seed.fill(slot, o2: 21);

      final before = await repository.getMapDiveCentres(diverId: me);
      expect(before.fillsNoCentre, 2);
      expect(before.centres.single.fills, 0);
      expect(before.hasPassportFills, isFalse);

      await seed.passportFill(diverId: me);
      final after = await repository.getMapDiveCentres(diverId: me);
      expect(after.hasPassportFills, isTrue);
      expect(after.fillsNoCentre, 2);
    });

    test('another diver\'s centre is not read, nor a fill that names '
        'it', () async {
      final me = await seed.diver();
      final other = await seed.diver(name: 'Other');
      final theirs = await seed.diveCentre(diverId: other);
      final slot = await seed.tripCylinder(await seed.trip(diverId: me));
      await seed.fill(slot, centreId: theirs, o2: 32);

      final result = await repository.getMapDiveCentres(diverId: me);
      expect(result.centres, isEmpty);
      expect(result.fillsNoCentre, 0);
    });
  });

  test('getMapDiveCentreDiveIds returns the dives counted, newest '
      'first', () async {
    final me = await seed.diver();
    final centre = await seed.diveCentre(diverId: me);
    final elsewhere = await seed.diveCentre(diverId: me);
    final first = await seed.dive(
      siteId: null,
      diverId: me,
      at: day(2),
      diveCenterId: centre,
    );
    final second = await seed.dive(
      siteId: null,
      diverId: me,
      at: day(9),
      diveCenterId: centre,
    );
    await seed.dive(siteId: null, diverId: me, diveCenterId: elsewhere);
    await seed.dive(
      siteId: null,
      diverId: me,
      at: DateTime.utc(2019),
      diveCenterId: centre,
    );

    expect(
      await repository.getMapDiveCentreDiveIds(
        centreId: centre,
        diverId: me,
        filter: recent,
      ),
      [second, first],
    );
  });

  group('getMapChamberSites', () {
    test('a site with a logged dive, a planned dive or a standing wish is a '
        'site to measure from', () async {
      final me = await seed.diver();
      final dived = await seed.site(name: 'Dived', diverId: me);
      final planned = await seed.site(name: 'Planned', diverId: me);
      final wished = await seed.site(name: 'Wished', diverId: me);
      await seed.site(name: 'Library only', diverId: me);
      await seed.dive(siteId: dived, diverId: me);
      await seed.dive(siteId: planned, diverId: me, planned: true);
      await seed.wish(await seed.trip(diverId: me), wished);

      final sites = await repository.getMapChamberSites(diverId: me);
      expect(sites.map((s) => s.name).toSet(), {'Dived', 'Planned', 'Wished'});
      expect(
        sites.firstWhere((s) => s.siteId == dived).position,
        const LatLng(12.0, -68.0),
      );
    });

    test('a site whose only dive is a draft is a site to measure from: the '
        'dive happened and waits for its download', () async {
      final me = await seed.diver();
      final site = await seed.site(name: 'Just dived', diverId: me);
      await seed.dive(siteId: site, diverId: me, draft: true);

      final sites = await repository.getMapChamberSites(diverId: me);
      expect(sites.map((s) => s.name), ['Just dived']);
    });

    test('a hidden site, one with no position and another diver\'s dive do '
        'not count', () async {
      final me = await seed.diver();
      final other = await seed.diver(name: 'Other');
      final hidden = await seed.site(diverId: me);
      final offMap = await seed.site(diverId: me, lat: null, lon: null);
      final theirs = await seed.site(diverId: me);
      await seed.dive(siteId: hidden, diverId: me);
      await seed.siteHide(hidden, me);
      await seed.dive(siteId: offMap, diverId: me);
      await seed.dive(siteId: theirs, diverId: other);

      expect(await repository.getMapChamberSites(diverId: me), isEmpty);
    });

    test('a wish that is ticked off, or dived on its trip, does not make '
        'one, and a wish with only a planned dive still stands', () async {
      final me = await seed.diver();
      final trip = await seed.trip(diverId: me);
      final other = await seed.trip(diverId: me);
      final ticked = await seed.site(name: 'Ticked', diverId: me);
      final standing = await seed.site(name: 'Standing', diverId: me);
      await seed.wish(trip, ticked, checkedOff: true);
      await seed.wish(other, standing);
      await seed.dive(
        siteId: standing,
        diverId: me,
        tripId: other,
        planned: true,
      );

      // "Ticked" has no dive at all, so only its wish could bring it in.
      final names = (await repository.getMapChamberSites(
        diverId: me,
      )).map((s) => s.name);
      expect(names, ['Standing']);
    });
  });

  group('getMapWishes', () {
    test('a wish that stands is read with its trip', () async {
      final me = await seed.diver();
      final site = await seed.site(name: 'Elphinstone', diverId: me);
      final trip = await seed.trip(
        diverId: me,
        name: 'Red Sea',
        start: day(1),
        end: day(8),
      );
      await seed.wish(trip, site);

      final wishes = await repository.getMapWishes(diverId: me);
      final wished = wishes.sites.single;
      expect(wished.siteId, site);
      expect(wished.name, 'Elphinstone');
      expect(wished.position, const LatLng(12.0, -68.0));
      final t = wished.trips.single;
      expect(t.tripId, trip);
      expect(t.name, 'Red Sea');
      // A trip's days are stored as the device's own midnights, and read
      // back that way, as the trip page reads them.
      expect(t.start, day(1).toLocal());
      expect(t.end, day(8).toLocal());
      expect(t.planned, isFalse);
      expect(wishes.noPosition, 0);
    });

    test(
      'a trip\'s days read as the trip page shows them, whatever the '
      'time zone, and a trip with only one of them reads as undated',
      () async {
        final me = await seed.diver();
        final site = await seed.site(diverId: me);
        final other = await seed.site(diverId: me, lat: 13);
        // Saved as the editor saves them: midnight on this device.
        final dated = await seed.trip(
          diverId: me,
          start: DateTime(2027, 1, 15),
          end: DateTime(2027, 1, 20),
        );
        // One day only: no build writes this, and the trip page shows no
        // dates for it.
        final half = await seed.trip(diverId: me, start: DateTime(2027, 2, 1));
        await seed.wish(dated, site);
        await seed.wish(half, other);

        final wishes = await repository.getMapWishes(diverId: me);
        final onDated = wishes.sites
            .firstWhere((s) => s.siteId == site)
            .trips
            .single;
        expect(onDated.start, DateTime(2027, 1, 15));
        expect(onDated.end, DateTime(2027, 1, 20));
        final onHalf = wishes.sites
            .firstWhere((s) => s.siteId == other)
            .trips
            .single;
        expect(onHalf.start, isNull);
        expect(onHalf.end, isNull);
      },
    );

    test('ticked off, or dived on the trip or one of its side trips, it is '
        'not', () async {
      final me = await seed.diver();
      final trip = await seed.trip(diverId: me);
      final side = await seed.trip(diverId: me, parentTripId: trip);
      final ticked = await seed.site(diverId: me);
      final dived = await seed.site(diverId: me);
      final divedOnSide = await seed.site(diverId: me);
      await seed.wish(trip, ticked, checkedOff: true);
      await seed.wish(trip, dived);
      await seed.wish(trip, divedOnSide);
      await seed.dive(siteId: dived, diverId: me, tripId: trip);
      await seed.dive(siteId: divedOnSide, diverId: me, tripId: side);

      expect((await repository.getMapWishes(diverId: me)).sites, isEmpty);
    });

    test('a dive excluded from statistics still meets the wish', () async {
      final me = await seed.diver();
      final trip = await seed.trip(diverId: me);
      final site = await seed.site(diverId: me);
      await seed.wish(trip, site);
      await seed.dive(siteId: site, diverId: me, tripId: trip, excluded: true);
      expect((await repository.getMapWishes(diverId: me)).sites, isEmpty);
    });

    test('a dive at the site on another trip, or another diver\'s, does '
        'not', () async {
      final me = await seed.diver();
      final other = await seed.diver(name: 'Other');
      final trip = await seed.trip(diverId: me);
      final elsewhere = await seed.trip(diverId: me);
      final site = await seed.site(diverId: me);
      await seed.wish(trip, site);
      await seed.dive(siteId: site, diverId: me, tripId: elsewhere);
      await seed.dive(siteId: site, diverId: other, tripId: trip);
      await seed.dive(siteId: site, diverId: me);

      expect((await repository.getMapWishes(diverId: me)).sites, hasLength(1));
    });

    test('only a planned dive leaves it standing and marks it '
        'planned', () async {
      final me = await seed.diver();
      final trip = await seed.trip(diverId: me);
      final site = await seed.site(diverId: me);
      await seed.wish(trip, site);
      await seed.dive(siteId: site, diverId: me, tripId: trip, planned: true);

      final wished = (await repository.getMapWishes(diverId: me)).sites.single;
      expect(wished.trips.single.planned, isTrue);
    });

    test('a site wished for on two trips has both, soonest first, an '
        'undated one last', () async {
      final me = await seed.diver();
      final site = await seed.site(diverId: me);
      final later = await seed.trip(diverId: me, name: 'Later', start: day(20));
      final undated = await seed.trip(diverId: me, name: 'Some day');
      final sooner = await seed.trip(
        diverId: me,
        name: 'Sooner',
        start: day(5),
      );
      await seed.wish(later, site);
      await seed.wish(undated, site);
      await seed.wish(sooner, site);

      final wished = (await repository.getMapWishes(diverId: me)).sites.single;
      expect(wished.trips.map((t) => t.name), ['Sooner', 'Later', 'Some day']);
    });

    test('a wish on a trip the diver cannot see, or for a site they hid, '
        'is not read', () async {
      final me = await seed.diver();
      final other = await seed.diver(name: 'Other');
      final theirTrip = await seed.trip(diverId: other);
      final mine = await seed.trip(diverId: me);
      final site = await seed.site(diverId: me);
      final hidden = await seed.site(diverId: me);
      await seed.wish(theirTrip, site);
      await seed.wish(mine, hidden);
      await seed.siteHide(hidden, me);

      expect((await repository.getMapWishes(diverId: me)).sites, isEmpty);
    });

    test('a wished site with no position is counted once', () async {
      final me = await seed.diver();
      final site = await seed.site(diverId: me, lat: null, lon: null);
      await seed.wish(await seed.trip(diverId: me), site);
      await seed.wish(await seed.trip(diverId: me), site);

      final wishes = await repository.getMapWishes(diverId: me);
      expect(wishes.sites, isEmpty);
      expect(wishes.noPosition, 1);
    });
  });

  group('getMapUndivedSites', () {
    test('a site with no dive, or only planned, draft or excluded dives, '
        'is read', () async {
      final me = await seed.diver();
      final never = await seed.site(name: 'A never', diverId: me);
      final planned = await seed.site(name: 'B planned', diverId: me);
      final draft = await seed.site(name: 'C draft', diverId: me);
      final excluded = await seed.site(name: 'D excluded', diverId: me);
      final dived = await seed.site(name: 'E dived', diverId: me);
      await seed.dive(siteId: planned, diverId: me, planned: true);
      await seed.dive(siteId: draft, diverId: me, draft: true);
      await seed.dive(siteId: excluded, diverId: me, excluded: true);
      await seed.dive(siteId: dived, diverId: me);

      final undived = await repository.getMapUndivedSites(diverId: me);
      expect(undived.sites.map((s) => s.siteId), [
        never,
        planned,
        draft,
        excluded,
      ]);
      expect(undived.noPosition, 0);
    });

    test('another diver\'s dive does not count, and a hidden site is not '
        'read', () async {
      final me = await seed.diver();
      final other = await seed.diver(name: 'Other');
      final theirs = await seed.site(name: 'Theirs', diverId: me);
      final hidden = await seed.site(name: 'Hidden', diverId: me);
      await seed.dive(siteId: theirs, diverId: other);
      await seed.siteHide(hidden, me);

      final undived = await repository.getMapUndivedSites(diverId: me);
      expect(undived.sites.map((s) => s.siteId), [theirs]);
      expect(undived.noPosition, 0);
    });

    test('a site not dived that the map cannot draw is counted, not drawn: '
        'one with no position, half of one, or one off the globe', () async {
      final me = await seed.diver();
      final placed = await seed.site(name: 'Placed', diverId: me);
      await seed.site(name: 'Nowhere', diverId: me, lat: null, lon: null);
      await seed.site(name: 'Half', diverId: me, lon: null);
      await seed.site(name: 'Off the globe', diverId: me, lat: 95);
      // Not counted: dived, or hidden, so the Sites page does not count
      // them as not dived either.
      final dived = await seed.site(diverId: me, lat: null, lon: null);
      await seed.dive(siteId: dived, diverId: me);
      final hidden = await seed.site(diverId: me, lat: null, lon: null);
      await seed.siteHide(hidden, me);

      final undived = await repository.getMapUndivedSites(diverId: me);
      expect(undived.sites.map((s) => s.siteId), [placed]);
      expect(undived.noPosition, 3);
    });

    test('a site carries where it is and whether a wish stands', () async {
      final me = await seed.diver();
      final regional = await seed.site(
        name: 'A',
        diverId: me,
        country: 'Egypt',
        region: 'Red Sea',
      );
      final national = await seed.site(
        name: 'B',
        diverId: me,
        country: 'Malta',
      );
      await seed.site(name: 'C', diverId: me);
      await seed.wish(await seed.trip(diverId: me), national);

      final sites = (await repository.getMapUndivedSites(diverId: me)).sites;
      expect(sites.map((s) => s.place), ['Red Sea', 'Malta', null]);
      expect(sites.map((s) => s.wished), [false, true, false]);
      expect(sites.first.siteId, regional);
    });

    test('the sites drawn and the ones with no position together match '
        'the Sites page', () async {
      final me = await seed.diver();
      for (var i = 0; i < 4; i++) {
        final site = await seed.site(diverId: me);
        if (i.isEven) await seed.dive(siteId: site, diverId: me);
        if (i == 1) await seed.dive(siteId: site, diverId: me, planned: true);
      }
      await seed.site(diverId: me, lat: null, lon: null);
      final page = (await SiteRepository().getSitesWithDiveCounts(
        diverId: me,
      )).where((s) => s.diveCount == 0).length;
      final map = await repository.getMapUndivedSites(diverId: me);
      expect(map.sites.length + map.noPosition, page);
      expect(map.sites, hasLength(2));
      expect(map.noPosition, 1);
    });
  });

  group('getMapLandmarks', () {
    test('with no filter the features of every visible site are read, with '
        'their site', () async {
      final me = await seed.diver();
      final site = await seed.site(name: 'Hilma Hooker', diverId: me);
      final hidden = await seed.site(diverId: me);
      await seed.siteHide(hidden, me);
      final wreck = await seed.feature(
        site,
        type: 'wreck',
        name: 'Bow',
        lat: 12.1,
        lon: -68.29,
        bearing: 135,
        depth: 28.5,
        notes: 'Lies on her side',
      );
      await seed.feature(hidden);

      final landmark = (await repository.getMapLandmarks(
        diverId: me,
      )).landmarks.single;
      expect(landmark.id, wreck);
      expect(landmark.siteId, site);
      expect(landmark.siteName, 'Hilma Hooker');
      expect(landmark.typeName, 'wreck');
      expect(landmark.name, 'Bow');
      expect(landmark.position, const LatLng(12.1, -68.29));
      expect(landmark.sitePosition, const LatLng(12.0, -68.0));
      expect(landmark.bearingDeg, 135);
      expect(landmark.depthMeters, 28.5);
      expect(landmark.notes, 'Lies on her side');
    });

    test('under a filter only features of sites with a dive in scope are '
        'read', () async {
      final me = await seed.diver();
      final recentSite = await seed.site(diverId: me);
      final oldSite = await seed.site(diverId: me);
      final undived = await seed.site(diverId: me);
      await seed.dive(siteId: recentSite, diverId: me, at: day(3));
      await seed.dive(siteId: oldSite, diverId: me, at: DateTime.utc(2019));
      final kept = await seed.feature(recentSite);
      await seed.feature(oldSite);
      await seed.feature(undived);

      expect(
        (await repository.getMapLandmarks(diverId: me)).landmarks,
        hasLength(3),
      );
      final filtered = await repository.getMapLandmarks(
        diverId: me,
        filter: recent,
      );
      expect(filtered.landmarks.map((f) => f.id), [kept]);
    });

    test(
      'a filter never adds a feature: a site the diver hid, or cannot '
      'see, shows its features once dived, with a filter or without',
      () async {
        final me = await seed.diver();
        final other = await seed.diver(name: 'Other');
        final hidden = await seed.site(diverId: me);
        final theirs = await seed.site(diverId: other);
        final mine = await seed.site(diverId: me);
        for (final site in [hidden, theirs, mine]) {
          await seed.dive(siteId: site, diverId: me, at: day(3));
          await seed.feature(site);
        }
        await seed.siteHide(hidden, me);
        // Hidden and never dived: it has no bubble, and no features either.
        final hiddenUndived = await seed.site(diverId: me);
        await seed.feature(hiddenUndived);
        await seed.siteHide(hiddenUndived, me);

        final plain = await repository.getMapLandmarks(diverId: me);
        final filtered = await repository.getMapLandmarks(
          diverId: me,
          filter: recent,
        );
        expect(plain.landmarks.map((f) => f.siteId), [hidden, theirs, mine]);
        expect(filtered.landmarks.map((f) => f.siteId), [hidden, theirs, mine]);
      },
    );

    test('a feature of a site with no position is read, with no site '
        'position', () async {
      final me = await seed.diver();
      final site = await seed.site(diverId: me, lat: null, lon: null);
      await seed.feature(site);

      final read = await repository.getMapLandmarks(diverId: me);
      expect(read.landmarks.single.sitePosition, isNull);
    });

    test('a feature with a bad position is counted, not drawn, and an '
        'unknown type name is read as it is', () async {
      final me = await seed.diver();
      final site = await seed.site(diverId: me);
      await seed.feature(site, lat: 95, lon: 10);
      await seed.feature(site, lat: 12, lon: 200);
      final odd = await seed.feature(site, type: 'typeFromANewerBuild');
      // Out of scope, so not counted: a hidden site's.
      final hidden = await seed.site(diverId: me);
      await seed.feature(hidden, lat: 95, lon: 10);
      await seed.siteHide(hidden, me);

      final read = await repository.getMapLandmarks(diverId: me);
      expect(read.landmarks.single.id, odd);
      expect(read.landmarks.single.typeName, 'typeFromANewerBuild');
      expect(read.noPosition, 2);
    });
  });
}
