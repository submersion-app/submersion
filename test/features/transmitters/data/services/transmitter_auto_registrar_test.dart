import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart' hide CylinderConfigItem;
import 'package:submersion/core/database/dive_computer_gear_identity.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/cylinder_configs/data/repositories/cylinder_config_repository.dart';
import 'package:submersion/features/cylinder_configs/domain/entities/cylinder_config_item.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/transmitters/data/repositories/transmitter_repository.dart';
import 'package:submersion/features/transmitters/data/services/transmitter_auto_registrar.dart';
import 'package:submersion/features/transmitters/data/services/transmitter_gear_linker.dart';

import '../../../../helpers/test_database.dart';

/// A download that turns up a transmitter serial nobody registered creates
/// its Transmitter item and a registry row the diver has not configured yet
/// (issue #3676).
void main() {
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    await db
        .into(db.divers)
        .insert(
          DiversCompanion.insert(
            id: 'd1',
            name: 'd1',
            createdAt: 0,
            updatedAt: 0,
          ),
        );
  });
  tearDown(tearDownTestDatabase);

  TransmitterAutoRegistrar registrar() =>
      TransmitterAutoRegistrar(nameFor: (serial) => 'Transmitter $serial');

  Future<void> diveWithSerial(
    String diveId,
    String serial, {
    String role = 'stage',
    int at = 0,
    bool planned = false,
  }) async {
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: diveId,
            diverId: const Value('d1'),
            isPlanned: Value(planned),
            diveDateTime: at,
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    await db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion.insert(
            id: 'tank-$diveId',
            diveId: diveId,
            transmitterSerial: Value(serial),
            tankRole: Value(role),
          ),
        );
  }

  group('registerNewSerials', () {
    test('creates one item and one unconfigured row per new serial', () async {
      await diveWithSerial('dive1', '7C0B19');

      final created = await registrar().registerNewSerials([
        '7C0B19',
        '7C0B19',
      ], diverId: 'd1');

      expect(created, {'7C0B19'});
      final rows = await TransmitterRepository().getForDiver('d1');
      expect(rows, hasLength(1));
      final row = rows.single;
      expect(row.id, autoTransmitterRowId('d1', '7C0B19'));
      expect(row.isConfigured, isFalse);
      expect(row.label, 'Transmitter 7C0B19');
      expect(row.role.name, 'stage');
      final item = await (db.select(
        db.equipment,
      )..where((r) => r.id.equals(row.transmitterEquipmentId!))).getSingle();
      expect(item.type, 'transmitter');
      expect(item.name, 'Transmitter 7C0B19');
      expect(item.serialNumber, '7C0B19');
      expect(item.diverId, 'd1');
    });

    test('a serial first seen on an Avelo Hydrotank is set up as back gas '
        '(#4657)', () async {
      // The Hydrotank role is a fact about that dive; the registry's role is
      // the transmitter's default for every dive, Avelo or not.
      await diveWithSerial('dive1', '7C0B19', role: 'hydrotank');

      await registrar().registerNewSerials(['7C0B19'], diverId: 'd1');

      final row = (await TransmitterRepository().getForDiver('d1')).single;
      expect(row.role.name, 'backGas');
    });

    test('a later Hydrotank does not hide the role the serial had before '
        '(#4657)', () async {
      await diveWithSerial('dive1', '7C0B19');
      await diveWithSerial('dive2', '7C0B19', role: 'hydrotank', at: 1000);

      await registrar().registerNewSerials(['7C0B19'], diverId: 'd1');

      final row = (await TransmitterRepository().getForDiver('d1')).single;
      expect(row.role.name, 'stage');
    });

    // Issue #5166: a plan can be dated months ahead.
    test(
      'a plan dated later does not set the role a logged dive reported',
      () async {
        await diveWithSerial('dive1', '7C0B19', role: 'deco');
        await diveWithSerial('plan', '7C0B19', at: 1000, planned: true);

        await registrar().registerNewSerials(['7C0B19'], diverId: 'd1');

        final row = (await TransmitterRepository().getForDiver('d1')).single;
        expect(row.role.name, 'deco');
      },
    );

    test('treats a serial padded with whitespace as the same serial', () async {
      await registrar().registerNewSerials(['7C0B19'], diverId: 'd1');

      final created = await registrar().registerNewSerials([
        ' 7C0B19 ',
      ], diverId: 'd1');

      expect(created, isEmpty);
      expect(await TransmitterRepository().getForDiver('d1'), hasLength(1));
    });

    test('adopts the single existing same-serial transmitter item', () async {
      await db
          .into(db.equipment)
          .insert(
            EquipmentCompanion.insert(
              id: 'tx-gear',
              diverId: const Value('d1'),
              name: 'My transmitter',
              type: 'transmitter',
              serialNumber: const Value('7C0B19'),
              createdAt: 0,
              updatedAt: 0,
            ),
          );

      await registrar().registerNewSerials(['7C0B19'], diverId: 'd1');

      final row = (await TransmitterRepository().getForDiver('d1')).single;
      expect(row.transmitterEquipmentId, 'tx-gear');
    });

    group('an item with the number in its Identifier only (#3367)', () {
      Future<void> insertItem(
        String id, {
        String? identifier,
        String? serial,
        String type = 'transmitter',
        String status = 'active',
        String diverId = 'd1',
      }) async {
        await db
            .into(db.equipment)
            .insert(
              EquipmentCompanion.insert(
                id: id,
                diverId: Value(diverId),
                name: id,
                type: type,
                status: Value(status),
                serialNumber: Value(serial),
                createdAt: 0,
                updatedAt: 0,
              ),
            );
        if (identifier == null) return;
        await db
            .into(db.equipmentAttributes)
            .insert(
              EquipmentAttributesCompanion.insert(
                id: 'attr-$id',
                equipmentId: id,
                attrKey: EquipmentAttrKeys.identifier,
                valueText: Value(identifier),
                createdAt: 0,
                updatedAt: 0,
              ),
            );
      }

      Future<String?> registeredItem() async {
        await registrar().registerNewSerials(['76287'], diverId: 'd1');
        return (await TransmitterRepository().getForDiver(
          'd1',
        )).single.transmitterEquipmentId;
      }

      Future<String?> serialOf(String id) async => (await (db.select(
        db.equipment,
      )..where((t) => t.id.equals(id))).getSingle()).serialNumber;

      final minted = transmitterGearSeedId('d1', '76287');

      for (final typed in ['76287', '076287']) {
        test('"$typed" is adopted and gains the serial', () async {
          await insertItem('mine', identifier: typed);

          expect(await registeredItem(), 'mine');

          expect(await serialOf('mine'), '76287');
          expect(await db.select(db.equipment).get(), hasLength(1));
          final pending = await db.select(db.syncRecords).get();
          expect([
            for (final r in pending) (r.entityType, r.recordId),
          ], contains(('equipment', 'mine')));
        });
      }

      test('open screens hear of the adoption', () async {
        await insertItem('mine', identifier: '76287');
        final ticks = <void>[];
        final sub = db
            .tableUpdates(TableUpdateQuery.onTable(db.equipment))
            .listen((_) => ticks.add(null));
        addTearDown(sub.cancel);

        await registeredItem();
        await pumpEventQueue();

        expect(ticks, isNotEmpty);
      });

      test('the serial number wins over another item\'s Identifier', () async {
        await insertItem('by-identifier', identifier: '76287');
        await insertItem('by-serial', serial: '76287');

        expect(await registeredItem(), 'by-serial');
        expect(await serialOf('by-identifier'), isNull);
      });

      test('an item with a serial number of its own is left alone', () async {
        await insertItem('other', identifier: '76287', serial: '99001');

        expect(await registeredItem(), minted);
        expect(await serialOf('other'), '99001');
      });

      test('two items with the number are not guessed between', () async {
        await insertItem('a', identifier: '76287');
        await insertItem('b', identifier: '76287');

        expect(await registeredItem(), minted);
      });

      test(
        'a cylinder, a wanted item and another diver\'s are not it',
        () async {
          await db
              .into(db.divers)
              .insert(
                DiversCompanion.insert(
                  id: 'd2',
                  name: 'd2',
                  createdAt: 0,
                  updatedAt: 0,
                ),
              );
          await insertItem('cyl', identifier: '76287', type: 'tank');
          await insertItem('wish', identifier: '76287', status: 'wanted');
          await insertItem('theirs', identifier: '76287', diverId: 'd2');

          expect(await registeredItem(), minted);
        },
      );
    });

    test('skips a serial that already has a row', () async {
      await db
          .into(db.transmitters)
          .insert(
            TransmittersCompanion.insert(
              id: 'mine',
              diverId: const Value('d1'),
              label: 'Back gas',
              tankRole: 'backGas',
              transmitterSerial: const Value('7C0B19'),
              createdAt: 0,
              updatedAt: 0,
            ),
          );

      final created = await registrar().registerNewSerials([
        '7C0B19',
      ], diverId: 'd1');

      expect(created, isEmpty);
    });

    test('stages the new row and item for sync', () async {
      await registrar().registerNewSerials(['7C0B19'], diverId: 'd1');

      final pending = await db.select(db.syncRecords).get();
      expect(
        pending.map((r) => r.entityType).toSet(),
        containsAll(['transmitters', 'equipment']),
      );
    });
  });

  test('linkSerials puts the item on every dive carrying the serial and no '
      'others', () async {
    await diveWithSerial('dive1', '7C0B19');
    await diveWithSerial('dive2', ' 7C0B19');
    await diveWithSerial('dive3', '9D0001');
    await registrar().registerNewSerials(['7C0B19'], diverId: 'd1');
    final itemId = (await TransmitterRepository().getForDiver(
      'd1',
    )).single.transmitterEquipmentId!;

    await TransmitterGearLinker().linkSerials(['7C0B19'], diverId: 'd1');

    final links = await db.select(db.diveEquipment).get();
    expect(links.map((l) => (l.diveId, l.equipmentId)).toSet(), {
      ('dive1', itemId),
      ('dive2', itemId),
    });
  });

  test('serialsNeedingSetup names unconfigured rows and rows with no '
      'cylinder', () async {
    await registrar().registerNewSerials(['7C0B19'], diverId: 'd1');
    final repo = TransmitterRepository();
    for (final (id, serial, volume) in [
      ('bare', '4A21F', null),
      ('sized', '5B0000', 11.1),
    ]) {
      await db
          .into(db.transmitters)
          .insert(
            TransmittersCompanion.insert(
              id: id,
              diverId: const Value('d1'),
              label: id,
              tankRole: 'backGas',
              transmitterSerial: Value(serial),
              volumeL: Value(volume),
              createdAt: 0,
              updatedAt: 0,
            ),
          );
    }

    expect(await repo.serialsNeedingSetup('d1'), {'7C0B19', '4A21F'});
  });

  // What a diver who typed the label's 076287 before a download has: their
  // own key, set up, beside the placeholder that download made (#3367).
  group('a set-up key beside a placeholder with the same serial', () {
    setUp(() async {
      await db
          .into(db.equipment)
          .insert(
            EquipmentCompanion.insert(
              id: 'mine',
              diverId: const Value('d1'),
              name: 'Mine',
              type: 'transmitter',
              createdAt: 0,
              updatedAt: 0,
            ),
          );
      await registrar().registerNewSerials(['76287'], diverId: 'd1');
      await db
          .into(db.transmitters)
          .insert(
            TransmittersCompanion.insert(
              id: 'typed',
              diverId: const Value('d1'),
              // Sorts after the placeholder's "Transmitter 76287".
              label: 'Zeagle',
              tankRole: 'sidemountLeft',
              transmitterSerial: const Value('076287'),
              transmitterEquipmentId: const Value('mine'),
              volumeL: const Value(10),
              createdAt: 0,
              updatedAt: 0,
            ),
          );
    });

    test('needs no setup', () async {
      expect(await TransmitterRepository().serialsNeedingSetup('d1'), isEmpty);
    });

    test('opens the item that is set up', () async {
      expect(
        await TransmitterRepository().itemIdForSerial('76287', diverId: 'd1'),
        'mine',
      );
    });

    test('opens the diver\'s item before it names a cylinder too', () async {
      await db
          .update(db.transmitters)
          .write(const TransmittersCompanion(volumeL: Value(null)));

      expect(
        await TransmitterRepository().itemIdForSerial('76287', diverId: 'd1'),
        'mine',
      );
    });

    test('puts the item a configuration names on the dives', () async {
      final placed = transmitterGearSeedId('d1', '76287');
      final configs = CylinderConfigRepository();
      final id = await configs.createConfig(diverId: 'd1', name: 'Doubles');
      await configs.saveItems(id, [
        CylinderConfigItem(
          id: '',
          configId: id,
          tankRole: TankRole.backGas,
          transmitterEquipmentId: placed,
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        ),
      ]);
      await diveWithSerial('dive1', '76287');

      await TransmitterGearLinker().linkSerials(['76287'], diverId: 'd1');

      final links = await db.select(db.diveEquipment).get();
      expect([for (final l in links) l.equipmentId], [placed]);
    });

    Future<void> link(String diveId, String itemId, {String? viaSetId}) => db
        .into(db.diveEquipment)
        .insert(
          DiveEquipmentCompanion.insert(
            diveId: diveId,
            equipmentId: itemId,
            viaSetId: Value(viaSetId),
          ),
        );

    Future<Set<(String, String)>> links() async => {
      for (final l in await db.select(db.diveEquipment).get())
        (l.diveId, l.equipmentId),
    };

    // An earlier version put the placeholder on every past dive.
    test('takes the placeholder\'s place on past dives', () async {
      final placeholder = transmitterGearSeedId('d1', '76287');
      await diveWithSerial('past', '76287');
      await diveWithSerial('new', '76287', at: 1000);
      await diveWithSerial('other', '99001');
      await link('past', placeholder);
      // By hand, on a dive with no such serial.
      await link('other', placeholder);

      await TransmitterGearLinker().linkSerials(['76287'], diverId: 'd1');

      expect(await links(), {
        ('past', 'mine'),
        ('new', 'mine'),
        ('other', placeholder),
      });
      expect([
        for (final d in await db.select(db.deletionLog).get())
          (d.entityType, d.recordId),
      ], contains(('diveEquipment', 'past|$placeholder')));
    });

    test('nor is a second one added beside a link that came with a set, or '
        'an item the diver set up', () async {
      final placeholder = transmitterGearSeedId('d1', '76287');
      await db
          .into(db.equipmentSets)
          .insert(
            EquipmentSetsCompanion.insert(
              id: 'set',
              name: 'Doubles',
              createdAt: 0,
              updatedAt: 0,
            ),
          );
      await diveWithSerial('past', '76287');
      await link('past', placeholder, viaSetId: 'set');
      await TransmitterGearLinker().linkSerials(['76287'], diverId: 'd1');
      expect(await links(), {('past', placeholder)});

      await db.delete(db.diveEquipment).go();
      await link('past', placeholder);
      await (db.update(db.transmitters)..where((t) => t.id.isNotValue('typed')))
          .write(const TransmittersCompanion(isConfigured: Value(true)));
      await TransmitterGearLinker().linkSerials(['76287'], diverId: 'd1');
      expect(await links(), {('past', placeholder)});
    });

    test('puts the item that is set up on the dives', () async {
      await diveWithSerial('dive1', '76287');

      await TransmitterGearLinker().linkSerials(['76287'], diverId: 'd1');

      final links = await db.select(db.diveEquipment).get();
      expect([for (final l in links) l.equipmentId], ['mine']);
    });
  });

  test('itemIdForSerial finds the item through normalization', () async {
    await registrar().registerNewSerials(['7C0B19'], diverId: 'd1');

    expect(
      await TransmitterRepository().itemIdForSerial(' 7C0B19 ', diverId: 'd1'),
      transmitterGearSeedId('d1', '7C0B19'),
    );
    expect(DatabaseService.instance.database, same(db));
  });

  test('registerTransmittersForDives registers and links the serials on just '
      'those dives (#3676)', () async {
    await diveWithSerial('dive1', '7C0B19');
    await diveWithSerial('dive2', '4A21F');

    await registerTransmittersForDives(
      ['dive1'],
      registrar: registrar(),
      linker: TransmitterGearLinker(),
    );

    final rows = await TransmitterRepository().getForDiver('d1');
    expect(rows.map((r) => r.transmitterSerial), ['7C0B19']);
    final links = await db.select(db.diveEquipment).get();
    expect(links.map((l) => (l.diveId, l.equipmentId)), [
      ('dive1', rows.single.transmitterEquipmentId),
    ]);
  });
}
