import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

import '../../../../helpers/test_database.dart';

/// The shortcuts that retire and bring back an item keep its end of
/// ownership (issue #5588).
void main() {
  late EquipmentRepository repository;

  setUp(() async {
    await setUpTestDatabase();
    repository = EquipmentRepository();
  });
  tearDown(tearDownTestDatabase);

  EquipmentItem regulator({List<EquipmentAttribute> attributes = const []}) =>
      EquipmentItem(
        id: '',
        name: 'Old Reg',
        type: EquipmentType.regulator,
        attributes: attributes,
      );

  test('retiring stamps today as the end of ownership', () async {
    final item = await repository.createEquipment(regulator());

    await repository.retireEquipment(item.id);

    final stored = await repository.getEquipmentById(item.id);
    final now = DateTime.now();
    expect(stored!.ownershipEndDate, DateTime(now.year, now.month, now.day));
  });

  EquipmentAttribute endOn(DateTime date) => EquipmentAttribute.curated(
    equipmentId: '',
    key: EquipmentAttrKeys.ownershipEndDate,
    valueNum: date.millisecondsSinceEpoch.toDouble(),
  );

  test('retiring lost gear keeps the date it was lost', () async {
    final gone = DateTime(2010, 2, 1);
    final item = await repository.createEquipment(
      regulator(
        attributes: [endOn(gone)],
      ).copyWith(status: EquipmentStatus.lost),
    );

    await repository.retireEquipment(item.id);

    final stored = await repository.getEquipmentById(item.id);
    expect(stored!.ownershipEndDate, gone);
  });

  test('retiring owned gear replaces a stale date with today', () async {
    final item = await repository.createEquipment(
      regulator(attributes: [endOn(DateTime(2010, 2, 1))]),
    );

    await repository.retireEquipment(item.id);

    final stored = await repository.getEquipmentById(item.id);
    final now = DateTime.now();
    expect(stored!.ownershipEndDate, DateTime(now.year, now.month, now.day));
  });

  test('bringing it back clears the end of ownership', () async {
    final item = await repository.createEquipment(regulator());
    await repository.retireEquipment(item.id);

    await repository.reactivateEquipment(item.id);

    final stored = await repository.getEquipmentById(item.id);
    expect(stored!.status, EquipmentStatus.active);
    expect(stored.ownershipEndDate, isNull);
  });

  test('lost gear found again by a move loses its date', () async {
    final item = await repository.createEquipment(
      regulator().copyWith(status: EquipmentStatus.lost),
    );
    await repository.updateEquipment(
      (await repository.getEquipmentById(item.id))!.copyWith(
        attributes: [
          EquipmentAttribute.curated(
            equipmentId: item.id,
            key: EquipmentAttrKeys.ownershipEndDate,
            valueNum: DateTime(2010).millisecondsSinceEpoch.toDouble(),
          ),
        ],
      ),
    );
    expect(
      (await repository.getEquipmentById(item.id))!.ownershipEndDate,
      isNotNull,
    );

    await repository.setStatusForMany([item.id], EquipmentStatus.active);

    final stored = await repository.getEquipmentById(item.id);
    expect(stored!.ownershipEndDate, isNull);
  });

  test('reactivating lost gear keeps it lost, and so keeps its date', () async {
    // Reactivating clears only retired and sold (#636); a Lost item stays
    // Lost, so its Lost on date still describes it.
    final lostOn = DateTime(2010, 2, 1);
    final item = await repository.createEquipment(
      regulator(
        attributes: [
          EquipmentAttribute.curated(
            equipmentId: '',
            key: EquipmentAttrKeys.ownershipEndDate,
            valueNum: lostOn.millisecondsSinceEpoch.toDouble(),
          ),
        ],
      ).copyWith(status: EquipmentStatus.lost, isActive: false),
    );

    await repository.reactivateEquipment(item.id);

    final stored = await repository.getEquipmentById(item.id);
    expect(stored!.isActive, isTrue);
    expect(stored.status, EquipmentStatus.lost);
    expect(stored.ownershipEndDate, lostOn);
  });

  test('retiring an item that is gone writes no orphan date', () async {
    await repository.retireEquipment('no-such-item');

    expect(await repository.getAttributesForEquipment('no-such-item'), isEmpty);
  });
}
