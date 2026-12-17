import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';

const _uuid = Uuid();

/// What a buddy merge did to group memberships and tag links (issue
/// #5814), so its undo can put them back: each moved row's original buddy,
/// and the rows it removed because the survivor already had that group or
/// tag.
class BuddyAffiliationMergeSnapshot {
  final Map<String, String> memberOriginalBuddyIds;
  final List<BuddyGroupMemberRow> removedMembers;
  final Map<String, String> tagOriginalBuddyIds;
  final List<BuddyTagRow> removedTags;

  const BuddyAffiliationMergeSnapshot({
    this.memberOriginalBuddyIds = const {},
    this.removedMembers = const [],
    this.tagOriginalBuddyIds = const {},
    this.removedTags = const [],
  });
}

/// Moves the group memberships and tag links of [fromBuddyIds] to
/// [toBuddyId] for a buddy merge about to delete [fromBuddyIds], whose
/// cascade would otherwise drop them untombstoned. A group or tag the
/// survivor already has keeps the survivor's row; the duplicate's is
/// deleted and tombstoned. Runs inside the caller's transaction and does
/// not notify.
Future<BuddyAffiliationMergeSnapshot> repointBuddyAffiliationsForMerge(
  AppDatabase db,
  SyncRepository syncRepository, {
  required List<String> fromBuddyIds,
  required String toBuddyId,
  required int now,
}) async {
  if (fromBuddyIds.isEmpty) return const BuddyAffiliationMergeSnapshot();

  final memberOriginals = <String, String>{};
  final removedMembers = <BuddyGroupMemberRow>[];
  final m = db.buddyGroupMembers;
  final groupsHeld = {
    for (final r in await (db.select(
      m,
    )..where((t) => t.buddyId.equals(toBuddyId))).get())
      r.groupId,
  };
  for (final row in await (db.select(
    m,
  )..where((t) => t.buddyId.isIn(fromBuddyIds))).get()) {
    if (groupsHeld.add(row.groupId)) {
      await (db.update(m)..where((t) => t.id.equals(row.id))).write(
        BuddyGroupMembersCompanion(buddyId: Value(toBuddyId)),
      );
      await syncRepository.markRecordPending(
        entityType: 'buddyGroupMembers',
        recordId: row.id,
        localUpdatedAt: now,
      );
      memberOriginals[row.id] = row.buddyId;
    } else {
      await (db.delete(m)..where((t) => t.id.equals(row.id))).go();
      await syncRepository.logDeletion(
        entityType: 'buddyGroupMembers',
        recordId: row.id,
      );
      removedMembers.add(row);
    }
  }

  final tagOriginals = <String, String>{};
  final removedTags = <BuddyTagRow>[];
  final l = db.buddyTags;
  final tagsHeld = {
    for (final r in await (db.select(
      l,
    )..where((t) => t.buddyId.equals(toBuddyId))).get())
      r.tagId,
  };
  for (final row in await (db.select(
    l,
  )..where((t) => t.buddyId.isIn(fromBuddyIds))).get()) {
    if (tagsHeld.add(row.tagId)) {
      await (db.update(l)..where((t) => t.id.equals(row.id))).write(
        BuddyTagsCompanion(buddyId: Value(toBuddyId)),
      );
      await syncRepository.markRecordPending(
        entityType: 'buddyTags',
        recordId: row.id,
        localUpdatedAt: now,
      );
      tagOriginals[row.id] = row.buddyId;
    } else {
      await (db.delete(l)..where((t) => t.id.equals(row.id))).go();
      await syncRepository.logDeletion(
        entityType: 'buddyTags',
        recordId: row.id,
      );
      removedTags.add(row);
    }
  }

  return BuddyAffiliationMergeSnapshot(
    memberOriginalBuddyIds: memberOriginals,
    removedMembers: removedMembers,
    tagOriginalBuddyIds: tagOriginals,
    removedTags: removedTags,
  );
}

/// Reverses [repointBuddyAffiliationsForMerge] once the merged buddies
/// exist again: moved memberships go back to their buddy, moved tag links
/// are re-made under fresh ids, and removed rows are re-inserted under
/// their own ids with their tombstones dropped. Runs
/// inside the caller's transaction and does not notify.
Future<void> undoBuddyAffiliationMerge(
  AppDatabase db,
  SyncRepository syncRepository,
  BuddyAffiliationMergeSnapshot snapshot, {
  required int now,
}) async {
  for (final MapEntry(key: id, value: buddyId)
      in snapshot.memberOriginalBuddyIds.entries) {
    await (db.update(db.buddyGroupMembers)..where((t) => t.id.equals(id)))
        .write(BuddyGroupMembersCompanion(buddyId: Value(buddyId)));
    await syncRepository.markRecordPending(
      entityType: 'buddyGroupMembers',
      recordId: id,
      localUpdatedAt: now,
    );
  }
  // A tag link goes back under a fresh id, its moved row tombstoned: a peer
  // applies an incoming buddy_tags row with DoNothing on an id it holds, so
  // rewriting the row's buddy_id would leave the link on the survivor there.
  for (final MapEntry(key: id, value: buddyId)
      in snapshot.tagOriginalBuddyIds.entries) {
    final moved = await (db.select(
      db.buddyTags,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (moved == null) continue;
    await (db.delete(db.buddyTags)..where((t) => t.id.equals(id))).go();
    await syncRepository.logDeletion(entityType: 'buddyTags', recordId: id);
    final relinked = await db
        .into(db.buddyTags)
        .insertReturningOrNull(
          moved.copyWith(id: _uuid.v4(), buddyId: buddyId),
          onConflict: DoNothing<$BuddyTagsTable, BuddyTagRow>(target: const []),
        );
    if (relinked == null) continue;
    await syncRepository.markRecordPending(
      entityType: 'buddyTags',
      recordId: relinked.id,
      localUpdatedAt: now,
    );
  }
  for (final row in snapshot.removedMembers) {
    final inserted = await db
        .into(db.buddyGroupMembers)
        .insertReturningOrNull(
          row,
          onConflict: DoNothing<$BuddyGroupMembersTable, BuddyGroupMemberRow>(
            target: const [],
          ),
        );
    if (inserted == null) continue;
    await _revive(syncRepository, 'buddyGroupMembers', row.id, now);
  }
  for (final row in snapshot.removedTags) {
    final inserted = await db
        .into(db.buddyTags)
        .insertReturningOrNull(
          row,
          onConflict: DoNothing<$BuddyTagsTable, BuddyTagRow>(target: const []),
        );
    if (inserted == null) continue;
    await _revive(syncRepository, 'buddyTags', row.id, now);
  }
}

Future<void> _revive(
  SyncRepository syncRepository,
  String entityType,
  String id,
  int now,
) async {
  await syncRepository.removeDeletion(entityType: entityType, recordId: id);
  await syncRepository.markRecordPending(
    entityType: entityType,
    recordId: id,
    localUpdatedAt: now,
  );
}

/// Tombstones the group memberships and tag links of [buddyIds] ahead of
/// their delete (issue #5814), whose cascade would remove the rows without a
/// word to other devices. Every path that deletes buddies calls it. Runs
/// inside the caller's transaction and does not notify.
Future<void> tombstoneBuddyAffiliations(
  AppDatabase db,
  SyncRepository syncRepository,
  List<String> buddyIds,
) async {
  if (buddyIds.isEmpty) return;
  for (final row in await (db.select(
    db.buddyGroupMembers,
  )..where((t) => t.buddyId.isIn(buddyIds))).get()) {
    await syncRepository.logDeletion(
      entityType: 'buddyGroupMembers',
      recordId: row.id,
    );
  }
  for (final row in await (db.select(
    db.buddyTags,
  )..where((t) => t.buddyId.isIn(buddyIds))).get()) {
    await syncRepository.logDeletion(entityType: 'buddyTags', recordId: row.id);
  }
}
