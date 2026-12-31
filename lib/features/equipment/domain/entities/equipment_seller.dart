import 'package:equatable/equatable.dart';

import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

/// The two people or centres a gear item names: who sold it to the diver
/// (issue #5140) and who bought it from them (issue #6254). Each is a link
/// to a buddy or a saved dive centre, or a typed name, with the name kept in
/// the attribute [attrKey] either way.
enum GearContactRole {
  seller(EquipmentAttrKeys.retailer),
  buyer(EquipmentAttrKeys.buyer);

  const GearContactRole(this.attrKey);

  final String attrKey;

  String? buddyIdOf(EquipmentItem item) => switch (this) {
    seller => item.sellerBuddyId,
    buyer => item.buyerBuddyId,
  };

  String? diveCenterIdOf(EquipmentItem item) => switch (this) {
    seller => item.sellerDiveCenterId,
    buyer => item.buyerDiveCenterId,
  };

  /// [item] without this contact's links, its typed name kept.
  EquipmentItem withoutLinks(EquipmentItem item) => switch (this) {
    seller => item.copyWith(clearSellerLinks: true),
    buyer => item.copyWith(clearBuyerLinks: true),
  };
}

/// What a gear item's seller, or its buyer, is (issue #5140).
enum EquipmentSellerKind { buddy, diveCenter, typed }

/// A gear item's seller or buyer as it reads: a buddy or dive centre this profile
/// can open, or a typed name.
class EquipmentSeller extends Equatable {
  final EquipmentSellerKind kind;

  /// The buddy's or centre's id; null for a typed seller.
  final String? id;
  final String name;

  const EquipmentSeller({required this.kind, required this.name, this.id});

  @override
  List<Object?> get props => [kind, id, name];
}

/// [item]'s seller, read against the viewing profile's [buddies] and
/// [centers] by id. A link resolves to the target's current name; a link
/// this profile cannot open (another profile's buddy, or one not synced
/// yet) reads as the name stored with it, typed. Null when there is none.
///
/// With [role] buyer, who bought it instead (issue #6254): only Sold gear
/// has one, so anything else reads null whatever a sync left on the row.
EquipmentSeller? resolveEquipmentSeller(
  EquipmentItem item, {
  required Map<String, Buddy> buddies,
  required Map<String, DiveCenter> centers,
  GearContactRole role = GearContactRole.seller,
}) {
  if (role == GearContactRole.buyer && !item.isSold) return null;
  final buddy = buddies[role.buddyIdOf(item)];
  if (buddy != null) {
    return EquipmentSeller(
      kind: EquipmentSellerKind.buddy,
      id: buddy.id,
      // With the suffix, so same-named sellers are told apart (#5795).
      name: buddy.labelWithSuffix,
    );
  }
  final center = centers[role.diveCenterIdOf(item)];
  if (center != null) {
    return EquipmentSeller(
      kind: EquipmentSellerKind.diveCenter,
      id: center.id,
      name: center.name,
    );
  }
  final typed = item.attrText(role.attrKey)?.trim() ?? '';
  if (typed.isEmpty) return null;
  return EquipmentSeller(kind: EquipmentSellerKind.typed, name: typed);
}
