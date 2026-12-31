import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';

import '../../../../helpers/test_database.dart';

/// Issue #5484: a re-download onto a dive already in the log links each gas
/// switch to a stored cylinder. By gas mix alone, a sidemount pair on one
/// gas (Air Left, Air Right) would put every switch on the first cylinder;
/// where this computer's cylinders share the mix, the slot decides.
void main() {
  late AppDatabase db;
  late DiveComputerRepository repo;

  final start = DateTime(2026, 11, 20, 9, 0);

  setUp(() async {
    db = await setUpTestDatabase();
    repo = DiveComputerRepository();
    await db.customStatement(
      'INSERT INTO dive_computers (id, name, created_at, updated_at) '
      "VALUES ('g2hud', 'G2 HUD', 1, 1)",
    );
  });
  tearDown(() => tearDownTestDatabase());

  const points = [
    ProfilePointData(timestamp: 0, depth: 0, pressure: 200, tankIndex: 0),
    ProfilePointData(timestamp: 600, depth: 20, pressure: 170, tankIndex: 0),
    ProfilePointData(timestamp: 900, depth: 20, pressure: 170, tankIndex: 1),
    ProfilePointData(timestamp: 1500, depth: 15, pressure: 140, tankIndex: 0),
  ];

  const switches = [
    GasSwitchData(timestamp: 0, depth: 0, toTankIndex: 0),
    GasSwitchData(timestamp: 600, depth: 20, toTankIndex: 1),
    GasSwitchData(timestamp: 1200, depth: 18, toTankIndex: 0),
  ];

  Future<String> download(List<TankData> tanks, {bool isPrimary = true}) =>
      repo.importProfile(
        computerId: 'g2hud',
        profileStartTime: start,
        points: points,
        durationSeconds: 1800,
        maxDepth: 20,
        isPrimary: isPrimary,
        tanks: tanks,
        gasSwitches: switches,
        addMissingTanks: true,
      );

  Future<Map<int, String>> tankIdsBySlot(String diveId) async => {
    for (final row in await (db.select(
      db.diveTanks,
    )..where((t) => t.diveId.equals(diveId))).get())
      row.sourceTankIndex!: row.id,
  };

  Future<List<(int, String)>> storedSwitches(String diveId) async {
    final rows =
        await (db.select(db.gasSwitches)
              ..where((t) => t.diveId.equals(diveId))
              ..orderBy([(t) => OrderingTerm.asc(t.timestamp)]))
            .get();
    return [for (final s in rows) (s.timestamp, s.tankId)];
  }

  Future<void> redownload(String diveId, List<TankData> tanks) async {
    final wasPrimary = await repo.clearSourceAndProfiles(
      diveId: diveId,
      computerId: 'g2hud',
    );
    expect(await download(tanks, isPrimary: wasPrimary), diveId);
  }

  test('a sidemount pair on one gas keeps each switch on its own '
      'cylinder', () async {
    const pair = [
      TankData(index: 0, o2Percent: 21, startPressure: 200, endPressure: 95),
      TankData(index: 1, o2Percent: 21, startPressure: 200, endPressure: 100),
    ];
    final diveId = await download(pair);
    await redownload(diveId, pair);

    final slots = await tankIdsBySlot(diveId);
    expect(await storedSwitches(diveId), [
      (0, slots[0]),
      (600, slots[1]),
      (1200, slots[0]),
    ]);
  });

  // Review C1: the dive was downloaded before the setting was on (Air and
  // the EAN22 stand-in stored); the re-download parses Air and Air. Linking
  // by the parsed mix would put the switch to Transmitter 2 on cylinder 1.
  test('a re-download parsed as one gas keeps switches on the stored slot '
      'cylinders', () async {
    final diveId = await download(const [
      TankData(index: 0, o2Percent: 21, startPressure: 200, endPressure: 95),
      TankData(index: 1, o2Percent: 22, startPressure: 200, endPressure: 100),
    ]);
    await redownload(diveId, const [
      TankData(index: 0, o2Percent: 21, startPressure: 200, endPressure: 95),
      TankData(index: 1, o2Percent: 21, startPressure: 200, endPressure: 100),
    ]);

    final slots = await tankIdsBySlot(diveId);
    expect(await storedSwitches(diveId), [
      (0, slots[0]),
      (600, slots[1]),
      (1200, slots[0]),
    ]);
  });

  test('distinct gases still link by mix', () async {
    const deco = [
      TankData(index: 0, o2Percent: 21, startPressure: 200, endPressure: 95),
      TankData(index: 1, o2Percent: 50, startPressure: 200, endPressure: 150),
    ];
    final diveId = await download(deco);
    await redownload(diveId, deco);

    final slots = await tankIdsBySlot(diveId);
    expect(await storedSwitches(diveId), [
      (0, slots[0]),
      (600, slots[1]),
      (1200, slots[0]),
    ]);
  });
}
