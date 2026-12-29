import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart'
    show
        AppDatabase,
        DiveComputersCompanion,
        DiveDataSourcesCompanion,
        DiversCompanion,
        DivesCompanion,
        DiveTanksCompanion;
import 'package:submersion/features/trips/data/repositories/trip_cylinder_repository.dart';
import 'package:submersion/features/trips/data/repositories/trip_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/entities/trip_cylinder.dart';

import '../../../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late TripCylinderRepository repository;
  late String tripId;
  late String otherTripId;
  late TripCylinder slot;
  late TripCylinder foreignSlot;

  final at = DateTime.utc(2026, 3, 9, 9);

  Future<String> trip(String name) async => (await TripRepository().createTrip(
    Trip(
      id: '',
      name: name,
      startDate: DateTime(2026, 3, 8),
      endDate: DateTime(2026, 3, 14),
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    ),
  )).id;

  Future<TripCylinder> cylinder(String trip, String label) =>
      repository.createCylinder(
        TripCylinder(
          id: '',
          tripId: trip,
          label: label,
          createdAt: at,
          updatedAt: at,
        ),
      );

  Future<void> dive(
    String id,
    int hour, {
    String? trip,
    String? diver,
    bool planned = false,
  }) => db
      .into(db.dives)
      .insert(
        DivesCompanion.insert(
          id: id,
          diveDateTime: DateTime.utc(2026, 3, 9, hour).millisecondsSinceEpoch,
          tripId: Value(trip ?? tripId),
          diverId: Value(diver),
          createdAt: 1,
          updatedAt: 1,
        ).copyWith(isPlanned: Value(planned)),
      );

  Future<void> tankOn(
    String id,
    String diveId, {
    String? slotId,
    int order = 0,
    double? volume,
    String? computerId,
    String? sourceId,
    String? sharedComputerIds,
    double o2 = 32,
  }) => db
      .into(db.diveTanks)
      .insert(
        DiveTanksCompanion.insert(id: id, diveId: diveId).copyWith(
          tripCylinderId: Value(slotId),
          tankOrder: Value(order),
          volume: Value(volume),
          computerId: Value(computerId),
          sourceId: Value(sourceId),
          sharedComputerIds: Value(sharedComputerIds),
          startPressure: const Value(200),
          endPressure: const Value(60),
          o2Percent: Value(o2),
        ),
      );

  setUp(() async {
    db = await setUpTestDatabase();
    repository = TripCylinderRepository();
    tripId = await trip('Bonaire');
    otherTripId = await trip('Curacao');
    slot = await cylinder(tripId, 'Truck 1');
    foreignSlot = await cylinder(otherTripId, 'Reef 1');
    for (final id in ['a', 'b']) {
      await db
          .into(db.divers)
          .insert(
            DiversCompanion.insert(
              id: id,
              name: 'Diver $id',
              createdAt: 1,
              updatedAt: 1,
            ),
          );
    }
  });

  tearDown(tearDownTestDatabase);

  test('record tanks carry the diver, size and mix, in dive order', () async {
    await dive('d2', 11, diver: 'b');
    await dive('d1', 9, diver: 'a');
    await tankOn('t2', 'd2', slotId: slot.id, volume: 11.1);
    await tankOn('t1', 'd1', slotId: slot.id, volume: 12);
    await tankOn('t0', 'd1'); // unlinked: not a record tank
    final tanks = await repository.getGasRecordTanksForTrip(tripId);
    expect(tanks.map((t) => t.tankId), ['t1', 't2']);
    expect(tanks.first.diverName, 'Diver a');
    expect(tanks.first.volume, 12);
    expect(tanks.first.startPressure, 200);
    expect(tanks.first.gasMix.o2, 32);
    expect(tanks.first.entryTime, DateTime.utc(2026, 3, 9, 9));
    expect(tanks.first.tripCylinderId, slot.id);
  });

  test('record tanks skip planned dives: no gas was breathed', () async {
    // Issue #2660: one rule for planned dives across the board, the
    // forecast and the record. A planned dive uses no gas until logged.
    await dive('d1', 9, diver: 'a');
    await dive('d2', 13, diver: 'a', planned: true);
    await tankOn('t1', 'd1', slotId: slot.id);
    await tankOn('t2', 'd2', slotId: slot.id);
    final tanks = await repository.getGasRecordTanksForTrip(tripId);
    expect(tanks.map((t) => t.tankId), ['t1']);
  });

  test('unlinked tanks skip planned dives, include foreign links', () async {
    await dive('d1', 9, diver: 'a');
    await dive('d3', 13, planned: true);
    await dive('d4', 15, trip: otherTripId);
    await tankOn('t1', 'd1', slotId: slot.id);
    await tankOn('t2', 'd1', order: 1); // no link: a gap
    await tankOn('t3', 'd1', order: 2, slotId: foreignSlot.id); // other trip
    await tankOn('t4', 'd3'); // planned dive: not a gap
    await tankOn('t5', 'd4'); // another trip's dive: not ours
    final gaps = await repository.getUnlinkedTanksForTrip(tripId);
    expect(gaps.map((g) => g.tankId), ['t2', 't3']);
    expect(gaps.first.diverName, 'Diver a');
    expect(gaps.first.diveId, 'd1');
  });

  test('gaps are numbered in gas order, counting every cylinder of the dive '
      '(issue #5806)', () async {
    await dive('d1', 9);
    await tankOn('rich', 'd1', o2: 50);
    await tankOn('linked', 'd1', order: 1, slotId: slot.id, o2: 21);
    await tankOn('lean', 'd1', order: 2, o2: 18);
    final gaps = await repository.getUnlinkedTanksForTrip(tripId);
    expect(
      {for (final g in gaps) g.tankId: g.tankNumber},
      {'lean': 1, 'rich': 3},
    );
  });

  test('a gap names the computer its tank row came from', () async {
    // Issue #2661: a dive from two computers whose tank rows were not
    // consolidated. The sheet tells the rows apart by their computer.
    await db
        .into(db.diveComputers)
        .insert(
          DiveComputersCompanion.insert(
            id: 'perdix',
            name: 'Perdix',
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    await dive('d1', 9, diver: 'a');
    await tankOn('t1', 'd1');
    await tankOn('t2', 'd1', order: 1, computerId: 'perdix');
    final gaps = await repository.getUnlinkedTanksForTrip(tripId);
    expect(gaps.map((g) => (g.tankId, g.computerId)), [
      ('t1', null),
      ('t2', 'perdix'),
    ]);
  });

  test('a gap carries the computers that share its cylinder (#5804)', () async {
    await dive('d1', 9, diver: 'a');
    await tankOn('t1', 'd1', sharedComputerIds: '["petrel"]');
    await tankOn('t2', 'd1', order: 1);
    final gaps = await repository.getUnlinkedTanksForTrip(tripId);
    expect(gaps.map((g) => g.tankId), ['t1', 't2']);
    expect(gaps.map((g) => g.sharedComputerIds), [
      ['petrel'],
      null,
    ]);
  });

  test('a gap names the source its tank row came from (#2716)', () async {
    await dive('d1', 9, diver: 'a');
    for (final id in ['src-a', 'src-b']) {
      await db
          .into(db.diveDataSources)
          .insert(
            DiveDataSourcesCompanion.insert(
              id: id,
              diveId: 'd1',
              importedAt: DateTime.utc(2026),
              createdAt: DateTime.utc(2026),
            ),
          );
    }
    await tankOn('t1', 'd1', sourceId: 'src-a');
    await tankOn('t2', 'd1', order: 1, sourceId: 'src-b');
    final gaps = await repository.getUnlinkedTanksForTrip(tripId);
    expect(gaps.map((g) => (g.tankId, g.sourceId)), [
      ('t1', 'src-a'),
      ('t2', 'src-b'),
    ]);
  });

  test('a trip with no dives has an empty record', () async {
    expect(await repository.getGasRecordTanksForTrip(tripId), isEmpty);
    expect(await repository.getUnlinkedTanksForTrip(tripId), isEmpty);
  });

  // A suit inflation bottle is not breathed (issue #4243).
  test('a suit inflation bottle is read as such and is no gap', () async {
    await dive('d1', 9);
    await tankOn('suit-linked', 'd1', slotId: slot.id, volume: 0.85);
    await tankOn('suit-loose', 'd1', order: 1);
    await tankOn('back-loose', 'd1', order: 2);
    for (final id in ['suit-linked', 'suit-loose']) {
      await (db.update(db.diveTanks)..where((t) => t.id.equals(id))).write(
        const DiveTanksCompanion(tankRole: Value('suitInflation')),
      );
    }

    final record = await repository.getGasRecordTanksForTrip(tripId);
    expect(record.single.breathing, isFalse);

    final gaps = await repository.getUnlinkedTanksForTrip(tripId);
    expect(gaps.map((t) => t.tankId), ['back-loose']);
  });

  // A hose can never hold a slot (issue #5753), so it is no gap either.
  test('a surface supply hose is no gap', () async {
    await dive('d1', 9);
    await tankOn('hose', 'd1');
    await tankOn('bail-loose', 'd1', order: 1);
    await (db.update(db.diveTanks)..where((t) => t.id.equals('hose'))).write(
      const DiveTanksCompanion(tankRole: Value('surfaceSupply')),
    );

    final gaps = await repository.getUnlinkedTanksForTrip(tripId);
    expect(gaps.map((t) => t.tankId), ['bail-loose']);
  });
}
