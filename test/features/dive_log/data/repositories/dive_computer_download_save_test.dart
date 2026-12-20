import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart' hide DiveComputer;
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';

import '../../../../helpers/test_database.dart';

/// A download saves the computer it loaded when it began (issue #5877), so
/// a column written while it ran (by the diver, the import or a sync pull)
/// must not be put back to its start-of-download value. Only what the
/// download itself changed is written over the stored record.
void main() {
  late AppDatabase db;
  late DiveComputerRepository repo;

  setUp(() async {
    db = await setUpTestDatabase();
    await db.customStatement('PRAGMA foreign_keys = OFF');
    repo = DiveComputerRepository();
  });
  tearDown(tearDownTestDatabase);

  Future<DiveComputer> savedPerdix() => repo.createComputer(
    DiveComputer(
      id: 'c1',
      diverId: 'd1',
      name: 'Shearwater Perdix',
      manufacturer: 'Shearwater',
      model: 'Perdix',
      firmwareVersion: '93',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    ),
  );

  Future<DiveComputer> stored() async => (await repo.getComputerById('c1'))!;

  test('notes edited on the item during the download are kept', () async {
    final start = await savedPerdix();
    final equipment = EquipmentRepository();
    final item = (await equipment.getEquipmentById(start.equipmentId!))!;
    await equipment.updateEquipment(item.copyWith(notes: 'Battery swapped'));

    await repo.updateComputer(
      start.copyWith(firmwareVersion: '102'),
      downloadStart: start,
    );

    final saved = await stored();
    expect(saved.notes, 'Battery swapped');
    expect(saved.firmwareVersion, '102');
  });

  test('an auto-download opt-out set during the download is kept', () async {
    final start = await savedPerdix();
    await repo.setAutoDownloadDisabled('c1', true);

    await repo.updateComputer(
      start.copyWith(firmwareVersion: '102'),
      downloadStart: start,
    );

    expect((await stored()).autoDownloadDisabled, isTrue);
  });

  test('the download time the import stamped is kept', () async {
    final start = await savedPerdix();
    await repo.updateLastDownload('c1');
    final stamped = await stored();

    await repo.updateComputer(
      start.copyWith(serialNumber: '1A2B3C4D'),
      downloadStart: start,
    );

    final saved = await stored();
    expect(saved.lastDownload, stamped.lastDownload);
    expect(saved.serialNumber, '1A2B3C4D');
  });

  test('what the download learned wins over a change made meanwhile', () async {
    final start = await savedPerdix();
    await db.customStatement(
      "UPDATE dive_computers SET firmware_version = '95' WHERE id = 'c1'",
    );

    await repo.updateComputer(
      start.copyWith(firmwareVersion: '102'),
      downloadStart: start,
    );

    expect((await stored()).firmwareVersion, '102');
  });

  test('a save with no download start writes the computer as given', () async {
    final start = await savedPerdix();
    await repo.setAutoDownloadDisabled('c1', true);

    await repo.updateComputer(start.copyWith(notes: 'Edited'));

    final saved = await stored();
    expect(saved.notes, 'Edited');
    expect(saved.autoDownloadDisabled, isFalse);
  });
}
