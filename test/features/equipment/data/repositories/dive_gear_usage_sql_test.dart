import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/equipment/data/repositories/dive_gear_usage_sql.dart';
import 'package:submersion/features/transmitters/data/repositories/transmitter_repository.dart';

import '../../../../helpers/test_database.dart';

/// Every way an item is on a dive (issue #2853).
void main() {
  late AppDatabase db;
  const t = 1000;

  Future<void> addDiver(String id) => db
      .into(db.divers)
      .insert(
        DiversCompanion.insert(id: id, name: id, createdAt: t, updatedAt: t),
      );

  Future<void> addItem(String id) => db
      .into(db.equipment)
      .insert(
        EquipmentCompanion.insert(
          id: id,
          name: id,
          type: 'other',
          createdAt: t,
          updatedAt: t,
          diverId: const Value('bill'),
        ),
      );

  Future<void> addDive(String id, String diver) => db
      .into(db.dives)
      .insert(
        DivesCompanion.insert(
          id: id,
          diverId: Value(diver),
          diveDateTime: t,
          createdAt: t,
          updatedAt: t,
        ),
      );

  Future<void> addTank(
    String id,
    String dive, {
    String? cylinder,
    String? regulator,
    String? extras,
    String? serial,
  }) => db
      .into(db.diveTanks)
      .insert(
        DiveTanksCompanion.insert(id: id, diveId: dive).copyWith(
          equipmentId: Value(cylinder),
          regulatorEquipmentId: Value(regulator),
          extraRegulatorIds: Value(extras),
          transmitterSerial: Value(serial),
        ),
      );

  Future<void> addTransmitter(String id, String diver, String serial) => db
      .into(db.transmitters)
      .insert(
        TransmittersCompanion.insert(
          id: id,
          label: id,
          tankRole: 'backGas',
          createdAt: t,
          updatedAt: t,
          diverId: Value(diver),
          transmitterSerial: Value(serial),
          transmitterEquipmentId: const Value('txItem'),
        ),
      );

  setUp(() async {
    db = await setUpTestDatabase();
    for (final d in ['bill', 'anna']) {
      await addDiver(d);
    }
    for (final i in ['mask', 'tank', 'reg', 'reg2', 'txItem']) {
      await addItem(i);
    }
    await addDive('b1', 'bill');
    await addDive('a1', 'anna');
  });

  tearDown(tearDownTestDatabase);

  Set<(String, String, String)> asSet(
    List<({String diveId, String equipmentId, String linkKind})> rows,
  ) => {for (final r in rows) (r.diveId, r.equipmentId, r.linkKind)};

  test('one row per way an item is on a dive', () async {
    await db
        .into(db.diveEquipment)
        .insert(
          DiveEquipmentCompanion.insert(diveId: 'b1', equipmentId: 'mask'),
        );
    await addTank('t1', 'b1', cylinder: 'tank', regulator: 'reg', serial: 'A1');
    await addTransmitter('tx', 'bill', 'A1');
    expect(asSet(await gearUsageForDives(db, ['b1'])), {
      ('b1', 'mask', 'gearList'),
      ('b1', 'tank', 'tankCylinder'),
      ('b1', 'reg', 'tankRegulator'),
      ('b1', 'txItem', 'transmitter'),
    });
  });

  test('a blank or all-zero serial is no transmitter', () async {
    await addTank('t1', 'b1', serial: '000');
    await addTank('t2', 'b1', serial: '  ');
    await addTransmitter('tx0', 'bill', '000');
    expect(await gearUsageForDives(db, ['b1']), isEmpty);
  });

  test('a serial stored with its leading zero is on the dives the computer '
      'reported it for (#3367)', () async {
    await addTank('t1', 'b1', serial: '76287');
    await addTransmitter('tx', 'bill', '076287');
    expect(asSet(await gearUsageForDives(db, ['b1'])), {
      ('b1', 'txItem', 'transmitter'),
    });
  });

  // Two entries for one serial (#3367), on two items: the dive counts for
  // the item the gear link picks, and for no other.
  test(
    'a serial on two items is on the one Transmitter.forSerial picks',
    () async {
      await addTank('t1', 'b1', serial: '76287');
      await addItem('txA');
      await addItem('txB');
      await db.customStatement(
        "INSERT INTO cylinder_configs (id, diver_id, name, created_at, "
        "updated_at) VALUES ('cfg', 'bill', 'Doubles', 1, 1)",
      );
      const kinds = {
        'placeholder': TransmittersCompanion(isConfigured: Value(false)),
        // A size on an entry the diver never saved is no setup.
        'unsavedSize': TransmittersCompanion(
          isConfigured: Value(false),
          volumeL: Value(10),
        ),
        'saved': TransmittersCompanion(),
        'noSize': TransmittersCompanion(volumeL: Value(0)),
        'size': TransmittersCompanion(volumeL: Value(10)),
        'cylinder': TransmittersCompanion(equipmentId: Value('tank')),
        'rental': TransmittersCompanion(onRentalCylinders: Value(true)),
        'placed': TransmittersCompanion(isConfigured: Value(false)),
      };
      Future<void> add(
        String id,
        String serial,
        String kind,
        int updated,
      ) async {
        await db
            .into(db.transmitters)
            .insert(
              kinds[kind]!.copyWith(
                id: Value(id),
                diverId: const Value('bill'),
                label: Value(id),
                tankRole: const Value('backGas'),
                transmitterSerial: Value(serial),
                transmitterEquipmentId: Value(id),
                createdAt: const Value(t),
                updatedAt: Value(updated),
              ),
            );
        if (kind == 'placed') {
          await db.customStatement(
            'INSERT INTO cylinder_config_items (id, config_id, tank_role, '
            'transmitter_equipment_id, created_at, updated_at) '
            "VALUES ('i$id', 'cfg', 'backGas', '$id', 1, 1)",
          );
        }
      }

      for (final a in kinds.keys) {
        for (final b in kinds.keys) {
          for (final newer in [t - 1, t, t + 1]) {
            await db.delete(db.transmitters).go();
            await db.delete(db.cylinderConfigItems).go();
            await add('txA', '076287', a, t);
            await add('txB', '76287', b, newer);
            final picked = await TransmitterRepository().itemIdForSerial(
              '76287',
              diverId: 'bill',
            );
            expect(asSet(await gearUsageForDives(db, ['b1'])), {
              ('b1', picked!, 'transmitter'),
            }, reason: '$a beside $b, updated $newer');
          }
        }
      }
    },
  );

  test("a diver's own entry comes before one that names no diver", () async {
    await addTank('t1', 'b1', serial: '76287');
    await addItem('txOld');
    await addTransmitter('own', 'bill', '076287');
    await db
        .into(db.transmitters)
        .insert(
          TransmittersCompanion.insert(
            id: 'old',
            label: 'old',
            tankRole: 'backGas',
            createdAt: t,
            updatedAt: t + 1,
            volumeL: const Value(10),
            transmitterSerial: const Value('76287'),
            transmitterEquipmentId: const Value('txOld'),
          ),
        );
    expect(asSet(await gearUsageForDives(db, ['b1'])), {
      ('b1', 'txItem', 'transmitter'),
    });
  });

  test("a profile's registry does not match another profile's dive", () async {
    await addTank('t1', 'a1', serial: 'A1');
    await addTransmitter('tx', 'bill', 'A1');
    expect(await gearUsageForDives(db, ['a1']), isEmpty);
  });

  test('only the given dives are read', () async {
    await db
        .into(db.diveEquipment)
        .insert(
          DiveEquipmentCompanion.insert(diveId: 'b1', equipmentId: 'mask'),
        );
    await db
        .into(db.diveEquipment)
        .insert(
          DiveEquipmentCompanion.insert(diveId: 'a1', equipmentId: 'mask'),
        );
    expect(asSet(await gearUsageForDives(db, ['a1'])), {
      ('a1', 'mask', 'gearList'),
    });
    expect(await gearUsageForDives(db, const []), isEmpty);
  });

  test('an extra regulator is on the dive too (#3375)', () async {
    await addTank('t1', 'b1', regulator: 'reg', extras: '["reg2"]');
    await addTank('t2', 'b1', extras: 'not json');
    expect(asSet(await gearUsageForDives(db, ['b1'])), {
      ('b1', 'reg', 'tankRegulator'),
      ('b1', 'reg2', 'tankRegulator'),
    });
  });

  test('a non-string entry in the list is no regulator (#3375)', () async {
    await addTank('t1', 'b1', regulator: 'reg', extras: '["reg2",1,null]');
    expect(asSet(await gearUsageForDives(db, ['b1'])), {
      ('b1', 'reg', 'tankRegulator'),
      ('b1', 'reg2', 'tankRegulator'),
    });
  });
}
