import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

/// The end of ownership to hold once an item's status changes from [from]
/// to [status] (issue #5588): [current] when both statuses end ownership
/// and a date is there (Lost to Retired), else [restore] (the date the item
/// had before an undo of the change), else today's calendar date; none for
/// any other status, so an item brought back carries no stale end into a
/// later retirement.
///
/// Sold never keeps [current] from another status: the day gear was retired
/// is not the day it sold (issue #6254).
///
/// A date found on gear that was still owned ([from] does not end
/// ownership) is stale, left by an older app or a write that kept it, and
/// gives way to [restore] or today. Callers pass [restore] only when the
/// stored item had itself ended ownership.
///
/// For a status change only, never for opening an item, so an undated old
/// item stays as it was stored. The Details editor and agent writes both
/// apply it.
EquipmentAttribute? ownershipEndAfterStatus(
  EquipmentAttribute? current,
  EquipmentStatus status, {
  required EquipmentStatus from,
  required DateTime now,
  EquipmentAttribute? restore,
}) {
  if (!endsOwnership(status)) return null;
  final soldNow =
      status == EquipmentStatus.sold && from != EquipmentStatus.sold;
  if (current?.valueNum != null && endsOwnership(from) && !soldNow) {
    return current;
  }
  if (restore?.valueNum != null) return restore;
  final day = DateTime(now.year, now.month, now.day);
  return EquipmentAttribute.curated(
    equipmentId: '',
    key: EquipmentAttrKeys.ownershipEndDate,
    valueNum: day.millisecondsSinceEpoch.toDouble(),
  );
}

/// Whether [status] means the item has left the diver's hands (issue
/// #5588). Null, a status not known to this build, does not.
bool endsOwnership(EquipmentStatus? status) =>
    EquipmentItem.endsOwnershipStatuses.contains(status);

/// [attributes] with the end of ownership [ownershipEndAfterStatus] gives
/// for a change from [from] to [status], every other attribute kept in
/// place.
List<EquipmentAttribute> withOwnershipEndAfterStatus(
  List<EquipmentAttribute> attributes,
  EquipmentStatus status, {
  required EquipmentStatus from,
  required DateTime now,
}) {
  bool isEnd(EquipmentAttribute a) =>
      !a.isCustom && a.key == EquipmentAttrKeys.ownershipEndDate;
  final current = attributes.where(isEnd).firstOrNull;
  final next = ownershipEndAfterStatus(current, status, from: from, now: now);
  if (identical(next, current)) return attributes;
  return [...attributes.where((a) => !isEnd(a)), ?next];
}
