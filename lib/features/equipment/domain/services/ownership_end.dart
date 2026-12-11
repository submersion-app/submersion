import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

/// The end of ownership to hold once an item's status changes to [status]
/// (issue #5588): [current] when the status ends ownership and a date is
/// there, else [restore] (the date the item had before an undo of the
/// change), else today's calendar date; none for any other status, so an
/// item brought back carries no stale end into a later retirement.
///
/// For a status change only, never for opening an item, so an undated old
/// item stays as it was stored. The Details editor and agent writes both
/// apply it.
EquipmentAttribute? ownershipEndAfterStatus(
  EquipmentAttribute? current,
  EquipmentStatus status, {
  required DateTime now,
  EquipmentAttribute? restore,
}) {
  if (!EquipmentItem.endsOwnershipStatuses.contains(status)) return null;
  if (current?.valueNum != null) return current;
  if (restore?.valueNum != null) return restore;
  final day = DateTime(now.year, now.month, now.day);
  return EquipmentAttribute.curated(
    equipmentId: '',
    key: EquipmentAttrKeys.ownershipEndDate,
    valueNum: day.millisecondsSinceEpoch.toDouble(),
  );
}

/// [attributes] with the end of ownership [ownershipEndAfterStatus] gives
/// for [status], every other attribute kept in place.
List<EquipmentAttribute> withOwnershipEndAfterStatus(
  List<EquipmentAttribute> attributes,
  EquipmentStatus status, {
  required DateTime now,
}) {
  bool isEnd(EquipmentAttribute a) =>
      !a.isCustom && a.key == EquipmentAttrKeys.ownershipEndDate;
  final current = attributes.where(isEnd).firstOrNull;
  final next = ownershipEndAfterStatus(current, status, now: now);
  if (identical(next, current)) return attributes;
  return [...attributes.where((a) => !isEnd(a)), ?next];
}
