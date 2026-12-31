import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_catalogue_answers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/fill_gas_kind.dart';
import 'package:submersion/features/equipment/domain/services/equipment_clone_seed.dart';

import '../../../../helpers/fill_cards.dart';

/// The form a clone starts from (issue #3184).
void main() {
  test('a clone is the same catalogue model as its source', () {
    final answers = EquipmentCatalogueAnswers.empty.withNotSame('mares-quad');
    final seed = cloneFormSeed(
      EquipmentItem(
        id: 'e1',
        name: 'Perdix',
        type: EquipmentType.computer,
        catalogueId: 'shearwater-perdix-2',
        catalogueAnswers: answers,
      ),
      copyName: (n) => '$n copy',
    );
    expect(seed.catalogueId, 'shearwater-perdix-2');
    expect(seed.catalogueAnswers, answers);
  });

  final source = EquipmentItem(
    id: 'src',
    diverId: 'owner',
    name: 'Cell A',
    type: EquipmentType.o2Cell,
    brand: 'Vandagraph',
    model: 'R22D',
    serialNumber: 'SN-1',
    purchaseDate: DateTime(2026, 3, 1),
    purchasePrice: 120,
    purchaseCurrency: 'EUR',
    lastServiceDate: DateTime(2026, 4, 1),
    serviceIntervalDays: 365,
    notes: 'spare',
    attributes: const [
      EquipmentAttribute(
        id: 'src|cell_slot',
        equipmentId: 'src',
        key: EquipmentAttrKeys.cellSlot,
        valueNum: 2,
      ),
      EquipmentAttribute(
        id: 'src|installed_date',
        equipmentId: 'src',
        key: EquipmentAttrKeys.installedDate,
        valueNum: 1,
      ),
      EquipmentAttribute(
        id: 'src|size',
        equipmentId: 'src',
        key: EquipmentAttrKeys.size,
        valueText: 'M',
      ),
      EquipmentAttribute(
        id: 'custom-1',
        equipmentId: 'src',
        key: 'Batch',
        valueText: 'B7',
        isCustom: true,
        sortOrder: 0,
      ),
      // A custom field that happens to share a curated key is the diver's
      // own data, not the per-item attribute, so it is kept.
      EquipmentAttribute(
        id: 'custom-2',
        equipmentId: 'src',
        key: EquipmentAttrKeys.cellSlot,
        valueText: 'kept',
        isCustom: true,
        sortOrder: 1,
      ),
    ],
    customReminderEnabled: true,
    customReminderDays: const [7],
    parentEquipmentId: 'rebreather',
    createdAt: DateTime(2026, 3, 1),
  );

  final seed = cloneFormSeed(source, copyName: (n) => '$n (copy)');

  test('names the clone with the copy pattern', () {
    expect(seed.name, 'Cell A (copy)');
  });

  test('starts with no id, owner, serial, creation or legacy service', () {
    expect(seed.id, '');
    expect(seed.diverId, isNull);
    expect(seed.serialNumber, isNull);
    expect(seed.createdAt, isNull);
    expect(seed.lastServiceDate, isNull);
    expect(seed.serviceIntervalDays, isNull);
  });

  test('drops the cell slot and install date, keeps every other attribute', () {
    expect(
      [for (final a in seed.attributes) (a.key, a.isCustom, a.value)],
      [
        (EquipmentAttrKeys.size, false, 'M'),
        ('Batch', true, 'B7'),
        (EquipmentAttrKeys.cellSlot, true, 'kept'),
      ],
    );
  });

  test('no attribute keeps a row of the source', () {
    // saveAttributes upserts a custom field by its id: a source id here would
    // move the original's custom field onto the clone instead of copying it.
    final sourceIds = {for (final a in source.attributes) a.id};
    for (final a in seed.attributes) {
      expect(a.equipmentId, '', reason: a.key);
      expect(sourceIds, isNot(contains(a.id)), reason: a.key);
    }
    final custom = [
      for (final a in seed.attributes)
        if (a.isCustom) a.id,
    ];
    expect(custom, everyElement(isNotEmpty));
    expect(custom.toSet(), hasLength(custom.length));
  });

  test('copies the rest of the form as-is', () {
    expect(seed.type, source.type);
    expect(seed.brand, source.brand);
    expect(seed.model, source.model);
    expect(seed.status, source.status);
    expect(seed.isActive, source.isActive);
    expect(seed.purchaseDate, source.purchaseDate);
    expect(seed.purchasePrice, source.purchasePrice);
    expect(seed.purchaseCurrency, source.purchaseCurrency);
    expect(seed.notes, source.notes);
    expect(seed.customReminderEnabled, isTrue);
    expect(seed.customReminderDays, [7]);
    expect(seed.parentEquipmentId, 'rebreather');
  });

  test('a clone keeps the seller link beside its name (issue #5140)', () {
    const bought = EquipmentItem(
      id: 'reg',
      name: 'Primary',
      type: EquipmentType.regulator,
      sellerBuddyId: 'anna',
    );
    final clone = cloneFormSeed(bought, copyName: (n) => '$n copy');
    expect(clone.sellerBuddyId, 'anna');
    final fromShop = cloneFormSeed(
      bought.copyWith(clearSellerLinks: true, sellerDiveCenterId: 'anchor'),
      copyName: (n) => '$n copy',
    );
    expect(fromShop.sellerDiveCenterId, 'anchor');
  });

  test('a clone of sold gear keeps its sale (issue #6254)', () {
    final sold = EquipmentItem(
      id: 'reg',
      name: 'Primary',
      type: EquipmentType.regulator,
      status: EquipmentStatus.sold,
      isActive: false,
      buyerBuddyId: 'anna',
      salePrice: 250,
      saleCurrency: 'EUR',
      attributes: [
        EquipmentAttribute.curated(
          equipmentId: 'reg',
          key: EquipmentAttrKeys.buyer,
          valueText: 'Anna Berg',
        ),
      ],
    );
    final clone = cloneFormSeed(sold, copyName: (n) => '$n copy');
    expect(clone.isSold, isTrue);
    expect(clone.buyerBuddyId, 'anna');
    expect(clone.buyer, 'Anna Berg');
    expect(clone.salePrice, 250);
    expect(clone.saleCurrency, 'EUR');
    final toShop = cloneFormSeed(
      sold.copyWith(clearBuyerLinks: true, buyerDiveCenterId: 'anchor'),
      copyName: (n) => '$n copy',
    );
    expect(toShop.buyerDiveCenterId, 'anchor');
  });

  test('a cloned fill card starts unused and undated (#6093)', () {
    final seed = cloneFormSeed(
      fillCard(other: 5, price: 75, expires: DateTime(2026, 11, 30)),
      copyName: (n) => '$n copy',
    );
    expect(seed.otherFillsUsed, 0);
    expect(seed.fillCardExpiresOn, isNull);
    // What the next card of the same shop has in common with this one.
    expect(seed.fillCapacity, 8);
    expect(seed.fillGasKind, FillGasKind.nitrox);
    expect(seed.purchasePrice, 75);
  });

  test('a clone never carries the source tag (issue #2652)', () {
    const tagged = EquipmentItem(
      id: 'reg',
      name: 'Primary',
      type: EquipmentType.regulator,
      attributes: [
        EquipmentAttribute(
          id: 'reg|passport_id',
          equipmentId: 'reg',
          key: EquipmentAttrKeys.passportId,
          valueText: '8f3a5c1e-1b2c-4d5e-8f90-1234567890ab',
        ),
      ],
    );
    final seed = cloneFormSeed(tagged, copyName: (n) => '$n copy');
    expect(
      seed.attributes.map((a) => a.key),
      isNot(contains(EquipmentAttrKeys.passportId)),
    );
  });
}

extension on EquipmentAttribute {
  Object? get value => valueText ?? valueNum;
}
