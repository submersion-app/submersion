import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_import/data/services/dive_reimport_service.dart';

import '../../../../helpers/removed_cylinders_fixture.dart';
import '../../../../helpers/test_database.dart';

/// A file whose tanks carry no order (Shearwater Cloud, Subsurface) pairs
/// them with the stored cylinders it can tell apart, by transmitter serial
/// or start pressure, never by position alone (issue #4665): a diver who
/// removed or reordered a cylinder must not see another cylinder's readings
/// written onto it.
void main() {
  late AppDatabase db;
  late DiveReimportService service;
  const diveId = 'dive-1';

  setUp(() async {
    db = await setUpTestDatabase();
    service = DiveReimportService(db: db);
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: diveId,
            diveDateTime: 1000,
            createdAt: 1000,
            updatedAt: 1000,
          ),
        );
  });

  tearDown(tearDownTestDatabase);

  Future<void> seed(
    String id,
    int order, {
    double? start,
    double? end,
    double o2 = 21,
    String? serial,
  }) => db
      .into(db.diveTanks)
      .insert(
        DiveTanksCompanion.insert(
          id: id,
          diveId: diveId,
          tankOrder: Value(order),
          startPressure: Value(start),
          endPressure: Value(end),
          o2Percent: Value(o2),
          transmitterSerial: Value(serial),
        ),
      );

  Future<void> resync(List<Map<String, dynamic>> tanks) =>
      service.applyReimport(
        diveId: diveId,
        diveData: {'tanks': tanks},
        now: DateTime(2026, 11, 28),
      );

  Future<DiveTank> row(String id) =>
      (db.select(db.diveTanks)..where((t) => t.id.equals(id))).getSingle();

  Future<List<DiveTank>> rows() =>
      (db.select(db.diveTanks)..where((t) => t.diveId.equals(diveId))).get();

  test('a removed cylinder does not hand its readings to the next', () async {
    // The diver removed the first cylinder, so the pony sits where it was.
    await seed('pony', 1, start: 150, end: 100);

    await resync([
      {'startPressure': 200.0, 'endPressure': 50.0},
      {'startPressure': 150.0, 'endPressure': 110.0},
    ]);

    final pony = await row('pony');
    expect(pony.startPressure, 150.0);
    expect(pony.endPressure, 110.0);
    // Nor is the removed cylinder added back (issue #5520).
    expect(await rows(), hasLength(1));
  });

  test('a file tank that names no stored cylinder is left out while one '
      'is unplaced', () async {
    // The diver corrected the start pressure by hand: nothing says the
    // file's tank is this cylinder, so neither is changed or duplicated.
    await seed('tank-a', 0, start: 180, end: 60);

    await resync([
      {'startPressure': 200.0, 'endPressure': 50.0},
    ]);

    final all = await rows();
    expect(all, hasLength(1));
    expect(all.single.startPressure, 180.0);
    expect(all.single.endPressure, 60.0);
  });

  test('a serial pairs the cylinder whatever its pressure', () async {
    await seed('tank-a', 0, start: 100, serial: '111');

    await resync([
      {'startPressure': 200.0, 'endPressure': 50.0, 'transmitterSerial': '111'},
    ]);

    expect((await row('tank-a')).endPressure, 50.0);
  });

  test('a serial pairs its cylinder before the rest line up', () async {
    // The diver reordered the cylinders; only one has a stored serial, and
    // it names the file's first tank.
    await seed('pony', 0, start: 200);
    await seed('main', 1, start: 200, serial: '222');

    await resync([
      {
        'startPressure': 200.0,
        'endPressure': 150.0,
        'transmitterSerial': '222',
      },
      {'startPressure': 200.0, 'endPressure': 120.0},
    ]);

    expect((await row('main')).endPressure, 150.0);
    expect((await row('pony')).endPressure, 120.0);
  });

  test('a cylinder left as it was keeps its gas switches', () async {
    // The diver corrected the deco cylinder's start pressure, so nothing
    // says the file's second tank is it: it is left as it was, switches too.
    await seed('back', 0, start: 200);
    await seed('deco', 1, start: 180);
    for (final (id, tankId, t) in [
      ('gs-back', 'back', 0),
      ('gs-deco', 'deco', 600),
    ]) {
      await db
          .into(db.gasSwitches)
          .insert(
            GasSwitchesCompanion.insert(
              id: id,
              diveId: diveId,
              tankId: tankId,
              timestamp: t,
              createdAt: 1000,
            ),
          );
    }

    await service.applyReimport(
      diveId: diveId,
      diveData: {
        'tanks': [
          {'startPressure': 200.0, 'endPressure': 60.0},
          {'startPressure': 210.0, 'endPressure': 150.0},
        ],
        'gasSwitches': [
          {'timestamp': 300, 'tankIndex': 0},
          {'timestamp': 600, 'tankIndex': 1},
        ],
      },
      now: DateTime(2026, 11, 28),
    );

    final switches = await (db.select(
      db.gasSwitches,
    )..where((t) => t.diveId.equals(diveId))).get();
    expect(
      {for (final s in switches) (s.tankId, s.timestamp)},
      {('back', 300), ('deco', 600)},
    );
    expect((await row('deco')).startPressure, 180.0);
  });

  Future<void> seedSwitch(String id, String tankId, int timestamp) => db
      .into(db.gasSwitches)
      .insert(
        GasSwitchesCompanion.insert(
          id: id,
          diveId: diveId,
          tankId: tankId,
          timestamp: timestamp,
          createdAt: 1000,
        ),
      );

  Future<List<GasSwitche>> switchRows() =>
      (db.select(db.gasSwitches)..where((t) => t.diveId.equals(diveId))).get();

  Future<Set<(String, int)>> switches() async => {
    for (final s in await switchRows()) (s.tankId, s.timestamp),
  };

  test('a switch naming a cylinder left as it was is not moved onto its '
      'sibling on the same gas', () async {
    // Sidemount on air: the diver corrected the right cylinder's start
    // pressure, so the file's right tank is left out. Its switch names that
    // tank and must not land on the left cylinder because they share a mix
    // (issue #5522).
    await seed('left', 0, start: 200);
    await seed('right', 1, start: 180);
    await seedSwitch('gs-left', 'left', 0);
    await seedSwitch('gs-right', 'right', 600);

    await service.applyReimport(
      diveId: diveId,
      diveData: {
        'tanks': [
          {
            'startPressure': 200.0,
            'endPressure': 60.0,
            'uddfTankId': 'tank-left',
            'uddfGasMixRef': 'mix-air',
          },
          {
            'startPressure': 210.0,
            'endPressure': 70.0,
            'uddfTankId': 'tank-right',
            'uddfGasMixRef': 'mix-air',
          },
        ],
        'gasSwitches': [
          {'timestamp': 300, 'tankRef': 'tank-left', 'gasMixRef': 'mix-air'},
          {'timestamp': 600, 'tankRef': 'tank-right', 'gasMixRef': 'mix-air'},
        ],
      },
      now: DateTime(2026, 11, 28),
    );

    // The left cylinder was placed and the right one left as it was.
    expect((await row('left')).endPressure, 60.0);
    expect((await row('right')).startPressure, 180.0);
    expect((await row('right')).endPressure, isNull);
    expect(await switches(), {('left', 300), ('right', 600)});
    final kept = (await switchRows()).where((s) => s.tankId == 'right');
    expect(kept.single.id, 'gs-right');
  });

  test('a switch by gas alone is not moved off the first cylinder on that '
      'gas when it is left as it was', () async {
    // The import puts a mix-only switch on the first tank carrying the mix.
    // That cylinder is left out of this resync, so the switch must not slide
    // onto the second one (issue #5522).
    await seed('first', 0, start: 180);
    await seed('second', 1, start: 200);
    await seedSwitch('gs-first', 'first', 0);

    await service.applyReimport(
      diveId: diveId,
      diveData: {
        'tanks': [
          {
            'startPressure': 210.0,
            'endPressure': 60.0,
            'uddfGasMixRef': 'mix-air',
          },
          {
            'startPressure': 200.0,
            'endPressure': 70.0,
            'uddfGasMixRef': 'mix-air',
          },
        ],
        'gasSwitches': [
          {'timestamp': 0, 'gasMixRef': 'mix-air'},
        ],
      },
      now: DateTime(2026, 11, 28),
    );

    // The second cylinder was placed and the first left as it was.
    expect((await row('second')).endPressure, 70.0);
    expect((await row('first')).endPressure, isNull);
    expect(await switches(), {('first', 0)});
    expect((await switchRows()).single.id, 'gs-first');
  });

  test('a switch naming a cylinder left as it was does not fall back to '
      'its tank index', () async {
    await seed('back', 0, start: 200);
    await seed('deco', 1, start: 180);
    await seedSwitch('gs-deco', 'deco', 600);

    await service.applyReimport(
      diveId: diveId,
      diveData: {
        'tanks': [
          {'startPressure': 200.0, 'endPressure': 60.0, 'uddfTankId': 'b'},
          {'startPressure': 210.0, 'endPressure': 150.0, 'uddfTankId': 'd'},
        ],
        'gasSwitches': [
          // A stale index that points at the placed back gas.
          {'timestamp': 600, 'tankRef': 'd', 'tankIndex': 0},
        ],
      },
      now: DateTime(2026, 11, 28),
    );

    // The back gas was placed and the deco cylinder left as it was.
    expect((await row('back')).endPressure, 60.0);
    expect((await row('deco')).endPressure, isNull);
    expect(await switches(), {('deco', 600)});
    expect((await switchRows()).single.id, 'gs-deco');
  });

  test(
    'an order the editor renumbered does not pair another cylinder',
    () async {
      // Subsurface and MacDive number tanks by file position. The diver
      // removed the first cylinder, and the editor renumbered the pony to 0,
      // so the file's tank 0 names it by order while its pressure says no.
      await seed('pony', 0, start: 150, end: 100);

      await resync([
        {'order': 0, 'startPressure': 200.0, 'endPressure': 50.0},
        {'order': 1, 'startPressure': 150.0, 'endPressure': 110.0},
      ]);

      final pony = await row('pony');
      expect(pony.startPressure, 150.0);
      expect(pony.endPressure, 110.0);
    },
  );

  test('a start pressure corrected by hand survives a resync', () async {
    await seed('tank-a', 0, start: 180, end: 60);

    await resync([
      {'order': 0, 'startPressure': 200.0, 'endPressure': 50.0},
    ]);

    final all = await rows();
    expect(all, hasLength(1));
    expect(all.single.startPressure, 180.0);
    expect(all.single.endPressure, 60.0);
  });

  test('an order match whose serials differ does not pair', () async {
    await seed('tank-a', 0, start: 200, end: 60, serial: '111');

    await resync([
      {
        'order': 0,
        'startPressure': 200.0,
        'endPressure': 50.0,
        'transmitterSerial': '222',
      },
    ]);

    expect((await row('tank-a')).endPressure, 60.0);
  });

  test('an order match with no stored start pressure still pairs', () async {
    await seed('tank-a', 0);

    await resync([
      {'order': 0, 'startPressure': 200.0, 'endPressure': 50.0},
    ]);

    expect((await row('tank-a')).endPressure, 50.0);
  });

  test('cylinders that line up in order pair by position', () async {
    await seed('a', 0, start: 200);
    await seed('b', 1, start: 200);

    await resync([
      {'startPressure': 200.0, 'endPressure': 60.0},
      {'startPressure': 200.0, 'endPressure': 90.0},
    ]);

    expect((await row('a')).endPressure, 60.0);
    expect((await row('b')).endPressure, 90.0);
  });

  test('a stored cylinder with no start pressure takes the file\'s when '
      'all line up', () async {
    await seed('tank-a', 0);

    await resync([
      {'startPressure': 200.0, 'endPressure': 50.0},
    ]);

    expect((await row('tank-a')).startPressure, 200.0);
  });

  test('a file tank with no stored cylinder left is added', () async {
    await seed('tank-a', 0, start: 200);
    await markCylindersAccounted(db, diveId);

    await resync([
      {'startPressure': 200.0, 'endPressure': 50.0},
      {'startPressure': 150.0, 'endPressure': 100.0},
    ]);

    final all = await rows();
    expect(all, hasLength(2));
    expect((await row('tank-a')).endPressure, 50.0);
  });
}
