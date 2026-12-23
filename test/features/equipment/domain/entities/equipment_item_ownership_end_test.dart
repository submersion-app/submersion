import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

/// When an item left the diver's hands, and how long it was owned
/// (issue #5588).
void main() {
  final bought = DateTime(2004, 2, 1);
  final gone = DateTime(2010, 2, 1);

  EquipmentItem item({
    EquipmentStatus status = EquipmentStatus.active,
    bool isActive = true,
    DateTime? purchaseDate,
    DateTime? endDate,
  }) => EquipmentItem(
    id: 'e',
    name: 'Reg',
    type: EquipmentType.regulator,
    status: status,
    isActive: isActive,
    purchaseDate: purchaseDate,
    attributes: [
      if (endDate != null)
        EquipmentAttribute.curated(
          equipmentId: 'e',
          key: EquipmentAttrKeys.ownershipEndDate,
          valueNum: endDate.millisecondsSinceEpoch.toDouble(),
        ),
    ],
  );

  group('ownershipEndDate', () {
    test('reads the stored attribute', () {
      expect(item(endDate: gone).ownershipEndDate, gone);
    });

    test('is null without one', () {
      expect(item().ownershipEndDate, isNull);
    });
  });

  group('hasEndedOwnership', () {
    test('retired, sold and lost gear is gone', () {
      expect(
        item(
          status: EquipmentStatus.retired,
          isActive: false,
        ).hasEndedOwnership,
        isTrue,
      );
      expect(
        item(status: EquipmentStatus.sold, isActive: false).hasEndedOwnership,
        isTrue,
      );
      expect(item(status: EquipmentStatus.lost).hasEndedOwnership, isTrue);
    });

    test('a legacy row retired by isActive alone is gone too', () {
      expect(item(isActive: false).hasEndedOwnership, isTrue);
    });

    test('gear in hand, loaned out or still wanted is not', () {
      for (final status in [
        EquipmentStatus.active,
        EquipmentStatus.spare,
        EquipmentStatus.needsService,
        EquipmentStatus.inService,
        EquipmentStatus.loaned,
      ]) {
        expect(item(status: status).hasEndedOwnership, isFalse);
      }
      expect(
        item(status: EquipmentStatus.wanted, isActive: false).hasEndedOwnership,
        isFalse,
      );
    });
  });

  test('gear never owned has no ownership to end (#3326)', () {
    for (final isActive in [false, true]) {
      expect(
        item(
          status: EquipmentStatus.notOwned,
          isActive: isActive,
        ).hasEndedOwnership,
        isFalse,
      );
    }
  });

  group('ownershipDuration', () {
    test('runs to the end date once the item is gone', () {
      final retired = item(
        status: EquipmentStatus.retired,
        isActive: false,
        purchaseDate: bought,
        endDate: gone,
      );
      expect(retired.ownershipDuration, gone.difference(bought));
    });

    test('is unknown for gone gear without an end date', () {
      final sold = item(
        status: EquipmentStatus.sold,
        isActive: false,
        purchaseDate: bought,
      );
      expect(sold.ownershipDuration, isNull);
    });

    test('is unknown when the end is before the purchase', () {
      final lost = item(
        status: EquipmentStatus.lost,
        purchaseDate: gone,
        endDate: bought,
      );
      expect(lost.ownershipDuration, isNull);
    });

    test('ignores an end date while the item is still owned', () {
      final owned = item(purchaseDate: bought, endDate: gone);
      final duration = owned.ownershipDuration!;
      expect(duration > DateTime.now().difference(gone), isTrue);
    });

    test('is null without a purchase date', () {
      expect(
        item(
          status: EquipmentStatus.retired,
          isActive: false,
          endDate: gone,
        ).ownershipDuration,
        isNull,
      );
    });
  });

  group('catalogue', () {
    test('the end date is a date attribute every type offers', () {
      expect(
        EquipmentAttributeCatalog.dateKeys,
        contains(EquipmentAttrKeys.ownershipEndDate),
      );
      for (final type in EquipmentType.values) {
        expect(
          EquipmentAttributeCatalog.attributesFor(type).map((d) => d.key),
          contains(EquipmentAttrKeys.ownershipEndDate),
          reason: type.name,
        );
      }
    });

    test('it sits in the ownership group and is exported', () {
      final def = EquipmentAttributeCatalog.defFor(
        EquipmentAttrKeys.ownershipEndDate,
      )!;
      expect(def.group, AttributeGroup.ownership);
      expect(EquipmentAttributeCatalog.isSystemKey(def.key), isFalse);
    });
  });
}
