import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/features/change_log/data/services/change_log_settler.dart';
import 'package:submersion/features/dive_computer/data/services/dive_computer_item_merge.dart';
import 'package:submersion/features/equipment/data/services/equipment_item_fold.dart';

import '../../../../core/database/change_log/change_log_support.dart';
import '../../../../helpers/test_database.dart';

/// A fold that refuses every item, as one does when a device still stands
/// for it.
class _RefusingFold extends EquipmentItemFold {
  @override
  Future<bool> fold({required String fromId, required String intoId}) async =>
      false;
}

/// Merging Dive Computer items (issue #5840): every registration behind
/// them folds into one, which is bound to the item the diver keeps, and
/// every other item folds into that item.
void main() {
  late AppDatabase db;
  late DiveComputerItemMerge service;

  Future<void> diver(String id) => db
      .into(db.divers)
      .insert(
        DiversCompanion(
          id: Value(id),
          name: Value(id),
          createdAt: const Value(1000),
          updatedAt: const Value(1000),
        ),
      );

  Future<void> item(
    String id, {
    String name = 'Perdix',
    String type = 'computer',
    String diverId = 'diver-1',
    String notes = '',
  }) => db
      .into(db.equipment)
      .insert(
        EquipmentCompanion.insert(
          id: id,
          diverId: Value(diverId),
          name: name,
          type: type,
          notes: Value(notes),
          createdAt: 1000,
          updatedAt: 1000,
        ),
      );

  Future<void> computer(
    String id, {
    required String? equipmentId,
    String name = 'Shearwater Research Perdix 2 Ti',
    int diveCount = 0,
    String diverId = 'diver-1',
    String notes = '',
  }) => db
      .into(db.diveComputers)
      .insert(
        DiveComputersCompanion(
          id: Value(id),
          diverId: Value(diverId),
          name: Value(name),
          manufacturer: const Value('Shearwater Research'),
          model: const Value('Perdix 2'),
          serialNumber: const Value('1A2B3C4D'),
          diveCount: Value(diveCount),
          equipmentId: Value(equipmentId),
          notes: Value(notes),
          createdAt: const Value(1000),
          updatedAt: const Value(1000),
        ),
      );

  Future<void> dive(String id, {String? computerId}) => db
      .into(db.dives)
      .insert(
        DivesCompanion(
          id: Value(id),
          diverId: const Value('diver-1'),
          diveDateTime: const Value(1000),
          computerId: Value(computerId),
          createdAt: const Value(1000),
          updatedAt: const Value(1000),
        ),
      );

  Future<void> gearOnDive(String diveId, String equipmentId) => db
      .into(db.diveEquipment)
      .insert(
        DiveEquipmentCompanion.insert(diveId: diveId, equipmentId: equipmentId),
      );

  Future<DiveComputer?> computerRow(String id) => (db.select(
    db.diveComputers,
  )..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<Set<String>> itemIds() async => {
    for (final r in await db.select(db.equipment).get()) r.id,
  };

  Future<Set<String>> computerIds() async => {
    for (final r in await db.select(db.diveComputers).get()) r.id,
  };

  Future<Set<String>> gearOn(String diveId) async => {
    for (final r in await (db.select(
      db.diveEquipment,
    )..where((t) => t.diveId.equals(diveId))).get())
      r.equipmentId,
  };

  setUp(() async {
    db = await setUpTestDatabase();
    service = DiveComputerItemMerge();
    await diver('diver-1');
  });

  tearDown(tearDownTestDatabase);

  test('keeping the hand-added item rebinds the registration and folds the '
      'twin', () async {
    await item('hand');
    await item('twin', name: 'Shearwater Research Perdix 2 Ti');
    await computer('c1', equipmentId: 'twin');
    await db
        .into(db.serviceRecords)
        .insert(
          ServiceRecordsCompanion.insert(
            id: 'rec',
            equipmentId: 'twin',
            serviceCategory: 'battery',
            serviceDate: 1,
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    await dive('d1', computerId: 'c1');
    await gearOnDive('d1', 'twin');

    final result = await service.merge(
      itemIds: ['hand', 'twin'],
      keepItemId: 'hand',
    );

    expect(result.keptItemId, 'hand');
    expect(result.foldedItemIds, ['twin']);
    expect(result.survivorComputerId, 'c1');
    expect(result.mergedComputerIds, isEmpty);
    expect((await computerRow('c1'))!.equipmentId, 'hand');
    expect(await itemIds(), {'hand'});
    final record = await (db.select(
      db.serviceRecords,
    )..where((t) => t.id.equals('rec'))).getSingle();
    expect(record.equipmentId, 'hand');
    expect(await gearOn('d1'), {'hand'});
    final pending = await (db.select(
      db.syncRecords,
    )..where((t) => t.entityType.equals('diveComputers'))).get();
    expect(pending.map((r) => r.recordId), contains('c1'));
  });

  test(
    'keeping the downloaded item folds the hand-added one into it',
    () async {
      await item('hand');
      await item('twin', name: 'Shearwater Research Perdix 2 Ti');
      await computer('c1', equipmentId: 'twin');

      final result = await service.merge(
        itemIds: ['hand', 'twin'],
        keepItemId: 'twin',
      );

      expect(result.foldedItemIds, ['hand']);
      expect((await computerRow('c1'))!.equipmentId, 'twin');
      expect(await itemIds(), {'twin'});
    },
  );

  test("the registration takes the kept item's name and notes", () async {
    await item('hand', name: 'My Perdix', notes: 'Bought used');
    await item(
      'twin',
      name: 'Shearwater Research Perdix 2 Ti',
      notes: 'From the first download',
    );
    await computer('c1', equipmentId: 'twin');

    await service.merge(itemIds: ['hand', 'twin'], keepItemId: 'hand');

    final kept = await (db.select(
      db.equipment,
    )..where((t) => t.id.equals('hand'))).getSingle();
    final row = (await computerRow('c1'))!;
    expect(row.name, 'My Perdix');
    expect(row.notes, kept.notes);
    expect(kept.notes, contains('Bought used'));
  });

  test(
    'three items with the hand-added one kept merge both registrations',
    () async {
      await item('hand');
      await item('gear-a');
      await item('gear-b');
      await computer('c-a', equipmentId: 'gear-a', diveCount: 3);
      await computer('c-b', equipmentId: 'gear-b', diveCount: 84);
      await dive('da', computerId: 'c-a');
      await gearOnDive('da', 'gear-a');
      // The survivor is picked on the dives a registration actually has.
      await dive('db1', computerId: 'c-b');
      await dive('db2', computerId: 'c-b');

      final result = await service.merge(
        itemIds: ['hand', 'gear-a', 'gear-b'],
        keepItemId: 'hand',
      );

      expect(result.survivorComputerId, 'c-b');
      expect(result.mergedComputerIds, ['c-a']);
      expect(await computerIds(), {'c-b'});
      expect((await computerRow('c-b'))!.equipmentId, 'hand');
      expect(await itemIds(), {'hand'});
      expect(await gearOn('da'), {'hand'});
    },
  );

  test('two hand-added items fold with no registration touched', () async {
    await item('hand-1');
    await item('hand-2');

    final result = await service.merge(
      itemIds: ['hand-1', 'hand-2'],
      keepItemId: 'hand-2',
    );

    expect(result.survivorComputerId, isNull);
    expect(result.foldedItemIds, ['hand-1']);
    expect(await itemIds(), {'hand-2'});
  });

  test(
    'one item with two registrations merges them and keeps the item',
    () async {
      await item('gear-x');
      await computer('c1', equipmentId: 'gear-x', diveCount: 9);
      await computer('c2', equipmentId: 'gear-x');

      final result = await service.merge(
        itemIds: ['gear-x'],
        keepItemId: 'gear-x',
      );

      expect(result.survivorComputerId, 'c1');
      expect(result.mergedComputerIds, ['c2']);
      expect(result.foldedItemIds, isEmpty);
      expect(await computerIds(), {'c1'});
      expect(await itemIds(), {'gear-x'});
    },
  );

  test('items of two divers throw ArgumentError and write nothing', () async {
    await diver('diver-2');
    await item('hand');
    await item('theirs', diverId: 'diver-2');

    await expectLater(
      service.merge(itemIds: ['hand', 'theirs'], keepItemId: 'hand'),
      throwsArgumentError,
    );
    expect(await itemIds(), {'hand', 'theirs'});
  });

  test('a non-computer item throws ArgumentError', () async {
    await item('hand');
    await item('reg', type: 'regulator');

    await expectLater(
      service.merge(itemIds: ['hand', 'reg'], keepItemId: 'hand'),
      throwsArgumentError,
    );
    expect(await itemIds(), {'hand', 'reg'});
  });

  test('a missing item throws StateError', () async {
    await item('hand');

    await expectLater(
      service.merge(itemIds: ['hand', 'gone'], keepItemId: 'hand'),
      throwsStateError,
    );
  });

  test('a dive the diver took the twin off stays off the kept item', () async {
    await item('hand');
    await item('twin');
    await computer('c1', equipmentId: 'twin');
    await dive('d2', computerId: 'c1');
    await SyncRepository().logDeletion(
      entityType: 'diveEquipment',
      recordId: 'd2|twin',
    );

    await service.merge(itemIds: ['hand', 'twin'], keepItemId: 'hand');

    expect(await gearOn('d2'), isEmpty);
  });

  test('countAffectedDives counts registration dives and the folded items\' '
      'gear dives once each', () async {
    await item('hand');
    await item('gear-a');
    await item('gear-b');
    await computer('c-a', equipmentId: 'gear-a', diveCount: 3);
    await computer('c-b', equipmentId: 'gear-b', diveCount: 84);
    await dive('da', computerId: 'c-a');
    await gearOnDive('da', 'gear-a');
    await dive('db', computerId: 'c-b');
    await gearOnDive('db', 'gear-b');

    expect(
      await service.countAffectedDives(
        itemIds: ['hand', 'gear-a', 'gear-b'],
        keepItemId: 'hand',
      ),
      2,
    );
    expect(
      await service.countAffectedDives(
        itemIds: ['hand', 'gear-a', 'gear-b'],
        keepItemId: 'gear-b',
      ),
      1,
    );
  });
  test(
    'files the whole merge as one Merge operation in the change log',
    () async {
      await item('hand');
      await item('twin', name: 'Shearwater Research Perdix 2 Ti');
      await computer('c1', equipmentId: 'twin');
      await ChangeLogSettler(db).settle();
      await clearLog(db);
      await db.customStatement('DELETE FROM change_log_operations');

      await service.merge(itemIds: ['hand', 'twin'], keepItemId: 'hand');

      await ChangeLogSettler(db).settle();
      final operations = await db.select(db.changeLogOperations).get();
      expect(operations, hasLength(1));
      expect(operations.single.label, ChangeLogLabels.merge);
    },
  );
  test('a fold the item fold refuses throws StateError', () async {
    await item('hand-1');
    await item('hand-2');

    await expectLater(
      DiveComputerItemMerge(
        itemFold: _RefusingFold(),
      ).merge(itemIds: ['hand-1', 'hand-2'], keepItemId: 'hand-2'),
      throwsStateError,
    );
    expect(await itemIds(), {'hand-1', 'hand-2'});
  });

  test('a record with no item is bound to the kept item', () async {
    await item('hand');
    await computer('c1', equipmentId: null);
    await dive('d1', computerId: 'c1');

    final result = await service.merge(
      itemIds: ['hand'],
      keepItemId: 'hand',
      looseComputerIds: ['c1'],
    );

    expect(result.survivorComputerId, 'c1');
    expect((await computerRow('c1'))!.equipmentId, 'hand');
    expect((await computerRow('c1'))!.name, 'Perdix');
  });

  test('a record with no item folds into the kept item\'s record', () async {
    await item('ti');
    await computer('c1', equipmentId: 'ti', diveCount: 9);
    await dive('d1', computerId: 'c1');
    await computer('c2', equipmentId: null);

    final result = await service.merge(
      itemIds: ['ti'],
      keepItemId: 'ti',
      looseComputerIds: ['c2'],
    );

    expect(result.mergedComputerIds, ['c2']);
    expect(await computerIds(), {'c1'});
  });

  Future<String> itemNotes(String id) async => (await (db.select(
    db.equipment,
  )..where((t) => t.id.equals(id))).getSingle()).notes;

  test("a record with no item keeps its notes on the kept item", () async {
    await item('ti', notes: 'Strap replaced');
    await computer('c1', equipmentId: 'ti', diveCount: 9);
    await dive('d1', computerId: 'c1');
    await computer('c2', equipmentId: null, notes: 'Battery swapped 2025');

    await service.merge(
      itemIds: ['ti'],
      keepItemId: 'ti',
      looseComputerIds: ['c2'],
    );

    final notes = await itemNotes('ti');
    expect(notes, contains('Strap replaced'));
    expect(notes, contains('Battery swapped 2025'));
    expect((await computerRow('c1'))!.notes, notes);
  });

  test("a surviving record with no item keeps its notes", () async {
    await item('hand', notes: 'Bought used');
    await computer('c1', equipmentId: null, notes: 'Battery swapped 2025');

    await service.merge(
      itemIds: ['hand'],
      keepItemId: 'hand',
      looseComputerIds: ['c1'],
    );

    final notes = await itemNotes('hand');
    expect(notes, 'Bought used\n\nBattery swapped 2025');
    expect((await computerRow('c1'))!.notes, notes);
  });

  test('a record that has an item is refused as a loose record', () async {
    await item('ti');
    await item('other');
    await computer('c1', equipmentId: 'other');

    await expectLater(
      service.merge(
        itemIds: ['ti'],
        keepItemId: 'ti',
        looseComputerIds: ['c1'],
      ),
      throwsArgumentError,
    );
  });

  test('countItemDives counts a dive two records share once', () async {
    await item('ti');
    await computer('c1', equipmentId: 'ti');
    await computer('c2', equipmentId: 'ti');
    await dive('d1', computerId: 'c1');
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion.insert(
            id: 'src-2',
            diveId: 'd1',
            computerId: const Value('c2'),
            importedAt: DateTime(2026),
            createdAt: DateTime(2026),
          ),
        );

    expect(await service.countItemDives(['c1', 'c2']), 1);
  });
  test("another diver's record with no item is refused", () async {
    await diver('diver-2');
    await item('hand');
    await computer('c1', equipmentId: null, diverId: 'diver-2');

    await expectLater(
      service.merge(
        itemIds: ['hand'],
        keepItemId: 'hand',
        looseComputerIds: ['c1'],
      ),
      throwsArgumentError,
    );
    expect((await computerRow('c1'))!.equipmentId, isNull);
  });
}
