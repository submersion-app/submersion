import 'package:flutter_test/flutter_test.dart';

import 'package:drift/drift.dart' hide isNull;

import 'package:submersion/core/database/database.dart' hide DiveComputer;
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';

import '../../../../helpers/test_database.dart';

/// Issue #5877: a Perdix AI advertises itself as "Perdix", so it is saved,
/// and its gear item seeded, as an original Perdix. The download relabels the
/// computer to the model the device reports; the gear item, which the
/// Firmware card matches against the catalogue, must follow while it still
/// holds what the app seeded. What the diver typed is kept.
void main() {
  late AppDatabase db;
  late DiveComputerRepository repo;

  setUp(() async {
    db = await setUpTestDatabase();
    await db.customStatement('PRAGMA foreign_keys = OFF');
    repo = DiveComputerRepository();
  });
  tearDown(tearDownTestDatabase);

  Future<DiveComputer> savedPerdix({String name = 'Shearwater Perdix'}) =>
      repo.createComputer(
        DiveComputer(
          id: 'c1',
          diverId: 'd1',
          name: name,
          manufacturer: 'Shearwater',
          model: 'Perdix',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      );

  Future<({String name, String? model})> item(String id) async {
    final row = await db
        .customSelect(
          'SELECT name, model FROM equipment WHERE id = ?',
          variables: [Variable<String>(id)],
        )
        .getSingle();
    return (name: row.read<String>('name'), model: row.read<String?>('model'));
  }

  Future<void> editItem(String id, {String? name, String? model}) async {
    await (db.update(db.equipment)..where((t) => t.id.equals(id))).write(
      EquipmentCompanion(
        name: name == null ? const Value.absent() : Value(name),
        model: model == null ? const Value.absent() : Value(model),
      ),
    );
  }

  Future<int> pendingItemMarks(String id) async {
    final row = await db
        .customSelect(
          "SELECT COUNT(*) AS c FROM sync_records "
          "WHERE entity_type = 'equipment' AND record_id = ?",
          variables: [Variable<String>(id)],
        )
        .getSingle();
    return row.read<int>('c');
  }

  test('a relabel carries to the seeded gear item, model and name', () async {
    final saved = await savedPerdix();
    final itemId = saved.equipmentId!;

    await repo.updateComputer(
      saved.copyWith(model: 'Perdix AI', name: 'Shearwater Perdix AI'),
      downloadStart: saved,
    );

    expect(await item(itemId), (
      name: 'Shearwater Perdix AI',
      model: 'Perdix AI',
    ));
  });

  test('the carried edit is staged for sync', () async {
    final saved = await savedPerdix();
    final itemId = saved.equipmentId!;
    await db.customStatement('DELETE FROM sync_records');

    await repo.updateComputer(saved.copyWith(model: 'Perdix AI'));

    expect(await pendingItemMarks(itemId), 1);
  });

  test('a name the diver chose is kept while the model follows', () async {
    final saved = await savedPerdix(name: 'Yellow Perdix');
    final itemId = saved.equipmentId!;

    await repo.updateComputer(saved.copyWith(model: 'Perdix AI'));

    expect(await item(itemId), (name: 'Yellow Perdix', model: 'Perdix AI'));
  });

  // The item's name is the computer's (issue #3676), so it follows a rename
  // whatever became of the item's model.
  test('a model the diver typed on the item is kept', () async {
    final saved = await savedPerdix();
    final itemId = saved.equipmentId!;
    await editItem(itemId, model: 'Perdix AI (2019)');

    await repo.updateComputer(
      saved.copyWith(model: 'Perdix AI', name: 'Shearwater Perdix AI'),
    );

    expect(await item(itemId), (
      name: 'Shearwater Perdix AI',
      model: 'Perdix AI (2019)',
    ));
  });

  test(
    'an item already set to the new model still takes the new name',
    () async {
      final saved = await savedPerdix();
      final itemId = saved.equipmentId!;
      await editItem(itemId, model: 'Perdix AI');

      await repo.updateComputer(
        saved.copyWith(model: 'Perdix AI', name: 'Shearwater Perdix AI'),
      );

      expect(await item(itemId), (
        name: 'Shearwater Perdix AI',
        model: 'Perdix AI',
      ));
    },
  );

  test('an item renamed by the diver keeps its name', () async {
    final saved = await savedPerdix();
    final itemId = saved.equipmentId!;
    await editItem(itemId, name: 'Backup computer');

    await repo.updateComputer(
      saved.copyWith(model: 'Perdix AI', name: 'Shearwater Perdix AI'),
    );

    expect(await item(itemId), (name: 'Backup computer', model: 'Perdix AI'));
  });

  // A download saves the computer it loaded when it began, so the name it
  // saves can be older than a rename the diver made while it ran, which the
  // equipment repository mirrored onto the computer row.
  Future<void> renameDuringDownload(String itemId, String name) async {
    final equipment = EquipmentRepository();
    final gear = (await equipment.getEquipmentById(itemId))!;
    await equipment.updateEquipment(gear.copyWith(name: name));
  }

  test('a stale save keeps a rename made during the download', () async {
    final saved = await savedPerdix();
    final itemId = saved.equipmentId!;
    await renameDuringDownload(itemId, 'My Perdix');

    await repo.updateComputer(
      saved.copyWith(firmwareVersion: '102'),
      downloadStart: saved,
    );

    expect(await item(itemId), (name: 'My Perdix', model: 'Perdix'));
    final computer = await repo.getComputerById(saved.id);
    expect(computer?.name, 'My Perdix');
    expect(computer?.firmwareVersion, '102');
  });

  test('a stale relabel moves the model and keeps the rename', () async {
    final saved = await savedPerdix();
    final itemId = saved.equipmentId!;
    await renameDuringDownload(itemId, 'My Perdix');

    await repo.updateComputer(
      saved.copyWith(model: 'Perdix AI', name: 'Shearwater Perdix AI'),
      downloadStart: saved,
    );

    expect(await item(itemId), (name: 'My Perdix', model: 'Perdix AI'));
    final computer = await repo.getComputerById(saved.id);
    expect(computer?.name, 'My Perdix');
    expect(computer?.model, 'Perdix AI');
  });

  // The save never writes the computer's item link, so the stored row holds
  // the real one; the entity's may predate a merge or relink.
  test('the relabel reaches the item the computer is linked to now', () async {
    final saved = await savedPerdix();
    final itemId = saved.equipmentId!;
    final other = await repo.createComputer(
      DiveComputer(
        id: 'c2',
        diverId: 'd1',
        name: 'Shearwater Perdix',
        manufacturer: 'Shearwater',
        model: 'Perdix',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );
    final otherItemId = other.equipmentId!;

    await repo.updateComputer(
      saved.copyWith(equipmentId: otherItemId, model: 'Perdix AI'),
    );

    expect((await item(itemId)).model, 'Perdix AI');
    expect((await item(otherItemId)).model, 'Perdix');
  });

  // An item and every device record on it share one name (issue #3676), as
  // the equipment repository's own mirror keeps them.
  test('a carried name reaches another computer on the same item', () async {
    final saved = await savedPerdix();
    final itemId = saved.equipmentId!;
    await repo.createComputer(
      DiveComputer(
        id: 'c2',
        diverId: 'd1',
        name: 'Shearwater Perdix',
        manufacturer: 'Shearwater',
        model: 'Perdix',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );
    await db.customStatement(
      'UPDATE dive_computers SET equipment_id = ? WHERE id = ?',
      [itemId, 'c2'],
    );
    await db.customStatement('DELETE FROM sync_records');

    await repo.updateComputer(
      saved.copyWith(model: 'Perdix AI', name: 'Shearwater Perdix AI'),
    );

    final other = await db
        .customSelect("SELECT name FROM dive_computers WHERE id = 'c2'")
        .getSingle();
    expect(other.read<String>('name'), 'Shearwater Perdix AI');
    final staged = await db
        .customSelect(
          "SELECT COUNT(*) AS c FROM sync_records "
          "WHERE entity_type = 'diveComputers' AND record_id = 'c2'",
        )
        .getSingle();
    expect(staged.read<int>('c'), 1);
  });

  // A relabel that reached the computer but not its item would never be
  // carried later: every later save reads the new model as the stored one.
  test('a failed item write leaves the computer unrelabeled too', () async {
    final saved = await savedPerdix();
    final itemId = saved.equipmentId!;
    await db.customStatement(
      'CREATE TRIGGER fail_item_update BEFORE UPDATE ON equipment '
      "BEGIN SELECT RAISE(ABORT, 'item write failed'); END",
    );

    await expectLater(
      repo.updateComputer(saved.copyWith(model: 'Perdix AI')),
      throwsA(anything),
    );

    final row = await db
        .customSelect("SELECT model FROM dive_computers WHERE id = 'c1'")
        .getSingle();
    expect(row.read<String?>('model'), 'Perdix');
    expect(await item(itemId), (name: 'Shearwater Perdix', model: 'Perdix'));
  });

  test('a save that keeps the model leaves the item untouched', () async {
    final saved = await savedPerdix();
    final itemId = saved.equipmentId!;
    await db.customStatement('DELETE FROM sync_records');

    await repo.updateComputer(saved.copyWith(firmwareVersion: '102'));

    expect(await item(itemId), (name: 'Shearwater Perdix', model: 'Perdix'));
    expect(await pendingItemMarks(itemId), 0);
  });
}
