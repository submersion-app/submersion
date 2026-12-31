import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' hide Dive;
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';
import 'package:submersion/features/agent_access/data/writes/write_catalog.dart';

import '../../../../helpers/test_database.dart';
import '../records/record_harness.dart';
import 'child_write_harness.dart';

/// Transmitter keys, as the transmitter edit page keeps them: a serial or a
/// computer channel behind a transmitter item, one per diver, whose setup
/// every key of the item shares.
void main() {
  late AppDatabase db;
  late ChildWriteHarness h;
  late List<Set<String>> refreshed;
  const t = kSeedTime;

  Future<void> gear(String id, String type, {String? serial}) => db
      .into(db.equipment)
      .insert(
        EquipmentCompanion.insert(
          id: id,
          name: 'Gear $id',
          type: type,
          createdAt: t,
          updatedAt: t,
          diverId: const Value(kDiverA),
          serialNumber: Value(serial),
        ),
      );

  Map<String, Object?> key(Map<String, Object?> more) => {
    'transmitter_equipment_id': 'tx',
    ...more,
  };

  Future<String> created(Map<String, Object?> fields) async =>
      (await h.run([createOp('transmitters', key(fields))])).created.single.id;

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    refreshed = [];
    h = ChildWriteHarness(
      db,
      catalog: (repositories) => WriteCatalog(
        repositories,
        refreshFindings: (ids) => refreshed.add(ids.toSet()),
      ),
    );
    await h.seed();
    await gear('tx', 'transmitter');
    await gear('al80', 'tank');
    await db
        .into(db.diveComputers)
        .insert(
          DiveComputersCompanion.insert(
            id: 'perdix',
            name: 'Perdix',
            createdAt: t,
            updatedAt: t,
            diverId: const Value(kDiverA),
          ),
        );
  });
  tearDown(() => tearDownTestDatabase());

  test('a key is added, edited and removed', () async {
    final id = await created({
      'transmitter_serial': ' 123456 ',
      'role': 'stage',
      'equipment_id': 'al80',
    });
    final doc = (await h.one('transmitters', id))!;
    expect(doc['transmitter_serial'], '123456');
    expect(doc['label'], 'Gear tx');
    expect(doc['role'], 'stage');
    expect(doc['is_configured'], isTrue);
    expect(refreshed, [
      {'tx'},
    ]);

    await h.run([
      updateOp('transmitters', id, {'volume_l': 11.1}),
    ]);
    expect((await h.one('transmitters', id))!['volume_l'], 11.1);

    await h.run([deleteOp('transmitters', id)]);
    expect(await h.one('transmitters', id), isNull);
  });

  // Issue #5838: a transmitter moved between rented cylinders is set up
  // with no cylinder.
  test('on rental cylinders is stored, drops the cylinder, and stays when a '
      'later write leaves it out', () async {
    final id = await created({
      'transmitter_serial': '123456',
      'equipment_id': 'al80',
      'on_rental_cylinders': true,
    });

    var doc = (await h.one('transmitters', id))!;
    expect(doc['on_rental_cylinders'], isTrue);
    expect(doc['equipment_id'], isNull);

    await h.run([
      updateOp('transmitters', id, {'role': 'stage'}),
    ]);
    doc = (await h.one('transmitters', id))!;
    expect(doc['on_rental_cylinders'], isTrue);
    expect(doc['role'], 'stage');

    await h.run([
      updateOp('transmitters', id, {
        'on_rental_cylinders': false,
        'equipment_id': 'al80',
      }),
    ]);
    doc = (await h.one('transmitters', id))!;
    expect(doc['on_rental_cylinders'], isFalse);
    expect(doc['equipment_id'], 'al80');
  });

  test('a cylinder for a transmitter on rental cylinders is refused until '
      'the switch is turned off', () async {
    final id = await created({
      'transmitter_serial': '123456',
      'on_rental_cylinders': true,
    });

    final plan = await h.preview([
      updateOp('transmitters', id, {'equipment_id': 'al80'}),
    ]);

    expect(plan.items.single.block!.reason, BlockReason.invalidValue);
    expect(plan.items.single.block!.detail, contains('on_rental_cylinders'));
  });

  test('the transmitter write codec rejects surfaceSupply (#5753)', () async {
    // A surface supply hose has no transmitter.
    final plan = await h.preview([
      createOp(
        'transmitters',
        key({'transmitter_serial': '123456', 'role': 'surfaceSupply'}),
      ),
    ]);
    expect(plan.items.single.block!.reason, BlockReason.invalidValue);
  });

  test('a key needs a serial or a computer channel', () async {
    final plan = await h.preview([
      createOp('transmitters', key({'role': 'backGas'})),
      createOp('transmitters', key({'channel_index': 0})),
      createOp('transmitters', key({'transmitter_serial': '000'})),
    ]);

    for (final item in plan.items) {
      expect(item.block!.reason, BlockReason.invalidValue);
    }
  });

  test('a channel round-trips as the read lists it', () async {
    final id = await created({
      'dive_computer_id': 'perdix',
      'channel_index': 0,
    });

    final again = await h.preview([
      updateOp('transmitters', id, {
        'dive_computer_id': 'perdix',
        'channel_index': 0,
      }),
    ]);

    expect(again.unchanged.single.id, id);
  });

  // No silent takeover: the agent updates the key that holds the serial.
  test('a serial another key holds is a duplicate, in a set too', () async {
    await gear('tx2', 'transmitter');
    await created({'transmitter_serial': '777'});

    final plan = await h.preview([
      createOp('transmitters', {
        'transmitter_equipment_id': 'tx2',
        'transmitter_serial': '777',
      }),
      createOp('transmitters', key({'transmitter_serial': '888'})),
      createOp('transmitters', key({'transmitter_serial': '888'})),
    ]);

    expect(plan.items.first.block!.reason, BlockReason.duplicateRecord);
    expect(plan.items.last.block!.reason, BlockReason.duplicateRecord);
  });

  // A placed download key stays unconfigured, and is set up all the same.
  test('a key that shares its serial with one on a configuration can still be '
      'edited (#3367)', () async {
    final first = await created({'transmitter_serial': '076287'});
    await gear('tx2', 'transmitter');
    await db
        .into(db.transmitters)
        .insert(
          TransmittersCompanion.insert(
            id: 'placed',
            diverId: const Value(kDiverA),
            label: 'Transmitter 76287',
            tankRole: 'backGas',
            transmitterSerial: const Value('76287'),
            transmitterEquipmentId: const Value('tx2'),
            isConfigured: const Value(false),
            createdAt: t,
            updatedAt: t,
          ),
        );
    final edit = updateOp('transmitters', first, {'role': 'deco'});
    expect((await h.preview([edit])).items.single.block, isNotNull);

    await db.customStatement(
      "INSERT INTO cylinder_configs (id, diver_id, name, created_at, "
      "updated_at) VALUES ('cfg', '$kDiverA', 'Doubles', 1, 1)",
    );
    await db.customStatement(
      'INSERT INTO cylinder_config_items (id, config_id, tank_role, '
      'transmitter_equipment_id, created_at, updated_at) '
      "VALUES ('i1', 'cfg', 'backGas', 'tx2', 1, 1)",
    );
    expect((await h.preview([edit])).items.single.block, isNull);
  });

  // One serial typed as the label prints it and as a download reports it
  // (issue #3367).
  test('a key that shares its stored serial with another set-up key can still '
      'be edited, and a new clash is refused', () async {
    final first = await created({'transmitter_serial': '76287'});
    await gear('tx2', 'transmitter');
    final other = await created({
      'transmitter_serial': '99001',
      'transmitter_equipment_id': 'tx2',
    });
    await (db.update(db.transmitters)..where((r) => r.id.equals(other))).write(
      const TransmittersCompanion(transmitterSerial: Value('076287')),
    );

    final edit = await h.preview([
      updateOp('transmitters', first, {'role': 'deco'}),
    ]);
    expect(edit.items.single.block, isNull);
    await h.apply(edit);
    expect((await h.one('transmitters', first))!['role'], 'deco');

    // Both in one set: neither takes the serial from the other.
    final both = await h.preview([
      updateOp('transmitters', first, {'role': 'stage'}),
      updateOp('transmitters', other, {'role': 'bailout'}),
    ]);
    expect([for (final i in both.items) i.block], [null, null]);
    await h.apply(both);
    expect((await h.one('transmitters', first))!['role'], 'stage');
    expect((await h.one('transmitters', other))!['role'], 'bailout');

    // Two that take a serial new to both still clash.
    final taken = await h.preview([
      updateOp('transmitters', first, {'transmitter_serial': '42'}),
      updateOp('transmitters', other, {'transmitter_serial': '042'}),
    ]);
    expect(taken.items.first.block, isNull);
    expect(taken.items.last.block!.reason, BlockReason.duplicateRecord);

    final third = await created({'transmitter_serial': '555'});
    final plan = await h.preview([
      updateOp('transmitters', third, {'transmitter_serial': '0076287'}),
    ]);
    expect(plan.items.single.block!.reason, BlockReason.duplicateRecord);
  });

  test('setup fields apply to every key of the item, listed', () async {
    final first = await created({'transmitter_serial': '111'});
    await created({'dive_computer_id': 'perdix', 'channel_index': 1});

    final plan = await h.preview([
      updateOp('transmitters', first, {'role': 'deco'}),
    ]);
    expect(plan.items.single.alsoChanges, {'transmitters': 1});
    await h.apply(plan);

    final roles = {
      for (final row in await db.select(db.transmitters).get()) row.tankRole,
    };
    expect(roles, {'deco'});
  });

  test('an empty item serial takes the key\'s, listed', () async {
    final plan = await h.preview([
      createOp('transmitters', key({'transmitter_serial': '424242'})),
    ]);
    expect(plan.items.single.alsoChanges, {'equipment': 1});
    await h.apply(plan);

    expect((await h.one('equipment', 'tx'))!['serial_number'], '424242');
  });

  test('the listed tank count previews the setup the write gives every '
      'key (#4347)', () async {
    final first = await created({'transmitter_serial': '111'});
    await created({'transmitter_serial': '222'});
    for (final (id, serial) in [('past1', '111'), ('past2', '222')]) {
      await db
          .into(db.diveTanks)
          .insert(
            DiveTanksCompanion.insert(
              id: id,
              diveId: 'd1',
              transmitterSerial: Value(serial),
              // Named already, so only the new size would change them.
              tankName: const Value('Named'),
            ),
          );
    }

    final plan = await h.preview([
      updateOp('transmitters', first, {
        'volume_l': 11.1,
        'apply_to_existing_dives': true,
      }),
    ]);
    expect(plan.items.single.alsoChanges['dive_tanks'], 2);
    await h.apply(plan);

    final volumes = {
      for (final row in await db.select(db.diveTanks).get())
        if (row.id.startsWith('past')) row.volume,
    };
    expect(volumes, {11.1});
  });

  test('applying to past dives fills their tanks, listed', () async {
    await db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion.insert(
            id: 'past',
            diveId: 'd1',
            transmitterSerial: const Value('555'),
          ),
        );

    final plan = await h.preview([
      createOp(
        'transmitters',
        key({
          'transmitter_serial': '555',
          'volume_l': 11.1,
          'apply_to_existing_dives': true,
        }),
      ),
    ]);
    expect(plan.items.single.alsoChanges['dive_tanks'], 1);
    await h.apply(plan);

    final tank = await (db.select(
      db.diveTanks,
    )..where((r) => r.id.equals('past'))).getSingle();
    expect(tank.volume, 11.1);
  });

  test('a cylinder that is not a tank is refused', () async {
    await gear('reg', 'regulator');

    final plan = await h.preview([
      createOp(
        'transmitters',
        key({'transmitter_serial': '1', 'equipment_id': 'reg'}),
      ),
      createOp('transmitters', {
        'transmitter_equipment_id': 'al80',
        'transmitter_serial': '2',
      }),
    ]);

    for (final item in plan.items) {
      expect(item.block!.reason, BlockReason.invalidValue);
    }
  });

  test('two new keys on one computer channel are a duplicate', () async {
    final plan = await h.preview([
      createOp(
        'transmitters',
        key({
          'transmitter_serial': '1',
          'dive_computer_id': 'perdix',
          'channel_index': 2,
        }),
      ),
      createOp(
        'transmitters',
        key({
          'transmitter_serial': '2',
          'dive_computer_id': 'perdix',
          'channel_index': 2,
        }),
      ),
    ]);

    expect(plan.items.last.block!.reason, BlockReason.duplicateRecord);
  });
}
