import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_import/data/services/dive_reimport_service.dart';
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';

import '../../../../helpers/test_database.dart';

/// A cylinder the diver removed stays removed through a resync from the
/// original file (issue #5520): the file still lists it, and before the
/// fix nothing told it from a cylinder the file gained.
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

  Future<void> seed(String id, int order, {double? start, double? end}) => db
      .into(db.diveTanks)
      .insert(
        DiveTanksCompanion.insert(
          id: id,
          diveId: diveId,
          tankOrder: Value(order),
          startPressure: Value(start),
          endPressure: Value(end),
        ),
      );

  Future<void> record(RemovedCylinders value) async {
    await (db.update(db.dives)..where((t) => t.id.equals(diveId))).write(
      DivesCompanion(removedCylinders: Value(value.encode())),
    );
  }

  /// The dive has been checked against its file: a dive with no source
  /// row is recorded under the empty key.
  const accounted = RemovedCylinders(reconciled: {''});

  Future<void> resync(
    List<Map<String, dynamic>> tanks, {
    List<Map<String, dynamic>>? gasSwitches,
  }) => service.applyReimport(
    diveId: diveId,
    diveData: {'tanks': tanks, 'gasSwitches': ?gasSwitches},
    now: DateTime(2026, 12, 8),
  );

  Future<List<DiveTank>> rows() =>
      (db.select(db.diveTanks)..where((t) => t.diveId.equals(diveId))).get();

  const twoTanks = [
    {'order': 0, 'startPressure': 200.0, 'endPressure': 50.0},
    {'order': 1, 'startPressure': 150.0, 'endPressure': 100.0},
  ];

  test('a cylinder the diver removed is not added back', () async {
    await seed('tank-a', 0, start: 200);
    await record(
      accounted.withRemoved([
        const RemovedCylinder(tankOrder: 1, startPressure: 150),
      ]),
    );

    await resync(twoTanks);
    await resync(twoTanks);

    expect((await rows()).map((t) => t.id), ['tank-a']);
  });

  test('a cylinder the file gained is added once the dive is accounted '
      'for', () async {
    await seed('tank-a', 0, start: 200);
    await record(accounted);

    await resync(twoTanks);

    expect(await rows(), hasLength(2));
  });

  test('a dive not yet accounted for adds none of the file\'s cylinders and '
      'records them as removed', () async {
    // Removed before the record existed: nothing says so but the gap.
    await seed('tank-a', 0, start: 200);

    await resync(twoTanks);
    final stored = await RemovedCylinders.read(db, diveId);
    await resync(twoTanks);

    expect((await rows()).map((t) => t.id), ['tank-a']);
    expect(stored.isReconciled(null), isTrue);
    expect(stored.removed.map((c) => c.tankOrder), [1]);
    expect(stored.removed.single.startPressure, 150.0);
  });

  test('a dive stays unaccounted for while a stored cylinder may be the '
      'file\'s unplaced one', () async {
    // The diver corrected A's start pressure by hand, so nothing pairs it;
    // C was removed before the record existed.
    await seed('tank-a', 0, start: 180);
    const file = [
      {'startPressure': 200.0, 'endPressure': 50.0},
      {'startPressure': 150.0, 'endPressure': 100.0},
    ];

    await resync(file);
    final first = await RemovedCylinders.read(db, diveId);
    // The diver puts A's pressure back: A now pairs, and C is the gap.
    await (db.update(db.diveTanks)..where((t) => t.id.equals('tank-a'))).write(
      const DiveTanksCompanion(startPressure: Value(200)),
    );
    await resync(file);

    expect(first.isReconciled(null), isFalse);
    expect((await rows()).map((t) => t.id), ['tank-a']);
    final second = await RemovedCylinders.read(db, diveId);
    expect(second.isReconciled(null), isTrue);
    expect(second.removed.single.startPressure, 150.0);
  });

  test('a dive with no cylinders takes every one the file lists', () async {
    await resync(twoTanks);

    expect(await rows(), hasLength(2));
  });

  test('a removed cylinder known by its start pressure stays removed when '
      'the file gives no order', () async {
    // The diver removed the first cylinder, so the pony sits where it was.
    await seed('pony', 1, start: 150, end: 100);
    await record(
      accounted.withRemoved([
        const RemovedCylinder(tankOrder: 0, startPressure: 200),
      ]),
    );

    await resync([
      {'startPressure': 200.0, 'endPressure': 50.0},
      {'startPressure': 150.0, 'endPressure': 110.0},
    ]);

    final all = await rows();
    expect(all.map((t) => t.id), ['pony']);
    expect(all.single.endPressure, 110.0);
  });

  test('a gas switch to a removed cylinder is not written', () async {
    await seed('tank-a', 0, start: 200);
    await record(
      accounted.withRemoved([
        const RemovedCylinder(tankOrder: 1, startPressure: 150),
      ]),
    );

    await resync(
      twoTanks,
      gasSwitches: [
        {'timestamp': 300, 'tankIndex': 0},
        {'timestamp': 600, 'tankIndex': 1},
      ],
    );

    final switches = await db.select(db.gasSwitches).get();
    expect(switches.map((s) => (s.timestamp, s.tankId)), [(300, 'tank-a')]);
  });

  test('a cylinder the diver adds back takes the file\'s tank before the '
      'removed one does', () async {
    await seed('tank-a', 0, start: 200);
    await seed('tank-b', 1);
    await record(
      accounted.withRemoved([
        const RemovedCylinder(tankOrder: 1, startPressure: 150),
      ]),
    );

    await resync(twoTanks);

    final all = await rows();
    expect(all.map((t) => t.id), unorderedEquals(['tank-a', 'tank-b']));
    expect(all.firstWhere((t) => t.id == 'tank-b').startPressure, 150.0);
  });

  test('the record is written only where something changed', () async {
    await seed('tank-a', 0, start: 200);
    await record(accounted);

    await resync([twoTanks.first]);

    expect(
      (await RemovedCylinders.read(db, diveId)).encode(),
      accounted.encode(),
    );
  });
}
