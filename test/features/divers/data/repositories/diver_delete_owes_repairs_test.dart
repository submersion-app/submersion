import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/open_check/open_check_store.dart';
import 'package:submersion/core/services/database_repair/repair_debt.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/equipment/data/services/equipment_transfer_service.dart';

import '../../../../helpers/test_database.dart';

/// Issue #6053. Gear can be transferred without the dive computer or
/// transmitter it stands for. Deleting its new owner deletes the item, which
/// leaves the device of the old owner without one, and only the data repairs
/// give it another. A healthy launch skips those, so the delete has to leave
/// them owed.
void main() {
  late AppDatabase db;

  Future<bool> owed() async => (await OpenCheckStore.read(db)).repairsOwed;
  Future<void> repair() async => (await RepairDebt.begin(db)).settle();

  Future<String?> computerItem() async => (await (db.select(
    db.diveComputers,
  )..where((t) => t.id.equals('Teric'))).getSingle()).equipmentId;

  Future<String?> transmitterItem() async => (await (db.select(
    db.transmitters,
  )..where((t) => t.id.equals('tx'))).getSingle()).transmitterEquipmentId;

  setUp(() async {
    db = await setUpTestDatabase();
    for (final id in ['old', 'new']) {
      await db
          .into(db.divers)
          .insert(
            DiversCompanion.insert(
              id: id,
              name: id,
              createdAt: 1,
              updatedAt: 1,
            ),
          );
    }
  });
  tearDown(tearDownTestDatabase);

  Future<void> insertComputer() => db
      .into(db.diveComputers)
      .insert(
        DiveComputersCompanion.insert(
          id: 'Teric',
          name: 'Teric',
          diverId: const Value('old'),
          model: const Value('Teric'),
          createdAt: 1,
          updatedAt: 1,
        ),
      );

  Future<void> insertTransmitter() => db
      .into(db.transmitters)
      .insert(
        TransmittersCompanion.insert(
          id: 'tx',
          diverId: const Value('old'),
          transmitterSerial: const Value('123456'),
          label: 'Swift',
          tankRole: 'backGas',
          createdAt: 1,
          updatedAt: 1,
        ),
      );

  Future<void> transfer(String itemId, {required bool moveDevice}) =>
      EquipmentTransferService().transfer(
        equipmentIds: [itemId],
        actingDiverId: 'old',
        toDiverId: 'new',
        keepAccess: false,
        moveRegistry: moveDevice,
      );

  test('a computer that stayed when its item was transferred', () async {
    await insertComputer();
    await repair();
    final item = (await computerItem())!;
    await transfer(item, moveDevice: false);
    expect(await owed(), isFalse);

    await DiverRepository().deleteDiverWithReassignment('new');
    expect(await computerItem(), isNull);
    expect(await owed(), isTrue);

    await repair();
    expect(await computerItem(), allOf(isNotNull, isNot(item)));
  });

  test('a transmitter that stayed when its item was transferred', () async {
    await insertTransmitter();
    await repair();
    final item = (await transmitterItem())!;
    await transfer(item, moveDevice: false);
    expect(await owed(), isFalse);

    await DiverRepository().deleteDiverWithReassignment('new');
    expect(await transmitterItem(), isNull);
    expect(await owed(), isTrue);

    await repair();
    expect(await transmitterItem(), allOf(isNotNull, isNot(item)));
  });

  test('a computer that went along with its item owes nothing', () async {
    await insertComputer();
    await repair();
    await transfer((await computerItem())!, moveDevice: true);

    await DiverRepository().deleteDiverWithReassignment('new');
    expect(await db.select(db.diveComputers).get(), isEmpty);
    expect(await owed(), isFalse);
  });
}
