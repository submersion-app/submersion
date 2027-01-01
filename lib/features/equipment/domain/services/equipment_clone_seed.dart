import 'package:uuid/uuid.dart';

import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

/// Curated attributes that belong to one physical item, so a clone starts
/// without them: two O2 cells must not claim one slot, a clone counts its
/// parent's dives from its own creation, not the original's install, and a
/// new fill card has its own fills and expiry (issue #6093).
const _perItemAttrKeys = {
  EquipmentAttrKeys.cellSlot,
  EquipmentAttrKeys.installedDate,
  EquipmentAttrKeys.otherFillsUsed,
  EquipmentAttrKeys.expiresOn,
};

/// The item a clone starts from (issue #3184): [source] with no id,
/// owner or creation time (the save assigns them), the name from [copyName],
/// no serial number, none of the frozen legacy service fields, and without
/// the per-item attributes above, nor any system attribute: a passport id
/// names one physical item, so a clone starts untagged (issue #2652).
/// Everything else is kept.
///
/// Every attribute leaves the source's rows behind: saveAttributes upserts a
/// custom field by its id, so a kept id would move the original's field onto
/// the clone. Custom fields get a fresh id, as the form's "Add field" gives
/// one; curated ids are derived from the item on save.
EquipmentItem cloneFormSeed(
  EquipmentItem source, {
  required String Function(String name) copyName,
}) {
  const uuid = Uuid();
  return EquipmentItem(
    id: '',
    name: copyName(source.name),
    type: source.type,
    brand: source.brand,
    model: source.model,
    status: source.status,
    purchaseDate: source.purchaseDate,
    purchasePrice: source.purchasePrice,
    purchaseCurrency: source.purchaseCurrency,
    notes: source.notes,
    isActive: source.isActive,
    attributes: [
      for (final a in source.attributes)
        if (a.isCustom ||
            (!_perItemAttrKeys.contains(a.key) &&
                !EquipmentAttributeCatalog.isSystemKey(a.key)))
          a.copyWith(id: a.isCustom ? uuid.v4() : '', equipmentId: ''),
    ],
    customReminderEnabled: source.customReminderEnabled,
    customReminderDays: source.customReminderDays,
    parentEquipmentId: source.parentEquipmentId,
    // A clone is the same model, so it keeps the catalogue link and the
    // answers about it (issue #5118).
    catalogueId: source.catalogueId,
    catalogueAnswers: source.catalogueAnswers,
    // With the retailer name it stands beside (issue #5140).
    sellerBuddyId: source.sellerBuddyId,
    sellerDiveCenterId: source.sellerDiveCenterId,
    // With the status, date and buyer's name kept above (issue #6254).
    buyerBuddyId: source.buyerBuddyId,
    buyerDiveCenterId: source.buyerDiveCenterId,
    salePrice: source.salePrice,
    saleCurrency: source.saleCurrency,
  );
}
