import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/gas_sharing_inputs_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_series_repository.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample.dart';
import 'package:submersion/features/dive_log/domain/codecs/tank_pressure_series_codec.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;

import '../../../../helpers/test_database.dart';

/// A [DiveRepository] whose profile read fails the way the real one does:
/// it logs and returns an empty list.
class _FailingProfileRepository extends Fake implements DiveRepository {
  @override
  Future<List<domain.DiveProfilePoint>> getDiveProfile(String diveId) async =>
      const [];
}

/// Issue #5709: what the gas sharing rule reads of a dive and of the dives
/// buddies logged at the same time in other diver profiles.
void main() {
  late AppDatabase db;
  late GasSharingInputsRepository repo;
  const start = 1750000000000;

  Future<void> insertDiver(String id) => db
      .into(db.divers)
      .insert(
        DiversCompanion(
          id: Value(id),
          name: Value('Diver $id'),
          createdAt: const Value(start),
          updatedAt: const Value(start),
        ),
      );

  Future<void> insertDive(
    String id, {
    required String diverId,
    int offsetMs = 0,
    String mode = 'oc',
    bool planned = false,
    bool draft = false,
    String? siteId,
    (double, double)? entryFix,
  }) => db
      .into(db.dives)
      .insert(
        DivesCompanion(
          id: Value(id),
          diverId: Value(diverId),
          siteId: Value(siteId),
          entryLatitude: Value(entryFix?.$1),
          entryLongitude: Value(entryFix?.$2),
          diveDateTime: Value(start + offsetMs),
          entryTime: Value(start + offsetMs),
          diveMode: Value(mode),
          isPlanned: Value(planned),
          isDraft: Value(draft),
          createdAt: const Value(start),
          updatedAt: const Value(start),
        ),
      );

  Future<void> insertSite(String id, double lat, double lon) => db
      .into(db.diveSites)
      .insert(
        DiveSitesCompanion.insert(
          id: id,
          name: 'Site $id',
          latitude: Value(lat),
          longitude: Value(lon),
          createdAt: start,
          updatedAt: start,
        ),
      );

  Future<void> insertTank(String diveId, String tankId) => db
      .into(db.diveTanks)
      .insert(DiveTanksCompanion.insert(id: tankId, diveId: diveId));

  Future<void> insertPressures(String diveId, String tankId) =>
      TankPressureSeriesRepository().insertSeries(
        diveId: diveId,
        tankId: tankId,
        samples: [
          for (var t = 0; t <= 120; t += 10)
            TankPressureSample(timestamp: t, pressure: 200.0 - t / 10),
        ],
        now: start,
      );

  Future<void> insertProfile(String diveId) =>
      ProfileSeriesRepository().insertSeries(
        diveId: diveId,
        samples: [
          for (var t = 0; t <= 120; t += 10)
            ProfileSample(timestamp: t, depth: t == 0 ? 0.0 : 18.0),
        ],
        now: start,
      );

  Future<void> insertSwitch(String diveId, String tankId, {String? id}) => db
      .into(db.gasSwitches)
      .insert(
        GasSwitchesCompanion.insert(
          id: id ?? 'switch-$diveId-$tankId',
          diveId: diveId,
          timestamp: 60,
          tankId: tankId,
          createdAt: start,
        ),
      );

  setUp(() async {
    db = await setUpTestDatabase();
    repo = GasSharingInputsRepository(db: db);
    for (final diver in ['a', 'b', 'c']) {
      await insertDiver(diver);
    }
  });

  tearDown(tearDownTestDatabase);

  group('findCompanions', () {
    test('every other diver\'s open-circuit dive in the window, nearest '
        'first', () async {
      await insertDive('own', diverId: 'a');
      await insertDive('far', diverId: 'b', offsetMs: 90 * 1000);
      await insertDive('near', diverId: 'c', offsetMs: -20 * 1000);

      final found = await repo.findCompanions('own');

      expect(found.companions.map((c) => c.diveId), ['near', 'far']);
      expect(found.companions.map((c) => c.startOffsetSeconds), [-20, 90]);
      expect(found.revision, isNotNull);
    });

    test('the id breaks a tie in start time', () async {
      await insertDive('own', diverId: 'a');
      await insertDive('z-buddy', diverId: 'b', offsetMs: 30 * 1000);
      await insertDive('m-buddy', diverId: 'c', offsetMs: -30 * 1000);

      final found = await repo.findCompanions('own');

      expect(found.companions.map((c) => c.diveId), ['m-buddy', 'z-buddy']);
    });

    test('leaves out the diver\'s own dives, rebreather dives, plans, drafts '
        'and dives outside the window', () async {
      await insertDive('own', diverId: 'a');
      await insertDive('same-diver', diverId: 'a', offsetMs: 1000);
      await insertDive('ccr', diverId: 'b', offsetMs: 1000, mode: 'ccr');
      await insertDive('plan', diverId: 'b', offsetMs: 2000, planned: true);
      await insertDive('draft', diverId: 'b', offsetMs: 3000, draft: true);
      await insertDive('later', diverId: 'c', offsetMs: 11 * 60 * 1000);

      final found = await repo.findCompanions('own');

      expect(found.companions, isEmpty);
      expect(found.revision, isNull);
    });

    test('a rebreather dive has no companions', () async {
      await insertDive('own', diverId: 'a', mode: 'ccr');
      await insertDive('buddy', diverId: 'b');

      expect((await repo.findCompanions('own')).companions, isEmpty);
    });

    test('the revision moves when a companion\'s pressure series is '
        'replaced without re-stamping the dive', () async {
      await insertDive('own', diverId: 'a');
      await insertDive('buddy', diverId: 'b');
      await insertTank('buddy', 'buddy-tank');
      await insertPressures('buddy', 'buddy-tank');
      final before = (await repo.findCompanions('own')).revision;

      await TankPressureRepository().replaceTankSeriesForTanks('buddy', [
        (
          tankId: 'buddy-tank',
          sourceId: null,
          computerId: null,
          samples: [(timestamp: 0, pressure: 210.0)],
        ),
      ], touchDive: false);

      expect((await repo.findCompanions('own')).revision, isNot(before));
    });

    test('the revision moves when the dive\'s own series change', () async {
      await insertDive('own', diverId: 'a');
      await insertDive('buddy', diverId: 'b');
      await insertTank('own', 'own-tank');
      final before = (await repo.findCompanions('own')).revision;

      await insertPressures('own', 'own-tank');

      expect((await repo.findCompanions('own')).revision, isNot(before));
    });

    test('the revision moves when a companion gains a gas switch', () async {
      await insertDive('own', diverId: 'a');
      await insertDive('buddy', diverId: 'b');
      await insertTank('buddy', 'buddy-tank');
      final before = (await repo.findCompanions('own')).revision;

      await insertSwitch('buddy', 'buddy-tank');

      expect((await repo.findCompanions('own')).revision, isNot(before));
    });

    // Review of #5711: after a peer's clock ran ahead, a new stamp keeps the
    // physical time and moves only the counter.
    test('the revision moves when only a gas switch clock\'s counter '
        'does', () async {
      await insertDive('own', diverId: 'a');
      await insertDive('buddy', diverId: 'b');
      await insertTank('buddy', 'buddy-tank');
      await insertTank('buddy', 'deco-tank');
      await insertSwitch('buddy', 'buddy-tank', id: 'sw');
      Future<void> stamp(String tankId, String hlc) =>
          (db.update(db.gasSwitches)..where((t) => t.id.equals('sw'))).write(
            GasSwitchesCompanion(tankId: Value(tankId), hlc: Value(hlc)),
          );
      await stamp('buddy-tank', '001750000000000:000001:node');
      final before = (await repo.findCompanions('own')).revision;

      await stamp('deco-tank', '001750000000000:000002:node');

      expect((await repo.findCompanions('own')).revision, isNot(before));
    });

    // Review of #5711: two unrelated dives at one depth can show matching
    // pressure patterns, so a dive known to be elsewhere is not a buddy's.
    test('leaves out a dive whose recorded position is far away', () async {
      // About 11 km apart, and 300 m apart.
      await insertSite('reef', 25.0, -80.0);
      await insertSite('wreck', 25.1, -80.0);
      await insertSite('reef-north', 25.0027, -80.0);
      await insertDive('own', diverId: 'a', siteId: 'reef');
      await insertDive('far', diverId: 'b', siteId: 'wreck');
      await insertDive('near', diverId: 'c', siteId: 'reef-north');
      await insertDiver('d');
      await insertDive('unknown', diverId: 'd', offsetMs: 1000);

      final found = await repo.findCompanions('own');

      expect(found.companions.map((c) => c.diveId), ['near', 'unknown']);
    });

    test('the entry fix a computer logged outweighs the site', () async {
      await insertSite('reef', 25.0, -80.0);
      await insertDive('own', diverId: 'a', siteId: 'reef');
      // Filed under the same site, but the computer fixed its entry 11 km
      // away.
      await insertDive(
        'buddy',
        diverId: 'b',
        siteId: 'reef',
        entryFix: (25.1, -80.0),
      );

      expect((await repo.findCompanions('own')).companions, isEmpty);
    });

    test('a (0, 0) position stands for none and rules nothing out', () async {
      await insertSite('reef', 25.0, -80.0);
      await insertSite('unplaced', 0.0, 0.0);
      await insertDive('own', diverId: 'a', siteId: 'reef');
      await insertDive('at-unplaced', diverId: 'b', siteId: 'unplaced');
      // A computer that had no fix logged (0, 0); its site places it.
      await insertDive(
        'no-fix',
        diverId: 'c',
        siteId: 'reef',
        entryFix: (0.0, 0.0),
        offsetMs: 1000,
      );

      final found = await repo.findCompanions('own');

      expect(found.companions.map((c) => c.diveId), ['at-unplaced', 'no-fix']);
    });

    test('the revision moves when a companion comes or goes', () async {
      await insertDive('own', diverId: 'a');
      await insertDive('buddy', diverId: 'b');
      final one = (await repo.findCompanions('own')).revision;

      await insertDive('second', diverId: 'c', offsetMs: 5000);

      expect((await repo.findCompanions('own')).revision, isNot(one));
    });
  });

  group('loadSeries', () {
    setUp(() async {
      await insertDive('own', diverId: 'a');
      await insertTank('own', 'own-tank');
    });

    test('reads the profile and the one cylinder\'s pressure', () async {
      await insertPressures('own', 'own-tank');
      await insertProfile('own');

      final series = await repo.loadSeries('own');

      expect(series, isNotNull);
      expect(series!.depths, hasLength(13));
      expect(series.pressures.first, (t: 0, value: 200.0));
    });

    test('a switch to a cylinder with no transmitter is not judged', () async {
      await insertTank('own', 'pony');
      await insertPressures('own', 'own-tank');
      await insertProfile('own');
      await insertSwitch('own', 'pony');

      expect(await repo.loadSeries('own'), isNull);
    });

    test('a switch onto the monitored cylinder itself is judged', () async {
      await insertPressures('own', 'own-tank');
      await insertProfile('own');
      await insertSwitch('own', 'own-tank');

      expect(await repo.loadSeries('own'), isNotNull);
    });

    test('two cylinders with a series are not judged', () async {
      await insertTank('own', 'stage');
      await insertPressures('own', 'own-tank');
      await insertPressures('own', 'stage');
      await insertProfile('own');

      expect(await repo.loadSeries('own'), isNull);
    });

    test('no profile at all is not judged', () async {
      await insertPressures('own', 'own-tank');

      expect(await repo.loadSeries('own'), isNull);
    });

    test('a profile that could not be read throws rather than reading as '
        'none', () async {
      await insertPressures('own', 'own-tank');
      await insertProfile('own');
      final failing = GasSharingInputsRepository(
        db: db,
        diveRepository: _FailingProfileRepository(),
      );

      await expectLater(
        failing.loadSeries('own'),
        throwsA(isA<GasSharingInputsUnreadable>()),
      );
    });

    // Review of #5711: the pressure repository drops a series it cannot
    // decode, so a broken one must not read as a cylinder with none.
    Future<void> breakSeries(String tankId) =>
        (db.update(
          db.tankPressureSeries,
        )..where((t) => t.tankId.equals(tankId))).write(
          TankPressureSeriesCompanion(
            samples: Value(Uint8List.fromList([0xde, 0xad, 0xbe, 0xef])),
          ),
        );

    test('a pressure series that could not be read throws rather than '
        'reading as none', () async {
      await insertPressures('own', 'own-tank');
      await insertProfile('own');
      await breakSeries('own-tank');

      await expectLater(
        repo.loadSeries('own'),
        throwsA(isA<GasSharingInputsUnreadable>()),
      );
    });

    test('a broken series on a second cylinder still reads as two '
        'cylinders', () async {
      await insertTank('own', 'stage');
      await insertPressures('own', 'own-tank');
      await insertPressures('own', 'stage');
      await insertProfile('own');
      await breakSeries('stage');

      expect(await repo.loadSeries('own'), isNull);
    });
  });
}
