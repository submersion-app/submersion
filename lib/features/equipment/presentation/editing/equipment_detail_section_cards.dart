import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/equipment_detail_sections.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_fitting.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_card_ids.dart';

/// The card each section of a gear item's page edits in place, for the
/// sections that have one (issue #4975). A hidden section with a card still
/// reaches the unlocked page through the add strip; the others only show
/// what the page calculates or opens elsewhere, so hiding them hides them.
const Map<EquipmentDetailSectionId, GearItemCardId>
equipmentDetailSectionCards = {
  EquipmentDetailSectionId.diveComputer: GearItemCardId.diveComputer,
  EquipmentDetailSectionId.details: GearItemCardId.details,
  EquipmentDetailSectionId.location: GearItemCardId.location,
  EquipmentDetailSectionId.twinSet: GearItemCardId.twinSet,
  EquipmentDetailSectionId.serviceClocks: GearItemCardId.serviceClocks,
  EquipmentDetailSectionId.condition: GearItemCardId.conditionFindings,
  EquipmentDetailSectionId.photos: GearItemCardId.photos,
  EquipmentDetailSectionId.divePhotos: GearItemCardId.divePhotos,
  EquipmentDetailSectionId.observations: GearItemCardId.observations,
  EquipmentDetailSectionId.components: GearItemCardId.components,
  EquipmentDetailSectionId.linkedFiles: GearItemCardId.legacyFiles,
  EquipmentDetailSectionId.serviceHistory: GearItemCardId.serviceHistory,
  EquipmentDetailSectionId.notes: GearItemCardId.notes,
  EquipmentDetailSectionId.documents: GearItemCardId.documents,
};

/// The sections an item not yet created shows: the cards of its own values.
/// What reads the stored item by its id waits until it exists (plan 11).
const Set<EquipmentDetailSectionId> _newItemSections = {
  EquipmentDetailSectionId.details,
  EquipmentDetailSectionId.location,
  EquipmentDetailSectionId.serviceClocks,
  EquipmentDetailSectionId.notes,
  EquipmentDetailSectionId.documents,
};

/// What describes gear that is dived, serviced and tagged: not for a fill
/// card (issue #6093), which stays in a wallet.
const Set<EquipmentDetailSectionId> _wornGearSections = {
  EquipmentDetailSectionId.passport,
  EquipmentDetailSectionId.serviceClocks,
  EquipmentDetailSectionId.serviceHistory,
  EquipmentDetailSectionId.exposure,
  EquipmentDetailSectionId.condition,
  EquipmentDetailSectionId.divePhotos,
  EquipmentDetailSectionId.components,
};

/// Whether gear of [type] can have section [id] at all, whatever the item:
/// what the type's own choice of sections offers (issue #4185), and the part
/// of [equipmentDetailSectionApplies] that needs no item.
bool equipmentDetailSectionAppliesToType(
  EquipmentDetailSectionId id,
  EquipmentType type,
) {
  if (type == EquipmentType.fillCard && _wornGearSections.contains(id)) {
    return false;
  }
  return switch (id) {
    EquipmentDetailSectionId.diveComputer => type == EquipmentType.computer,
    // Electronic gear only (issue #5104).
    EquipmentDetailSectionId.firmware => EquipmentAttributeCatalog.hasFirmware(
      type,
    ),
    EquipmentDetailSectionId.transmitter => type == EquipmentType.transmitter,
    EquipmentDetailSectionId.twinSet => type == EquipmentType.tank,
    EquipmentDetailSectionId.fills => type == EquipmentType.fillCard,
    EquipmentDetailSectionId.childItems => childHostTypes.contains(type),
    EquipmentDetailSectionId.unitConfigurations =>
      type == EquipmentType.rebreather,
    EquipmentDetailSectionId.details ||
    EquipmentDetailSectionId.manufacturer ||
    EquipmentDetailSectionId.location ||
    EquipmentDetailSectionId.passport ||
    EquipmentDetailSectionId.serviceClocks ||
    EquipmentDetailSectionId.exposure ||
    EquipmentDetailSectionId.condition ||
    EquipmentDetailSectionId.photos ||
    EquipmentDetailSectionId.divePhotos ||
    EquipmentDetailSectionId.observations ||
    EquipmentDetailSectionId.components ||
    EquipmentDetailSectionId.linkedFiles ||
    EquipmentDetailSectionId.sharingHistory ||
    EquipmentDetailSectionId.serviceHistory ||
    EquipmentDetailSectionId.notes ||
    EquipmentDetailSectionId.documents => true,
  };
}

/// Whether section [id] belongs on [item]'s page at all, whatever the
/// diver's visibility setting: a dive computer's controls only on a
/// computer, a twin set only on a cylinder. [creating] is an item not yet
/// stored; [multipleDivers] is whether there are two or more profiles.
bool equipmentDetailSectionApplies(
  EquipmentDetailSectionId id,
  EquipmentItem item, {
  required bool creating,
  required bool multipleDivers,
}) {
  if (creating && !_newItemSections.contains(id)) return false;
  if (!equipmentDetailSectionAppliesToType(id, item.type)) return false;
  return switch (id) {
    // Upkeep is the owner's: gear the diver does not own (#3326) has no tag,
    // no clocks and no condition of theirs to watch. A cylinder keeps its
    // card for its fills.
    EquipmentDetailSectionId.passport =>
      item.type == EquipmentType.tank || item.isOwnGear,
    // Wishlist gear (#2025) is out of service clocks, and so is gear the
    // diver does not own (#3326, #5838).
    EquipmentDetailSectionId.serviceClocks => item.isOwnGear,
    EquipmentDetailSectionId.serviceHistory => !item.isRental,
    // A rental is not tracked by place (#5838).
    EquipmentDetailSectionId.location => !item.isRental,
    // Nor are findings raised about it; its check-ins stay.
    EquipmentDetailSectionId.condition => !item.isRental,
    EquipmentDetailSectionId.sharingHistory => multipleDivers,
    // Theirs by type alone.
    EquipmentDetailSectionId.diveComputer ||
    EquipmentDetailSectionId.firmware ||
    EquipmentDetailSectionId.transmitter ||
    EquipmentDetailSectionId.twinSet ||
    EquipmentDetailSectionId.fills ||
    EquipmentDetailSectionId.childItems ||
    EquipmentDetailSectionId.unitConfigurations ||
    EquipmentDetailSectionId.details ||
    // Hides itself when the item has no catalogue record with links.
    EquipmentDetailSectionId.manufacturer ||
    EquipmentDetailSectionId.divePhotos ||
    EquipmentDetailSectionId.exposure ||
    EquipmentDetailSectionId.photos ||
    EquipmentDetailSectionId.observations ||
    EquipmentDetailSectionId.components ||
    EquipmentDetailSectionId.linkedFiles ||
    EquipmentDetailSectionId.notes ||
    EquipmentDetailSectionId.documents => true,
  };
}
