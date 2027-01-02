import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_seller.dart';

/// [next] as it may be saved over [stored] (null for a new item), for the
/// seller links (issue #5140) and, by the same rules on their own, the
/// buyer links (issue #6254):
///
/// - Both links set is refused with an [ArgumentError].
/// - A retailer changed with the links left as they were is a typed seller
///   written by something other than the Seller field (an agent, an
///   import): the links are dropped. Unless the new retailer is the linked
///   buddy's or centre's current name, which is the Seller field picking a
///   renamed seller again.
/// - A linked item saved with its retailer unchanged takes the linked
///   seller's current name, which exports and other profiles read.
Future<EquipmentItem> applySellerRules(
  AppDatabase db, {
  required EquipmentItem? stored,
  required EquipmentItem next,
}) async {
  var item = next;
  for (final role in GearContactRole.values) {
    item = await _applyContactRules(db, role, stored: stored, next: item);
  }
  return item;
}

Future<EquipmentItem> _applyContactRules(
  AppDatabase db,
  GearContactRole role, {
  required EquipmentItem? stored,
  required EquipmentItem next,
}) async {
  final buddyId = role.buddyIdOf(next);
  final centerId = role.diveCenterIdOf(next);
  if (buddyId != null && centerId != null) {
    throw ArgumentError.value(
      next.id,
      'equipment',
      'A gear item names one ${role.name}: a buddy or a dive centre, not both',
    );
  }
  if (stored == null) return next;
  final linksKept =
      buddyId == role.buddyIdOf(stored) &&
      centerId == role.diveCenterIdOf(stored);
  final linked = buddyId != null || centerId != null;
  if (!linksKept || !linked) return next;
  final name = _trimmed(next.attrText(role.attrKey));
  final current = await _linkedName(db, buddyId: buddyId, centerId: centerId);
  if (name == _trimmed(stored.attrText(role.attrKey))) {
    return current == null || current == name
        ? next
        : withContactName(next, role, current);
  }
  if (name != null && name == current) return next;
  return role.withoutLinks(next);
}

/// [item] with [name] as the stored name of its [role].
EquipmentItem withContactName(
  EquipmentItem item,
  GearContactRole role,
  String name,
) => item.copyWith(
  attributes: [
    for (final a in item.attributes)
      if (a.isCustom || a.key != role.attrKey) a,
    EquipmentAttribute.curated(
      equipmentId: item.id,
      key: role.attrKey,
      valueText: name,
    ),
  ],
);

String? _trimmed(String? value) {
  final t = value?.trim();
  return (t == null || t.isEmpty) ? null : t;
}

Future<String?> _linkedName(
  AppDatabase db, {
  required String? buddyId,
  required String? centerId,
}) async {
  if (buddyId != null) {
    final row = await (db.select(
      db.buddies,
    )..where((t) => t.id.equals(buddyId))).getSingleOrNull();
    return _trimmed(row?.name);
  }
  if (centerId == null) return null;
  final row = await (db.select(
    db.diveCenters,
  )..where((t) => t.id.equals(centerId))).getSingleOrNull();
  return _trimmed(row?.name);
}
