import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

import '../../../../helpers/test_database.dart';

/// A gear item's sale in the database (issue #6254): stored while it is
/// Sold, gone with a tombstone once it is not.
void main() {
  late AppDatabase db;
  late EquipmentRepository repository;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = EquipmentRepository();
    await db.customStatement(
      'INSERT INTO buddies (id, name, created_at, updated_at) '
      "VALUES ('b1', 'Anna', 0, 0)",
    );
  });
  tearDown(tearDownTestDatabase);

  EquipmentItem item({EquipmentStatus status = EquipmentStatus.sold}) =>
      EquipmentItem(
        id: '',
        name: 'Reg',
        type: EquipmentType.regulator,
        status: status,
        isActive: status != EquipmentStatus.sold,
        buyerBuddyId: 'b1',
        salePrice: 250,
        saleCurrency: 'EUR',
        attributes: [
          EquipmentAttribute.curated(
            equipmentId: '',
            key: EquipmentAttrKeys.buyer,
            valueText: 'Anna',
          ),
        ],
      );

  Future<EquipmentItem> stored(String id) async =>
      (await repository.getEquipmentById(id))!;

  void expectNoSale(EquipmentItem item) {
    expect(item.buyerBuddyId, isNull);
    expect(item.buyerDiveCenterId, isNull);
    expect(item.salePrice, isNull);
    expect(item.saleCurrency, isNull);
    expect(item.buyer, isNull);
  }

  Future<int> buyerTombstones(String id) async =>
      (await db
              .customSelect(
                "SELECT COUNT(*) AS n FROM deletion_log "
                "WHERE entity_type = 'equipmentAttributes' "
                "AND record_id = 'attr_${id}_buyer'",
              )
              .getSingle())
          .read<int>('n');

  test('a sale is stored and read back, by id and by search', () async {
    final id = (await repository.createEquipment(item())).id;
    for (final read in [
      await stored(id),
      (await repository.searchEquipment('Reg')).single,
    ]) {
      expect(read.buyerBuddyId, 'b1');
      expect(read.salePrice, 250);
      expect(read.saleCurrency, 'EUR');
      expect(read.buyer, 'Anna');
    }
  });

  test('gear created unsold stores no sale', () async {
    final created = await repository.createEquipment(
      item(status: EquipmentStatus.active),
    );
    expectNoSale(created);
    expectNoSale(await stored(created.id));
  });

  test('saving another status drops the sale', () async {
    final id = (await repository.createEquipment(item())).id;
    await repository.updateEquipment(
      (await stored(id)).copyWith(status: EquipmentStatus.retired),
    );
    expectNoSale(await stored(id));
    expect(await buyerTombstones(id), 1);
  });

  for (final (name, change) in <(String, Future<void> Function(String))>[
    ('retiring', (id) => repository.retireEquipment(id)),
    ('reactivating', (id) => repository.reactivateEquipment(id)),
    (
      'a bulk status',
      (id) => repository.setStatusForMany([id], EquipmentStatus.active),
    ),
  ]) {
    test('$name drops the sale', () async {
      final id = (await repository.createEquipment(item())).id;
      await change(id);
      expectNoSale(await stored(id));
      expect(await buyerTombstones(id), 1);
    });
  }

  test('saving a Sold item keeps its sale', () async {
    final id = (await repository.createEquipment(item())).id;
    await repository.updateEquipment(
      (await stored(id)).copyWith(notes: 'Paid in cash'),
    );
    final after = await stored(id);
    expect(after.salePrice, 250);
    expect(after.buyer, 'Anna');
    expect(await buyerTombstones(id), 0);
  });
}
