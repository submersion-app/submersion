import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

/// The items in [items] that the buddy [buddyId] or the dive centre
/// [centerId] sold the diver (issue #5140): newest purchase first, undated
/// ones last by name. Gear that is not the diver's (wanted, or not owned) is
/// left out, since it was not bought. Empty when neither is named.
List<EquipmentItem> gearBoughtFrom(
  List<EquipmentItem> items, {
  String? buddyId,
  String? centerId,
}) {
  if (buddyId == null && centerId == null) return const [];
  final bought = [
    for (final item in items)
      if (item.isOwnGear &&
          ((buddyId != null && item.sellerBuddyId == buddyId) ||
              (centerId != null && item.sellerDiveCenterId == centerId)))
        item,
  ];
  return _newestFirst(bought, (item) => item.purchaseDate);
}

/// The items in [items] that the diver sold to the buddy [buddyId] or the
/// dive centre [centerId] (issue #6254): newest sale first, undated ones last
/// by name. Only Sold gear, whatever a sync left on another item. Empty when
/// neither is named.
List<EquipmentItem> gearSoldTo(
  List<EquipmentItem> items, {
  String? buddyId,
  String? centerId,
}) {
  if (buddyId == null && centerId == null) return const [];
  final sold = [
    for (final item in items)
      if (item.isSold &&
          ((buddyId != null && item.buyerBuddyId == buddyId) ||
              (centerId != null && item.buyerDiveCenterId == centerId)))
        item,
  ];
  return _newestFirst(sold, (item) => item.ownershipEndDate);
}

/// [items] sorted by [dateOf], newest first, undated ones last by name.
List<EquipmentItem> _newestFirst(
  List<EquipmentItem> items,
  DateTime? Function(EquipmentItem item) dateOf,
) => [...items]
  ..sort((a, b) {
    final da = dateOf(a);
    final db = dateOf(b);
    if (da != null && db != null && da != db) return db.compareTo(da);
    if (da == null && db != null) return 1;
    if (da != null && db == null) return -1;
    return compareTextForSort(a.name, b.name);
  });
