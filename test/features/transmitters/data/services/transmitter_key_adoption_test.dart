import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart' hide CylinderConfigItem;
import 'package:submersion/core/database/dive_computer_gear_identity.dart';
import 'package:submersion/features/cylinder_configs/data/repositories/cylinder_config_repository.dart';
import 'package:submersion/features/cylinder_configs/domain/entities/cylinder_config_item.dart';
import 'package:submersion/features/equipment/data/services/equipment_item_fold.dart';
import 'package:submersion/features/transmitters/data/repositories/transmitter_repository.dart';
import 'package:submersion/features/transmitters/data/services/transmitter_auto_registrar.dart';
import 'package:submersion/features/transmitters/data/services/transmitter_key_adoption.dart';
import 'package:submersion/features/transmitters/domain/entities/transmitter.dart';

import '../../../../helpers/test_database.dart';

/// A fold that fails, as a closed database would.
class _FailingFold extends EquipmentItemFold {
  @override
  Future<bool> fold({required String fromId, required String intoId}) =>
      Future.error(StateError('database closed'));
}

/// A diver who set a transmitter up by hand, then downloaded before its
/// serial was on the item, has the serial on a placeholder the download made.
/// Giving the serial to their own item moves it there (issue #3367).
void main() {
  late AppDatabase db;
  late TransmitterRepository repo;

  const serial = '76287';
  final at = DateTime.utc(2026, 11, 2);

  Future<void> insertItem(String id, {String name = 'Mine'}) => db
      .into(db.equipment)
      .insert(
        EquipmentCompanion.insert(
          id: id,
          diverId: const Value('d1'),
          name: name,
          type: 'transmitter',
          createdAt: 0,
          updatedAt: 0,
        ),
      );

  /// What the download leaves behind for [serial], through the real path.
  Future<String> registerFromDownload() async {
    await TransmitterAutoRegistrar(
      nameFor: (s) => 'Transmitter $s',
    ).registerNewSerials([serial], diverId: 'd1');
    final row = (await repo.getForDiver(
      'd1',
    )).singleWhere((t) => t.transmitterSerial == serial);
    return row.transmitterEquipmentId!;
  }

  Transmitter keyOn(
    String itemId, {
    String id = 'new-key',
    String? transmitterSerial = serial,
    String? diveComputerId,
    int? channelIndex,
  }) => Transmitter(
    id: id,
    diverId: 'd1',
    transmitterSerial: transmitterSerial,
    diveComputerId: diveComputerId,
    channelIndex: channelIndex,
    label: 'Mine',
    role: TankRole.sidemountLeft,
    volumeL: 10,
    transmitterEquipmentId: itemId,
    isConfigured: true,
    createdAt: at,
    updatedAt: at,
  );

  Future<Transmitter> holderOfSerial() async => (await repo.getForDiver(
    'd1',
  )).singleWhere((t) => t.transmitterSerial == serial);

  Future<void> insertComputer() => db
      .into(db.diveComputers)
      .insert(
        DiveComputersCompanion.insert(
          id: 'dc',
          name: 'dc',
          createdAt: 0,
          updatedAt: 0,
        ),
      );

  Future<bool> itemExists(String id) async =>
      await (db.select(
        db.equipment,
      )..where((t) => t.id.equals(id))).getSingleOrNull() !=
      null;

  setUp(() async {
    db = await setUpTestDatabase();
    repo = TransmitterRepository();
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
    await insertItem('mine');
  });
  tearDown(tearDownTestDatabase);

  group('isUnclaimedKeyFor', () {
    Transmitter holder({
      String id = 'holder',
      String? transmitterSerial = serial,
      String? item = 'placeholder',
      bool isConfigured = false,
      String? diveComputerId,
      int? channelIndex,
    }) => Transmitter(
      id: id,
      diverId: 'd1',
      transmitterSerial: transmitterSerial,
      diveComputerId: diveComputerId,
      channelIndex: channelIndex,
      label: 'Transmitter 76287',
      transmitterEquipmentId: item,
      isConfigured: isConfigured,
      createdAt: at,
      updatedAt: at,
    );

    test('a serial a download registered on another item is unclaimed', () {
      expect(isUnclaimedKeyFor(keyOn('mine'), holder()), isTrue);
    });

    test('compares canonical serials, as the conflict check does', () {
      expect(
        isUnclaimedKeyFor(
          keyOn('mine', transmitterSerial: ' 76287 '),
          holder(),
        ),
        isTrue,
      );
    });

    test('reads the leading zero a label prints as the same serial', () {
      expect(
        isUnclaimedKeyFor(keyOn('mine', transmitterSerial: '076287'), holder()),
        isTrue,
      );
    });

    test('a serial the diver set up elsewhere is theirs to keep', () {
      expect(
        isUnclaimedKeyFor(keyOn('mine'), holder(isConfigured: true)),
        isFalse,
      );
    });

    test('a key already behind this item is not moved to it', () {
      expect(isUnclaimedKeyFor(keyOn('mine'), holder(item: 'mine')), isFalse);
    });

    test('an entry behind no item has nothing to fold', () {
      expect(isUnclaimedKeyFor(keyOn('mine'), holder(item: null)), isFalse);
    });

    test('an entry with no item of its own has nowhere to move it', () {
      final entry = keyOn('mine').copyWith(clearTransmitterEquipmentId: true);
      expect(entry.transmitterEquipmentId, isNull);
      expect(isUnclaimedKeyFor(entry, holder()), isFalse);
    });

    test('a clash on the channel alone is a real conflict', () {
      expect(
        isUnclaimedKeyFor(
          keyOn(
            'mine',
            transmitterSerial: null,
            diveComputerId: 'dc',
            channelIndex: 0,
          ),
          holder(
            transmitterSerial: null,
            diveComputerId: 'dc',
            channelIndex: 0,
          ),
        ),
        isFalse,
      );
    });
  });

  group('two keys of one item', () {
    // The item had the serial number, and its key the label's leading zero,
    // when a download registered the number as a second key (#3367).
    test('saves a key beside another spelling of its serial on the same '
        'item', () async {
      for (final (id, spelling) in [('typed', '0$serial'), ('dl', serial)]) {
        await db
            .into(db.transmitters)
            .insert(
              TransmittersCompanion.insert(
                id: id,
                diverId: const Value('d1'),
                label: id,
                tankRole: 'backGas',
                transmitterSerial: Value(spelling),
                transmitterEquipmentId: const Value('mine'),
                createdAt: 0,
                updatedAt: 0,
              ),
            );
      }
      final typed = (await repo.getById('typed'))!;

      await repo.update(typed.copyWith(role: TankRole.sidemountLeft));

      expect((await repo.getById('typed'))!.role, TankRole.sidemountLeft);
    });

    // The diver typed 076287, saw no download match it, and set up the
    // download's 76287 as well.
    test('saves either of two items set up with one serial', () async {
      await insertItem('other');
      for (final (id, spelling) in [('mine', '0$serial'), ('other', serial)]) {
        await db
            .into(db.transmitters)
            .insert(
              TransmittersCompanion.insert(
                id: id,
                diverId: const Value('d1'),
                label: id,
                tankRole: 'backGas',
                transmitterSerial: Value(spelling),
                transmitterEquipmentId: Value(id),
                createdAt: 0,
                updatedAt: 0,
              ),
            );
      }

      for (final id in ['mine', 'other']) {
        final key = (await repo.getById(id))!;
        await repo.update(key.copyWith(role: TankRole.sidemountLeft));
        expect((await repo.getById(id))!.role, TankRole.sidemountLeft);
      }
    });

    // A download's key stays unconfigured once its item is placed on a
    // configuration, which is how the diver set that one up.
    test('leaves a key whose item is on a configuration', () async {
      await insertItem('doubles');
      for (final (id, spelling, configured) in [
        ('mine', '0$serial', true),
        ('doubles', serial, false),
      ]) {
        await db
            .into(db.transmitters)
            .insert(
              TransmittersCompanion.insert(
                id: id,
                diverId: const Value('d1'),
                label: id,
                tankRole: 'backGas',
                transmitterSerial: Value(spelling),
                transmitterEquipmentId: Value(id),
                isConfigured: Value(configured),
                createdAt: 0,
                updatedAt: 0,
              ),
            );
      }
      final configs = CylinderConfigRepository();
      final config = await configs.createConfig(diverId: 'd1', name: 'Doubles');
      await configs.saveItems(config, [
        CylinderConfigItem(
          id: '',
          configId: config,
          tankRole: TankRole.backGas,
          transmitterEquipmentId: 'doubles',
          createdAt: at,
          updatedAt: at,
        ),
      ]);
      final mine = (await repo.getById('mine'))!;

      await saveTransmitterKey(
        mine.copyWith(role: TankRole.sidemountLeft),
        isNew: false,
        repository: repo,
      );

      expect((await repo.getById('mine'))!.role, TankRole.sidemountLeft);
      expect(
        (await repo.getForEquipment('doubles')).single.transmitterSerial,
        serial,
      );
    });

    test('a setup reaches a key whose serial a placeholder holds', () async {
      await registerFromDownload();
      await db
          .into(db.transmitters)
          .insert(
            TransmittersCompanion.insert(
              id: 'typed',
              diverId: const Value('d1'),
              label: 'Mine',
              tankRole: 'backGas',
              transmitterSerial: const Value('0$serial'),
              transmitterEquipmentId: const Value('mine'),
              createdAt: 0,
              updatedAt: 0,
            ),
          );

      await repo.saveSetup('mine', role: TankRole.sidemountLeft, volumeL: 10);

      final typed = (await repo.getById('typed'))!;
      expect((typed.role, typed.volumeL), (TankRole.sidemountLeft, 10));
    });

    test('refuses a serial the item already has as another key', () async {
      await repo.create(keyOn('mine', id: 'a'));
      await repo.create(keyOn('mine', id: 'b', transmitterSerial: '99001'));
      final b = (await repo.getById('b'))!;

      await expectLater(
        repo.update(b.copyWith(transmitterSerial: '0$serial')),
        throwsA(isA<TransmitterConflictException>()),
      );
    });
  });

  // The diver typed the serial wrong, downloaded, then corrected it: the
  // corrected key lands on the download's row, and the typed one goes.
  group('takeOverKey, for an edited key', () {
    test('replaces the key that was edited', () async {
      await registerFromDownload();
      await repo.create(
        keyOn('mine', id: 'typed-key', transmitterSerial: '76278'),
      );
      final editing = await repo.getById('typed-key');
      final unclaimed = await holderOfSerial();

      final saved = await repo.takeOverKey(
        editing!.copyWith(transmitterSerial: serial),
        unclaimed,
      );

      expect(saved.id, unclaimed.id);
      final left = (await repo.getForEquipment('mine')).single;
      expect(left.id, unclaimed.id);
      expect(left.transmitterSerial, serial);
      expect(await repo.getById('typed-key'), isNull);
    });

    test('does not clash with its own computer and channel', () async {
      await registerFromDownload();
      await insertComputer();
      await repo.create(
        keyOn(
          'mine',
          id: 'typed-key',
          transmitterSerial: '76278',
          diveComputerId: 'dc',
          channelIndex: 3,
        ),
      );
      final editing = await repo.getById('typed-key');

      await repo.takeOverKey(
        editing!.copyWith(transmitterSerial: serial),
        await holderOfSerial(),
      );

      final left = (await repo.getForEquipment('mine')).single;
      expect(left.transmitterSerial, serial);
      expect(left.diveComputerId, 'dc');
      expect(left.channelIndex, 3);
    });
  });

  // The takeover reads the placeholder's row afresh, so what a sync did to it
  // between the clash and the save decides, not the row the clash returned.
  group('takeOverKey, when the row changed since the clash', () {
    Future<void> syncDeletes(Transmitter row) =>
        (db.delete(db.transmitters)..where((t) => t.id.equals(row.id))).go();

    Future<void> syncWrites(Transmitter row, TransmittersCompanion change) =>
        (db.update(
          db.transmitters,
        )..where((t) => t.id.equals(row.id))).write(change);

    test('a placeholder set up meanwhile refuses the save', () async {
      final placeholder = await registerFromDownload();
      final unclaimed = await holderOfSerial();
      await syncWrites(
        unclaimed,
        const TransmittersCompanion(isConfigured: Value(true)),
      );

      await expectLater(
        repo.takeOverKey(keyOn('mine'), unclaimed),
        throwsA(
          isA<TransmitterConflictException>().having(
            (e) => e.existing.id,
            'existing',
            unclaimed.id,
          ),
        ),
      );

      expect((await holderOfSerial()).transmitterEquipmentId, placeholder);
      expect(await repo.getForEquipment('mine'), isEmpty);
    });

    test('a placeholder that let the serial go is left alone', () async {
      final placeholder = await registerFromDownload();
      final unclaimed = await holderOfSerial();
      await syncWrites(
        unclaimed,
        const TransmittersCompanion(transmitterSerial: Value('99')),
      );

      final saved = await repo.takeOverKey(keyOn('mine'), unclaimed);

      expect(saved.id, 'new-key');
      final left = await repo.getById(unclaimed.id);
      expect(left?.transmitterSerial, '99');
      expect(left?.transmitterEquipmentId, placeholder);
      expect(
        (await repo.getForEquipment('mine')).single.transmitterSerial,
        serial,
      );
    });

    test('a placeholder gone meanwhile saves a new key', () async {
      await registerFromDownload();
      final unclaimed = await holderOfSerial();
      await syncDeletes(unclaimed);

      final saved = await repo.takeOverKey(keyOn('mine'), unclaimed);

      expect(saved.id, 'new-key');
      expect((await repo.getById('new-key'))?.transmitterSerial, serial);
    });

    test('a placeholder gone meanwhile saves the edited key', () async {
      await registerFromDownload();
      await repo.create(
        keyOn('mine', id: 'typed-key', transmitterSerial: '76278'),
      );
      final editing = await repo.getById('typed-key');
      final unclaimed = await holderOfSerial();
      await syncDeletes(unclaimed);

      final saved = await repo.takeOverKey(
        editing!.copyWith(transmitterSerial: serial),
        unclaimed,
      );

      expect(saved.id, 'typed-key');
      expect((await repo.getById('typed-key'))?.transmitterSerial, serial);
      // The key was edited in place, so no deletion may reach the peers.
      final logged = await (db.select(
        db.deletionLog,
      )..where((t) => t.recordId.equals('typed-key'))).get();
      expect(logged, isEmpty);
    });

    test('a clash with a third entry refuses before anything moves', () async {
      final placeholder = await registerFromDownload();
      await insertComputer();
      await insertItem('third', name: 'Third');
      await repo.create(
        keyOn(
          'third',
          id: 'third-key',
          transmitterSerial: null,
          diveComputerId: 'dc',
          channelIndex: 2,
        ),
      );

      await expectLater(
        repo.takeOverKey(
          keyOn('mine', diveComputerId: 'dc', channelIndex: 2),
          await holderOfSerial(),
        ),
        throwsA(
          isA<TransmitterConflictException>().having(
            (e) => e.existing.id,
            'existing',
            'third-key',
          ),
        ),
      );

      expect((await holderOfSerial()).transmitterEquipmentId, placeholder);
      expect(await repo.getForEquipment('mine'), isEmpty);
    });
  });

  // Inside an editor's sitting the key is written in its transaction, and
  // the fold, its own History entry, runs after the commit (issue #4527).
  group('writeTransmitterKey and foldTakenOverPlaceholder', () {
    test('a takeover writes the key and leaves the placeholder', () async {
      final placeholder = await registerFromDownload();
      final unclaimed = await holderOfSerial();

      final write = await writeTransmitterKey(
        keyOn('mine'),
        isNew: true,
        repository: repo,
      );

      expect(write.saved.id, unclaimed.id);
      expect(write.tookOver?.id, unclaimed.id);
      expect(await itemExists(placeholder), isTrue);
      expect((await repo.getForEquipment('mine')).single.id, unclaimed.id);
    });

    test('the fold folds what the write took over', () async {
      final placeholder = await registerFromDownload();
      final write = await writeTransmitterKey(
        keyOn('mine'),
        isNew: true,
        repository: repo,
      );

      await foldTakenOverPlaceholder(write);

      expect(await itemExists(placeholder), isFalse);
      expect(await itemExists('mine'), isTrue);
    });

    // An earlier version derived the ids from the serial as it was stored.
    test('the fold folds a placeholder minted with the leading zero', () async {
      final minted = transmitterGearSeedId('d1', '0$serial');
      await insertItem(minted, name: 'Transmitter 0$serial');
      await db
          .into(db.transmitters)
          .insert(
            TransmittersCompanion.insert(
              id: autoTransmitterRowId('d1', '0$serial'),
              diverId: const Value('d1'),
              label: 'Transmitter 0$serial',
              tankRole: 'backGas',
              transmitterSerial: const Value('0$serial'),
              transmitterEquipmentId: Value(minted),
              isConfigured: const Value(false),
              createdAt: 0,
              updatedAt: 0,
            ),
          );

      await saveTransmitterKey(
        keyOn('mine', transmitterSerial: '0$serial'),
        isNew: true,
        repository: repo,
      );

      expect(await itemExists(minted), isFalse);
      expect(await repo.getForEquipment('mine'), hasLength(1));
    });

    test('the fold keeps an item the diver made, which the download only '
        'matched by its serial number', () async {
      await insertItem('handmade', name: 'T2 left');
      await (db.update(db.equipment)..where((t) => t.id.equals('handmade')))
          .write(const EquipmentCompanion(serialNumber: Value(serial)));
      expect(await registerFromDownload(), 'handmade');
      final write = await writeTransmitterKey(
        keyOn('mine'),
        isNew: true,
        repository: repo,
      );

      await foldTakenOverPlaceholder(write);

      expect(await itemExists('handmade'), isTrue);
      expect(await repo.getForEquipment('handmade'), isEmpty);
      expect(
        (await repo.getForEquipment('mine')).single.transmitterSerial,
        serial,
      );
    });

    test('the fold keeps a placeholder that still has another key', () async {
      final placeholder = await registerFromDownload();
      await insertComputer();
      await repo.create(
        keyOn(
          placeholder,
          id: 'channel-key',
          transmitterSerial: null,
          diveComputerId: 'dc',
          channelIndex: 1,
        ),
      );
      final write = await writeTransmitterKey(
        keyOn('mine'),
        isNew: true,
        repository: repo,
      );

      await foldTakenOverPlaceholder(write);

      expect(await itemExists(placeholder), isTrue);
      expect((await repo.getForEquipment(placeholder)).map((t) => t.id), [
        'channel-key',
      ]);
    });

    test(
      'a plain write took nothing over, and the fold does nothing',
      () async {
        await insertItem('other', name: 'Other');
        final write = await writeTransmitterKey(
          keyOn('mine'),
          isNew: true,
          repository: repo,
        );

        expect(write.tookOver, isNull);
        expect(write.saved.id, 'new-key');
        await foldTakenOverPlaceholder(write);
        expect(await itemExists('other'), isTrue);
        expect(await itemExists('mine'), isTrue);
      },
    );

    test('a fold that throws is logged, not passed on', () async {
      final placeholder = await registerFromDownload();
      final write = await writeTransmitterKey(
        keyOn('mine'),
        isNew: true,
        repository: repo,
      );

      await foldTakenOverPlaceholder(write, itemFold: _FailingFold());

      expect(await itemExists(placeholder), isTrue);
    });

    test('a clash with a set-up key still throws', () async {
      await insertItem('theirs', name: 'Theirs');
      await repo.create(keyOn('theirs', id: 'theirs-key'));

      await expectLater(
        writeTransmitterKey(keyOn('mine'), isNew: true, repository: repo),
        throwsA(isA<TransmitterConflictException>()),
      );
    });
  });
}
