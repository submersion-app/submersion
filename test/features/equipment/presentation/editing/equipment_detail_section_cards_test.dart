import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/equipment_detail_sections.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/editing/equipment_detail_section_cards.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_edit_cards.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_new_sitting.dart';

EquipmentItem _item(EquipmentType type, {bool wanted = false}) => EquipmentItem(
  id: 'g1',
  name: 'Item',
  type: type,
  status: wanted ? EquipmentStatus.wanted : EquipmentStatus.active,
  createdAt: DateTime(2026),
);

Set<EquipmentDetailSectionId> _applying(
  EquipmentItem item, {
  bool creating = false,
  bool multipleDivers = false,
}) => {
  for (final id in EquipmentDetailSectionId.values)
    if (equipmentDetailSectionApplies(
      id,
      item,
      creating: creating,
      multipleDivers: multipleDivers,
    ))
      id,
};

void main() {
  test('every mapped card is one the page edits', () {
    for (final card in equipmentDetailSectionCards.values) {
      expect(gearItemEditCards.containsKey(card), isTrue, reason: card.name);
    }
  });

  test('what an item shows is offered for its type', () {
    for (final type in EquipmentType.values) {
      for (final id in _applying(_item(type), multipleDivers: true)) {
        expect(
          equipmentDetailSectionAppliesToType(id, type),
          isTrue,
          reason: '${type.name} ${id.name}',
        );
      }
    }
  });

  test('a regulator has none of the type-bound cards', () {
    final shown = _applying(_item(EquipmentType.regulator));
    expect(shown, isNot(contains(EquipmentDetailSectionId.diveComputer)));
    expect(shown, isNot(contains(EquipmentDetailSectionId.transmitter)));
    expect(shown, isNot(contains(EquipmentDetailSectionId.twinSet)));
    expect(shown, isNot(contains(EquipmentDetailSectionId.unitConfigurations)));
    expect(shown, isNot(contains(EquipmentDetailSectionId.sharingHistory)));
    expect(shown, isNot(contains(EquipmentDetailSectionId.firmware)));
    expect(shown, contains(EquipmentDetailSectionId.passport));
    expect(shown, contains(EquipmentDetailSectionId.serviceClocks));
  });

  test('a fill card shows its fills and none of the worn-gear cards', () {
    final shown = _applying(_item(EquipmentType.fillCard));
    expect(shown, contains(EquipmentDetailSectionId.fills));
    expect(shown, contains(EquipmentDetailSectionId.details));
    expect(shown, contains(EquipmentDetailSectionId.notes));
    expect(shown, contains(EquipmentDetailSectionId.photos));
    expect(shown, contains(EquipmentDetailSectionId.observations));
    for (final id in [
      EquipmentDetailSectionId.passport,
      EquipmentDetailSectionId.serviceClocks,
      EquipmentDetailSectionId.serviceHistory,
      EquipmentDetailSectionId.exposure,
      EquipmentDetailSectionId.condition,
      EquipmentDetailSectionId.divePhotos,
      EquipmentDetailSectionId.components,
    ]) {
      expect(shown, isNot(contains(id)), reason: id.name);
      expect(
        _applying(_item(EquipmentType.regulator)),
        contains(id),
        reason: id.name,
      );
    }
    for (final type in EquipmentType.values) {
      if (type == EquipmentType.fillCard) continue;
      expect(
        _applying(_item(type)),
        isNot(contains(EquipmentDetailSectionId.fills)),
        reason: type.name,
      );
    }
  });

  test('a new fill card has no fills yet', () {
    final shown = _applying(_item(EquipmentType.fillCard), creating: true);
    expect(shown, isNot(contains(EquipmentDetailSectionId.fills)));
    expect(shown, isNot(contains(EquipmentDetailSectionId.serviceClocks)));
  });

  group('rental gear (issue #5838)', () {
    EquipmentItem rental(EquipmentType type) =>
        _item(type).copyWith(status: EquipmentStatus.rental);

    test('has no service cards, stored or new', () {
      for (final creating in [false, true]) {
        final shown = _applying(
          rental(EquipmentType.regulator),
          creating: creating,
        );
        expect(
          shown,
          isNot(contains(EquipmentDetailSectionId.serviceClocks)),
          reason: 'creating: $creating',
        );
        expect(
          shown,
          isNot(contains(EquipmentDetailSectionId.serviceHistory)),
          reason: 'creating: $creating',
        );
      }
    });

    test('has no location card, stored or new', () {
      for (final creating in [false, true]) {
        expect(
          _applying(rental(EquipmentType.regulator), creating: creating),
          isNot(contains(EquipmentDetailSectionId.location)),
          reason: 'creating: $creating',
        );
      }
    });

    test('has no condition findings, but keeps its check-ins', () {
      final shown = _applying(rental(EquipmentType.regulator));
      expect(shown, isNot(contains(EquipmentDetailSectionId.condition)));
      expect(shown, contains(EquipmentDetailSectionId.observations));
    });

    test('keeps the cards of its own values', () {
      final shown = _applying(rental(EquipmentType.regulator));
      expect(
        shown,
        containsAll([
          EquipmentDetailSectionId.details,
          EquipmentDetailSectionId.photos,
          EquipmentDetailSectionId.observations,
          EquipmentDetailSectionId.notes,
          EquipmentDetailSectionId.exposure,
        ]),
      );
    });
  });

  test('each type-bound card belongs to its type', () {
    expect(
      _applying(_item(EquipmentType.computer)),
      containsAll([
        EquipmentDetailSectionId.diveComputer,
        EquipmentDetailSectionId.firmware,
      ]),
    );
    expect(
      _applying(_item(EquipmentType.transmitter)),
      contains(EquipmentDetailSectionId.transmitter),
    );
    expect(
      _applying(_item(EquipmentType.tank)),
      containsAll([
        EquipmentDetailSectionId.twinSet,
        EquipmentDetailSectionId.passport,
      ]),
    );
    expect(
      _applying(_item(EquipmentType.rebreather)),
      containsAll([
        EquipmentDetailSectionId.unitConfigurations,
        EquipmentDetailSectionId.childItems,
      ]),
    );
  });

  test('wishlist gear has no service clocks and, but for a cylinder, '
      'no passport', () {
    final wanted = _applying(_item(EquipmentType.regulator, wanted: true));
    expect(wanted, isNot(contains(EquipmentDetailSectionId.serviceClocks)));
    expect(wanted, isNot(contains(EquipmentDetailSectionId.passport)));
    expect(
      _applying(_item(EquipmentType.tank, wanted: true)),
      contains(EquipmentDetailSectionId.passport),
    );
  });

  test('gear not owned keeps what it did, not its upkeep (#3326)', () {
    for (final (type, isActive) in [
      (EquipmentType.regulator, false),
      (EquipmentType.regulator, true),
      (EquipmentType.tank, false),
    ]) {
      final shown = _applying(
        _item(
          type,
        ).copyWith(status: EquipmentStatus.rental, isActive: isActive),
      );
      // A cylinder keeps its passport for its fills.
      expect(
        shown.contains(EquipmentDetailSectionId.passport),
        type == EquipmentType.tank,
      );
      for (final id in [
        EquipmentDetailSectionId.serviceClocks,
        EquipmentDetailSectionId.serviceHistory,
        EquipmentDetailSectionId.location,
        EquipmentDetailSectionId.condition,
      ]) {
        expect(shown, isNot(contains(id)), reason: '${type.name} ${id.name}');
      }
      expect(
        shown,
        containsAll([
          EquipmentDetailSectionId.details,
          EquipmentDetailSectionId.divePhotos,
          EquipmentDetailSectionId.observations,
          EquipmentDetailSectionId.photos,
          EquipmentDetailSectionId.notes,
        ]),
      );
    }
  });

  test('the sharing history needs two or more profiles', () {
    expect(
      _applying(_item(EquipmentType.regulator), multipleDivers: true),
      contains(EquipmentDetailSectionId.sharingHistory),
    );
  });

  test('an item not yet created shows only the cards of its own values', () {
    expect(_applying(_item(EquipmentType.computer), creating: true), {
      EquipmentDetailSectionId.details,
      EquipmentDetailSectionId.location,
      EquipmentDetailSectionId.serviceClocks,
      EquipmentDetailSectionId.notes,
      EquipmentDetailSectionId.documents,
    });
  });

  test('a new item opens its starter cards, less the switched-off ones', () {
    expect(
      newGearItemLaidOutFor(EquipmentDetailSectionConfig.defaultSections),
      newGearItemLaidOut,
    );
    expect(
      newGearItemLaidOutFor([
        for (final s in EquipmentDetailSectionConfig.defaultSections)
          s.id == EquipmentDetailSectionId.location
              ? s.copyWith(visible: false)
              : s,
      ]),
      ['header', 'details'],
    );
  });
}
