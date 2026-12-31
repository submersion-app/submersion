import 'package:collection/collection.dart';
import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_seller.dart';

const _linkChunkSize = 500;

/// A gear item's buddy seller, or buyer (issue #6254), and the name stored
/// with it before a merge moved it, for the merge's undo (issue #5140).
typedef SellerLinkSnapshot = ({String buddyId, String? retailer});

/// Writes each buddy's current name into the `retailer` of every item that
/// [buddyIds] sold, drops the link and stages the item (issue #5140). The
/// item keeps who sold it, as typed. The schema's SET NULL would clear the
/// link too, but it reaches no peer and keeps no name. Run it inside the
/// deleting transaction, before the buddies go.
///
/// Here and below, [role] picks the seller or the buyer (issue #6254); a
/// caller runs it for each of [GearContactRole.values].
Future<void> clearEquipmentSellerBuddyLinks(
  AppDatabase db,
  SyncRepository syncRepository,
  Iterable<String> buddyIds, {
  required int now,
  GearContactRole role = GearContactRole.seller,
}) async {
  final names = await _buddyNames(db, buddyIds);
  for (final item in await _linkedTo(db, role, buddyIds, buddies: true)) {
    await _write(
      db,
      syncRepository,
      item.id,
      role: role,
      buddyId: null,
      centerId: null,
      name: names[role.buddyColumn(item)],
      now: now,
    );
  }
}

/// [clearEquipmentSellerBuddyLinks] for the dive centres [centerIds].
Future<void> clearEquipmentSellerCenterLinks(
  AppDatabase db,
  SyncRepository syncRepository,
  Iterable<String> centerIds, {
  required int now,
  GearContactRole role = GearContactRole.seller,
}) async {
  final names = <String, String>{};
  for (final chunk in centerIds.toSet().slices(_linkChunkSize)) {
    for (final row in await (db.select(
      db.diveCenters,
    )..where((t) => t.id.isIn(chunk))).get()) {
      names[row.id] = row.name;
    }
  }
  for (final item in await _linkedTo(db, role, centerIds, buddies: false)) {
    await _write(
      db,
      syncRepository,
      item.id,
      role: role,
      buddyId: null,
      centerId: null,
      name: names[role.centerColumn(item)],
      now: now,
    );
  }
}

/// Moves every item sold by one of [fromBuddyIds] onto [toBuddyId], named
/// as the survivor, and stages it, for a buddy merge. Returns each moved
/// item's previous buddy and name, which [restoreEquipmentSellerBuddyLinks]
/// puts back on an undo. Run it inside the merge's transaction, before the
/// duplicates go.
Future<Map<String, SellerLinkSnapshot>> repointEquipmentSellerBuddyLinks(
  AppDatabase db,
  SyncRepository syncRepository, {
  required List<String> fromBuddyIds,
  required String toBuddyId,
  required int now,
  GearContactRole role = GearContactRole.seller,
}) async {
  final items = await _linkedTo(db, role, fromBuddyIds, buddies: true);
  if (items.isEmpty) return const {};
  final survivor = (await _buddyNames(db, [toBuddyId]))[toBuddyId];
  final previous = <String, SellerLinkSnapshot>{};
  for (final item in items) {
    previous[item.id] = (
      buddyId: role.buddyColumn(item)!,
      retailer: (await _nameRow(db, item.id, role))?.valueText,
    );
    await _write(
      db,
      syncRepository,
      item.id,
      role: role,
      buddyId: toBuddyId,
      centerId: null,
      name: survivor,
      now: now,
    );
  }
  return previous;
}

/// Puts each item in [previous] back on its buddy under its old name, for a
/// merge's undo. Run it after the merged buddies exist again.
Future<void> restoreEquipmentSellerBuddyLinks(
  AppDatabase db,
  SyncRepository syncRepository,
  Map<String, SellerLinkSnapshot> previous, {
  required int now,
  GearContactRole role = GearContactRole.seller,
}) async {
  for (final entry in previous.entries) {
    await _write(
      db,
      syncRepository,
      entry.key,
      role: role,
      buddyId: entry.value.buddyId,
      centerId: null,
      name: entry.value.retailer,
      now: now,
    );
  }
}

/// Drops the sale of every item in [ids] (issue #6254): who bought it, the
/// price and its currency. For the shortcuts that change a status without
/// saving the item; the caller stages the items. Run it inside the write's
/// transaction.
Future<void> clearEquipmentSale(
  AppDatabase db,
  SyncRepository syncRepository,
  Iterable<String> ids,
) async {
  for (final chunk in ids.toSet().slices(_linkChunkSize)) {
    await (db.update(db.equipment)..where((t) => t.id.isIn(chunk))).write(
      const EquipmentCompanion(
        buyerBuddyId: Value(null),
        buyerDiveCenterId: Value(null),
        salePrice: Value(null),
        saleCurrency: Value(null),
      ),
    );
    final names =
        await (db.select(db.equipmentAttributes)..where(
              (t) =>
                  t.equipmentId.isIn(chunk) &
                  t.attrKey.equals(EquipmentAttrKeys.buyer) &
                  t.isCustom.equals(false),
            ))
            .get();
    for (final row in names) {
      await (db.delete(
        db.equipmentAttributes,
      )..where((t) => t.id.equals(row.id))).go();
      await syncRepository.logDeletion(
        entityType: 'equipmentAttributes',
        recordId: row.id,
      );
    }
  }
}

Future<Map<String, String>> _buddyNames(
  AppDatabase db,
  Iterable<String> buddyIds,
) async {
  final names = <String, String>{};
  for (final chunk in buddyIds.toSet().slices(_linkChunkSize)) {
    for (final row in await (db.select(
      db.buddies,
    )..where((t) => t.id.isIn(chunk))).get()) {
      names[row.id] = row.name;
    }
  }
  return names;
}

extension on GearContactRole {
  String? buddyColumn(EquipmentData row) => switch (this) {
    GearContactRole.seller => row.sellerBuddyId,
    GearContactRole.buyer => row.buyerBuddyId,
  };

  String? centerColumn(EquipmentData row) => switch (this) {
    GearContactRole.seller => row.sellerDiveCenterId,
    GearContactRole.buyer => row.buyerDiveCenterId,
  };
}

/// The items whose seller or buyer is one of [ids]: buddies, or centres.
Future<List<EquipmentData>> _linkedTo(
  AppDatabase db,
  GearContactRole role,
  Iterable<String> ids, {
  required bool buddies,
}) async {
  final rows = <EquipmentData>[];
  for (final chunk in ids.toSet().slices(_linkChunkSize)) {
    rows.addAll(
      await (db.select(db.equipment)..where(
            (t) => switch ((role, buddies)) {
              (GearContactRole.seller, true) => t.sellerBuddyId,
              (GearContactRole.seller, false) => t.sellerDiveCenterId,
              (GearContactRole.buyer, true) => t.buyerBuddyId,
              (GearContactRole.buyer, false) => t.buyerDiveCenterId,
            }.isIn(chunk),
          ))
          .get(),
    );
  }
  return rows;
}

/// The row with item [equipmentId]'s seller or buyer name, found by its key rather than its id:
/// a fold moves the folded item's rows without re-keying them, so the row
/// can carry another item's curated id.
Future<EquipmentAttributeRow?> _nameRow(
  AppDatabase db,
  String equipmentId,
  GearContactRole role,
) =>
    (db.select(db.equipmentAttributes)..where(
          (t) =>
              t.equipmentId.equals(equipmentId) &
              t.attrKey.equals(role.attrKey) &
              t.isCustom.equals(false),
        ))
        .getSingleOrNull();

/// Sets item [equipmentId]'s [role] links and the row with its name ([name]
/// null or blank removes it, with a tombstone), and stages what changed.
Future<void> _write(
  AppDatabase db,
  SyncRepository syncRepository,
  String equipmentId, {
  required GearContactRole role,
  required String? buddyId,
  required String? centerId,
  required String? name,
  required int now,
}) async {
  await (db.update(db.equipment)..where((t) => t.id.equals(equipmentId))).write(
    switch (role) {
      GearContactRole.seller => EquipmentCompanion(
        sellerBuddyId: Value(buddyId),
        sellerDiveCenterId: Value(centerId),
        updatedAt: Value(now),
      ),
      GearContactRole.buyer => EquipmentCompanion(
        buyerBuddyId: Value(buddyId),
        buyerDiveCenterId: Value(centerId),
        updatedAt: Value(now),
      ),
    },
  );
  await syncRepository.markRecordPending(
    entityType: 'equipment',
    recordId: equipmentId,
    localUpdatedAt: now,
  );

  final existing = await _nameRow(db, equipmentId, role);
  final attrId =
      existing?.id ?? EquipmentAttribute.curatedId(equipmentId, role.attrKey);
  final text = name?.trim();
  if (text == null || text.isEmpty) {
    if (existing == null) return;
    await (db.delete(
      db.equipmentAttributes,
    )..where((t) => t.id.equals(attrId))).go();
    await syncRepository.logDeletion(
      entityType: 'equipmentAttributes',
      recordId: attrId,
    );
    return;
  }
  if (existing?.valueText == text) return;
  await db
      .into(db.equipmentAttributes)
      .insertOnConflictUpdate(
        EquipmentAttributesCompanion(
          id: Value(attrId),
          equipmentId: Value(equipmentId),
          attrKey: Value(role.attrKey),
          isCustom: const Value(false),
          valueText: Value(text),
          valueNum: const Value(null),
          valueUnit: const Value(null),
          sortOrder: Value(existing?.sortOrder ?? 0),
          createdAt: Value(existing?.createdAt ?? now),
          updatedAt: Value(now),
        ),
      );
  await syncRepository.markRecordPending(
    entityType: 'equipmentAttributes',
    recordId: attrId,
    localUpdatedAt: now,
  );
}
