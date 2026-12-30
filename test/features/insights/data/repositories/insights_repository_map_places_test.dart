import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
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
}
