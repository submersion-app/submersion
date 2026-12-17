import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';

import '../../../../helpers/test_database.dart';

/// Replace Source of a computer whose cylinders a combine folded into
/// another computer's (issue #5799). The fold keeps one row per cylinder
/// both computers logged and records the folded computer in its
/// `shared_computer_ids`; a re-download of that computer reads the same
/// gases again, and each must find the row it shares, not land beside it
/// as a second copy of the cylinder.
void main() {
  late AppDatabase db;
  late DiveComputerRepository repo;

  final start = DateTime(2026, 6, 1, 9, 0);
  const perdix = 'comp-perdix';
  const petrel = 'comp-petrel';

  setUp(() async {
    db = await setUpTestDatabase();
    repo = DiveComputerRepository();
    for (final id in const [perdix, petrel]) {
      await db.customStatement(
        'INSERT INTO dive_computers (id, name, created_at, updated_at) '
        "VALUES (?, ?, 1, 1)",
        [id, id],
      );
    }
  });
  tearDown(() => tearDownTestDatabase());

  List<ProfilePointData> points(int tankIndex, double startBar) => [
    ProfilePointData(
      timestamp: 0,
      depth: 0,
      pressure: startBar,
      tankIndex: tankIndex,
    ),
    ProfilePointData(
      timestamp: 600,
      depth: 40,
      pressure: startBar - 20,
      tankIndex: tankIndex,
    ),
    ProfilePointData(
      timestamp: 1200,
      depth: 5,
      pressure: startBar - 30,
      tankIndex: tankIndex,
    ),
  ];

  Future<String> download(
    String computerId,
    List<TankData> tanks, {
    required bool isPrimary,
    required bool addMissingTanks,
    List<GasSwitchData> gasSwitches = const [],
    int pressureTank = 0,
  }) => repo.importProfile(
    computerId: computerId,
    profileStartTime: start,
    points: points(pressureTank, 200),
    durationSeconds: 1800,
    maxDepth: 40,
    isPrimary: isPrimary,
    tanks: tanks,
    gasSwitches: gasSwitches,
    addMissingTanks: addMissingTanks,
  );

  Future<List<DiveTank>> tanksOf(String diveId) =>
      (db.select(db.diveTanks)
            ..where((t) => t.diveId.equals(diveId))
            ..orderBy([(t) => OrderingTerm.asc(t.tankOrder)]))
          .get();

  /// The Perdix's cylinders, then the Petrel matched onto its dive, with
  /// [sharedOn] (the Perdix rows by order) recording the Petrel as a combine
  /// leaves them.
  Future<String> combinedDive(
    List<TankData> perdixTanks, {
    required Set<int> sharedOn,
  }) async {
    final diveId = await download(
      perdix,
      perdixTanks,
      isPrimary: true,
      addMissingTanks: true,
    );
    expect(
      await download(
        petrel,
        const [],
        isPrimary: false,
        addMissingTanks: false,
      ),
      diveId,
    );
    final rows = await tanksOf(diveId);
    for (final row in rows) {
      await (db.update(db.diveTanks)..where((t) => t.id.equals(row.id))).write(
        DiveTanksCompanion(
          sharedComputerIds: Value(
            sharedOn.contains(row.tankOrder) ? '["$petrel"]' : '[]',
          ),
        ),
      );
    }
    return diveId;
  }

  /// Replace Source of the Petrel as DiveImportService runs it.
  Future<void> replacePetrel(
    String diveId,
    List<TankData> tanks, {
    List<GasSwitchData> gasSwitches = const [],
    int pressureTank = 0,
  }) async {
    final wasPrimary = await repo.clearSourceAndProfiles(
      diveId: diveId,
      computerId: petrel,
    );
    expect(
      await download(
        petrel,
        tanks,
        isPrimary: wasPrimary,
        addMissingTanks: true,
        gasSwitches: gasSwitches,
        pressureTank: pressureTank,
      ),
      diveId,
    );
  }

  const ean50 = TankData(index: 0, o2Percent: 50, role: 'bailout');
  const tx1749 = TankData(
    index: 1,
    o2Percent: 17,
    hePercent: 49,
    role: 'bailout',
  );
  const diluent = TankData(
    index: 2,
    o2Percent: 18,
    hePercent: 49,
    role: 'diluent',
  );

  test('a gas the Petrel shares with a Perdix cylinder is not added '
      'again', () async {
    final diveId = await combinedDive(
      const [ean50, tx1749, diluent],
      sharedOn: {0, 2},
    );

    await replacePetrel(
      diveId,
      const [
        TankData(index: 0, o2Percent: 50, role: 'bailout'),
        TankData(index: 2, o2Percent: 18, hePercent: 49, role: 'diluent'),
      ],
      gasSwitches: const [
        GasSwitchData(timestamp: 0, depth: 0, toTankIndex: 2),
        GasSwitchData(timestamp: 900, depth: 30, toTankIndex: 0),
      ],
      pressureTank: 2,
    );

    final rows = await tanksOf(diveId);
    expect(rows, hasLength(3), reason: 'no cylinder is duplicated');
    expect(rows.where((t) => t.computerId == petrel), isEmpty);
    final diluentRow = rows.singleWhere((t) => t.tankOrder == 2);
    final ean50Row = rows.singleWhere((t) => t.tankOrder == 0);

    // Its reading lands on the cylinder it shares.
    final series = await (db.select(
      db.tankPressureSeries,
    )..where((t) => t.computerId.equals(petrel))).get();
    expect(series.map((s) => s.tankId), [diluentRow.id]);
    final switches = await (db.select(
      db.gasSwitches,
    )..where((t) => t.computerId.equals(petrel))).get();
    expect(
      {for (final s in switches) s.timestamp: s.tankId},
      {0: diluentRow.id, 900: ean50Row.id},
    );
  });

  test('a second cylinder of a shared gas still gets a row of its '
      'own', () async {
    final diveId = await combinedDive(const [ean50], sharedOn: {0});

    await replacePetrel(diveId, const [
      TankData(index: 0, o2Percent: 50, role: 'bailout'),
      TankData(index: 1, o2Percent: 50, role: 'bailout'),
    ]);

    final rows = await tanksOf(diveId);
    expect(rows, hasLength(2));
    final added = rows.singleWhere((t) => t.computerId == petrel);
    expect(added.sourceTankIndex, 1);
  });

  test('a cylinder of the same mix the Petrel does not share stays '
      'separate', () async {
    final diveId = await combinedDive(const [ean50], sharedOn: const {});

    await replacePetrel(diveId, const [
      TankData(index: 0, o2Percent: 50, role: 'bailout'),
    ]);

    final rows = await tanksOf(diveId);
    expect(rows, hasLength(2));
    expect(rows.where((t) => t.computerId == petrel), hasLength(1));
  });

  test('each gas takes the shared cylinder of its own role', () async {
    final diveId = await combinedDive(
      const [
        TankData(index: 0, o2Percent: 21, role: 'diluent'),
        TankData(index: 1, o2Percent: 21, role: 'bailout'),
      ],
      sharedOn: {0, 1},
    );

    await replacePetrel(
      diveId,
      const [
        TankData(index: 0, o2Percent: 21, role: 'bailout'),
        TankData(index: 1, o2Percent: 21, role: 'diluent'),
      ],
      gasSwitches: const [
        GasSwitchData(timestamp: 0, depth: 0, toTankIndex: 1),
        GasSwitchData(timestamp: 900, depth: 30, toTankIndex: 0),
      ],
    );

    final rows = await tanksOf(diveId);
    expect(rows, hasLength(2));
    final diluentRow = rows.singleWhere((t) => t.tankRole == 'diluent');
    final bailoutRow = rows.singleWhere((t) => t.tankRole == 'bailout');
    final switches = await (db.select(
      db.gasSwitches,
    )..where((t) => t.computerId.equals(petrel))).get();
    expect(
      {for (final s in switches) s.timestamp: s.tankId},
      {0: diluentRow.id, 900: bailoutRow.id},
    );
  });

  test('a shared cylinder the diver gave another role still pairs by its '
      'mix', () async {
    final diveId = await combinedDive(const [diluent], sharedOn: {2});
    await db.customStatement(
      "UPDATE dive_tanks SET tank_role = 'backGas' WHERE dive_id = ?",
      [diveId],
    );

    await replacePetrel(diveId, const [
      TankData(index: 2, o2Percent: 18, hePercent: 49, role: 'diluent'),
    ], pressureTank: 2);

    final rows = await tanksOf(diveId);
    expect(rows, hasLength(1));
    final series = await (db.select(
      db.tankPressureSeries,
    )..where((t) => t.computerId.equals(petrel))).get();
    expect(series.map((s) => s.tankId), [rows.single.id]);
  });

  test('a shared cylinder on another transmitter does not pair', () async {
    final diveId = await combinedDive(
      const [
        TankData(
          index: 0,
          o2Percent: 50,
          role: 'bailout',
          transmitterSerial: '111111',
        ),
      ],
      sharedOn: {0},
    );

    await replacePetrel(diveId, const [
      TankData(
        index: 0,
        o2Percent: 50,
        role: 'bailout',
        transmitterSerial: '222222',
      ),
    ]);

    final rows = await tanksOf(diveId);
    expect(rows, hasLength(2));
    expect(rows.where((t) => t.computerId == petrel), hasLength(1));
  });

  test('the shared cylinder on the same transmitter pairs whatever mix '
      'the computer was set to', () async {
    final diveId = await combinedDive(
      const [
        TankData(
          index: 0,
          o2Percent: 32,
          role: 'bailout',
          transmitterSerial: '111111',
        ),
        TankData(index: 1, o2Percent: 31, role: 'bailout'),
      ],
      sharedOn: {0, 1},
    );

    await replacePetrel(diveId, const [
      TankData(
        index: 0,
        o2Percent: 31,
        role: 'bailout',
        transmitterSerial: '111111',
      ),
    ]);

    final rows = await tanksOf(diveId);
    expect(rows, hasLength(2));
    expect(rows.where((t) => t.computerId == petrel), isEmpty);
    final series = await (db.select(
      db.tankPressureSeries,
    )..where((t) => t.computerId.equals(petrel))).get();
    expect(series.map((s) => s.tankId), [
      rows.singleWhere((t) => t.transmitterSerial != null).id,
    ]);
  });

  test('of two cylinders of a shared gas, the one whose pressures agree '
      'takes the shared row', () async {
    final diveId = await combinedDive(
      const [
        TankData(
          index: 0,
          o2Percent: 50,
          role: 'bailout',
          startPressure: 200,
          endPressure: 120,
        ),
      ],
      sharedOn: {0},
    );

    await replacePetrel(diveId, const [
      TankData(
        index: 0,
        o2Percent: 50,
        role: 'bailout',
        startPressure: 210,
        endPressure: 205,
      ),
      TankData(
        index: 1,
        o2Percent: 50,
        role: 'bailout',
        startPressure: 200,
        endPressure: 120,
      ),
    ]);

    final rows = await tanksOf(diveId);
    expect(rows, hasLength(2));
    final added = rows.singleWhere((t) => t.computerId == petrel);
    expect(added.sourceTankIndex, 0);
    expect(added.startPressure, 210);
  });

  test('a cylinder with no pressure leaves a shared row to the one only '
      'that row fits', () async {
    final diveId = await combinedDive(
      const [
        TankData(index: 0, o2Percent: 50, role: 'bailout', startPressure: 200),
        TankData(index: 1, o2Percent: 50, role: 'bailout', startPressure: 150),
      ],
      sharedOn: {0, 1},
    );

    await replacePetrel(diveId, const [
      TankData(index: 0, o2Percent: 50, role: 'bailout'),
      TankData(index: 1, o2Percent: 50, role: 'bailout', startPressure: 200),
    ]);

    final rows = await tanksOf(diveId);
    expect(rows, hasLength(2), reason: 'both pair, none is added');
    expect(rows.where((t) => t.computerId == petrel), isEmpty);
  });

  test('a cylinder paired on its role gives the row up to one only that '
      'row fits by pressure', () async {
    final diveId = await combinedDive(
      const [
        TankData(index: 0, o2Percent: 50, role: 'bailout', startPressure: 200),
        TankData(index: 1, o2Percent: 50, role: 'stage', startPressure: 150),
      ],
      sharedOn: {0, 1},
    );

    await replacePetrel(diveId, const [
      TankData(index: 0, o2Percent: 50, role: 'bailout'),
      TankData(index: 1, o2Percent: 50, role: 'deco', startPressure: 200),
    ]);

    final rows = await tanksOf(diveId);
    expect(rows, hasLength(2), reason: 'both pair, none is added');
    expect(rows.where((t) => t.computerId == petrel), isEmpty);
  });

  test('a cylinder paired by its transmitter keeps the row', () async {
    final diveId = await combinedDive(
      const [
        TankData(
          index: 0,
          o2Percent: 50,
          role: 'bailout',
          startPressure: 200,
          transmitterSerial: '111111',
        ),
      ],
      sharedOn: {0},
    );

    await replacePetrel(diveId, const [
      TankData(
        index: 0,
        o2Percent: 50,
        role: 'bailout',
        transmitterSerial: '111111',
      ),
      TankData(index: 1, o2Percent: 50, role: 'bailout', startPressure: 200),
    ], pressureTank: 0);

    final rows = await tanksOf(diveId);
    expect(rows, hasLength(2));
    final shared = rows.singleWhere((t) => t.computerId == perdix);
    final series = await (db.select(
      db.tankPressureSeries,
    )..where((t) => t.computerId.equals(petrel))).get();
    expect(series.map((s) => s.tankId), [shared.id]);
    expect(rows.singleWhere((t) => t.computerId == petrel).sourceTankIndex, 1);
  });

  test('a cylinder paired on its role keeps the row when a free one fits '
      'the cylinder left over', () async {
    final diveId = await combinedDive(
      const [
        TankData(index: 0, o2Percent: 50, role: 'bailout'),
        TankData(index: 1, o2Percent: 50, role: 'stage'),
      ],
      sharedOn: {0, 1},
    );

    await replacePetrel(
      diveId,
      const [
        TankData(index: 0, o2Percent: 50, role: 'bailout'),
        TankData(index: 1, o2Percent: 50, role: 'deco'),
      ],
      gasSwitches: const [
        GasSwitchData(timestamp: 0, depth: 0, toTankIndex: 0),
        GasSwitchData(timestamp: 900, depth: 30, toTankIndex: 1),
      ],
    );

    final rows = await tanksOf(diveId);
    expect(rows, hasLength(2), reason: 'both pair, none is added');
    final switches = await (db.select(
      db.gasSwitches,
    )..where((t) => t.computerId.equals(petrel))).get();
    expect(
      {for (final s in switches) s.timestamp: s.tankId},
      {
        0: rows.singleWhere((t) => t.tankRole == 'bailout').id,
        900: rows.singleWhere((t) => t.tankRole == 'stage').id,
      },
    );
  });

  test('a legacy cylinder paired by its order is not paired again as a '
      'shared one', () async {
    final diveId = await combinedDive(const [ean50], sharedOn: {0});
    await db.customStatement(
      'UPDATE dive_tanks SET computer_id = NULL, source_tank_index = NULL '
      'WHERE dive_id = ?',
      [diveId],
    );

    await replacePetrel(diveId, const [
      TankData(index: 0, o2Percent: 50, role: 'bailout'),
      TankData(index: 1, o2Percent: 50, role: 'bailout'),
    ]);

    final rows = await tanksOf(diveId);
    expect(rows, hasLength(2), reason: 'each cylinder has a row of its own');
    expect(rows.singleWhere((t) => t.computerId == petrel).sourceTankIndex, 1);
  });

  group('a cylinder the diver removed', () {
    Future<void> removePetrelCylinder(String diveId, int index) async {
      await (await RemovedCylinders.read(db, diveId))
          .withRemoved([
            RemovedCylinder(
              tankOrder: 9,
              sourceTankIndex: index,
              computerId: petrel,
              o2Percent: 50,
            ),
          ])
          .write(
            db,
            SyncRepository(),
            diveId: diveId,
            now: DateTime.now().millisecondsSinceEpoch,
          );
    }

    test('leaves the shared row to the cylinder still on the dive', () async {
      final diveId = await combinedDive(const [ean50], sharedOn: {0});
      await removePetrelCylinder(diveId, 0);

      await replacePetrel(
        diveId,
        const [
          TankData(index: 0, o2Percent: 50, role: 'bailout'),
          TankData(index: 1, o2Percent: 50, role: 'bailout'),
        ],
        gasSwitches: const [
          GasSwitchData(timestamp: 900, depth: 30, toTankIndex: 1),
        ],
      );

      final rows = await tanksOf(diveId);
      expect(rows, hasLength(1), reason: 'the removed one stays removed');
      final switches = await (db.select(
        db.gasSwitches,
      )..where((t) => t.computerId.equals(petrel))).get();
      expect(switches.map((s) => s.tankId), [rows.single.id]);
    });

    test('loses the shared row to a cylinder still on the dive whose '
        'role differs from the row', () async {
      final diveId = await combinedDive(const [ean50], sharedOn: {0});
      await removePetrelCylinder(diveId, 0);

      await replacePetrel(
        diveId,
        const [
          TankData(index: 0, o2Percent: 50, role: 'bailout'),
          TankData(index: 1, o2Percent: 50, role: 'stage'),
        ],
        gasSwitches: const [
          GasSwitchData(timestamp: 900, depth: 30, toTankIndex: 1),
        ],
      );

      final rows = await tanksOf(diveId);
      expect(rows, hasLength(1), reason: 'the removed one stays removed');
      final switches = await (db.select(
        db.gasSwitches,
      )..where((t) => t.computerId.equals(petrel))).get();
      expect(switches.map((s) => s.tankId), [rows.single.id]);
    });

    test('keeps the shared row on its transmitter from a cylinder still on '
        'the dive that has none', () async {
      final diveId = await combinedDive(
        const [
          TankData(
            index: 0,
            o2Percent: 50,
            role: 'bailout',
            transmitterSerial: '111111',
          ),
        ],
        sharedOn: {0},
      );
      await removePetrelCylinder(diveId, 0);

      await replacePetrel(diveId, const [
        TankData(
          index: 0,
          o2Percent: 50,
          role: 'bailout',
          transmitterSerial: '111111',
        ),
        TankData(index: 1, o2Percent: 50, role: 'bailout'),
      ]);

      final rows = await tanksOf(diveId);
      expect(rows, hasLength(2));
      final shared = rows.singleWhere((t) => t.computerId == perdix);
      final series = await (db.select(
        db.tankPressureSeries,
      )..where((t) => t.computerId.equals(petrel))).get();
      expect(series.map((s) => s.tankId), [shared.id]);
      expect(
        rows.singleWhere((t) => t.computerId == petrel).sourceTankIndex,
        1,
      );
    });

    test('still pairs with the shared row nothing else claims', () async {
      final diveId = await combinedDive(const [ean50], sharedOn: {0});
      await removePetrelCylinder(diveId, 0);

      await replacePetrel(diveId, const [
        TankData(index: 0, o2Percent: 50, role: 'bailout'),
      ]);

      final rows = await tanksOf(diveId);
      expect(rows, hasLength(1));
      final series = await (db.select(
        db.tankPressureSeries,
      )..where((t) => t.computerId.equals(petrel))).get();
      expect(series.map((s) => s.tankId), [rows.single.id]);
    });
  });

  test('a breathing gas never takes a shared suit inflation bottle', () async {
    final diveId = await combinedDive(
      const [TankData(index: 0, o2Percent: 21, role: 'suitInflation')],
      sharedOn: {0},
    );

    await replacePetrel(diveId, const [
      TankData(index: 0, o2Percent: 21, role: 'backGas'),
    ]);

    final rows = await tanksOf(diveId);
    expect(rows, hasLength(2));
    expect(rows.singleWhere((t) => t.computerId == petrel).tankRole, 'backGas');
  });
}
