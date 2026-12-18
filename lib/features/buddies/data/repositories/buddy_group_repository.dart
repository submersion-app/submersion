import 'dart:math';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart'
    show buddyLabel;
import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';

/// Buddy groups and their members (issue #5814).
///
/// Every read that lists groups takes the active profile's [diverId] and
/// returns only that profile's groups, so one profile's private grouping
/// never shows in another, even around a buddy or centre both can see.
/// Members are clockless children of the group (#1769): changing them marks
/// each member row pending and never re-stamps the group.
class BuddyGroupRepository {
  AppDatabase get _db => DatabaseService.instance.database;
  final SyncRepository _syncRepository = SyncRepository();
  final _uuid = const Uuid();
  final _log = LoggerService.forClass(BuddyGroupRepository);

  /// Ticks on any change to a group or its members.
  Stream<void> watchChanges() => _db.tableUpdates(
    TableUpdateQuery.onAllTables([_db.buddyGroups, _db.buddyGroupMembers]),
  );

  /// The profile's groups, alphabetical (case and accents folded).
  Future<List<BuddyGroup>> getGroups({required String diverId}) async {
    final rows = await (_db.select(
      _db.buddyGroups,
    )..where((t) => t.diverId.equals(diverId))).get();
    return _withMembers(rows);
  }

  /// The group [id]; with [diverId], only when that profile owns it, so a
  /// page opened on another profile's group id reads nothing.
  Future<BuddyGroup?> getGroup(String id, {String? diverId}) async {
    final row =
        await (_db.select(_db.buddyGroups)..where(
              (t) =>
                  t.id.equals(id) &
                  (diverId == null
                      ? const Constant(true)
                      : t.diverId.equals(diverId)),
            ))
            .getSingleOrNull();
    if (row == null) return null;
    return (await _withMembers([row])).single;
  }

  /// The profile's groups that [buddyId] belongs to, alphabetical.
  Future<List<BuddyGroup>> groupsForBuddy(
    String buddyId, {
    required String diverId,
  }) async {
    final query =
        _db.select(_db.buddyGroups).join([
          innerJoin(
            _db.buddyGroupMembers,
            _db.buddyGroupMembers.groupId.equalsExp(_db.buddyGroups.id),
          ),
        ])..where(
          _db.buddyGroups.diverId.equals(diverId) &
              _db.buddyGroupMembers.buddyId.equals(buddyId),
        );
    final rows = [
      for (final r in await query.get()) r.readTable(_db.buddyGroups),
    ];
    return _withMembers(rows);
  }

  /// The ids of every group [buddyId] belongs to, whatever profile owns it,
  /// and nothing else: for the buddy page's sitting, which writes back only
  /// the ids it changed and names groups only from the active profile's
  /// own, so another profile's group never has its details read.
  Future<List<String>> groupIdsContainingBuddy(String buddyId) async {
    final rows =
        await (_db.selectOnly(_db.buddyGroupMembers)
              ..addColumns([_db.buddyGroupMembers.groupId])
              ..where(_db.buddyGroupMembers.buddyId.equals(buddyId)))
            .get();
    return [for (final r in rows) r.read(_db.buddyGroupMembers.groupId)!];
  }

  /// The profile's groups that link the dive centre [diveCenterId],
  /// alphabetical: that shop's people.
  Future<List<BuddyGroup>> groupsForCenter(
    String diveCenterId, {
    required String diverId,
  }) async {
    final rows =
        await (_db.select(_db.buddyGroups)..where(
              (t) =>
                  t.diverId.equals(diverId) &
                  t.diveCenterId.equals(diveCenterId),
            ))
            .get();
    return _withMembers(rows);
  }

  /// The group's members by name (case and accents folded), each with its
  /// name suffix (issue #5795), read in one query however large the group.
  Future<List<({String id, String name, String? nameSuffix})>> memberNames(
    String groupId,
  ) async {
    final query = _db.select(_db.buddyGroupMembers).join([
      innerJoin(
        _db.buddies,
        _db.buddies.id.equalsExp(_db.buddyGroupMembers.buddyId),
      ),
    ])..where(_db.buddyGroupMembers.groupId.equals(groupId));
    final members = [
      for (final r in await query.get())
        (
          id: r.readTable(_db.buddies).id,
          name: r.readTable(_db.buddies).name,
          nameSuffix: r.readTable(_db.buddies).nameSuffix,
        ),
    ];
    return members..sort(
      (a, b) => compareTextForSort(
        buddyLabel(a.name, a.nameSuffix),
        buddyLabel(b.name, b.nameSuffix),
      ),
    );
  }

  /// Buddy id to the ids of the profile's groups the buddy is in.
  Future<Map<String, Set<String>>> membershipByBuddy({
    required String diverId,
  }) async {
    final query = _db.select(_db.buddyGroupMembers).join([
      innerJoin(
        _db.buddyGroups,
        _db.buddyGroups.id.equalsExp(_db.buddyGroupMembers.groupId),
      ),
    ])..where(_db.buddyGroups.diverId.equals(diverId));
    final map = <String, Set<String>>{};
    for (final r in await query.get()) {
      final member = r.readTable(_db.buddyGroupMembers);
      (map[member.buddyId] ??= <String>{}).add(member.groupId);
    }
    return map;
  }

  /// Inserts [group] with a fresh id when its id is empty, and its members.
  Future<BuddyGroup> createGroup(BuddyGroup group) async {
    try {
      final id = group.id.isEmpty ? _uuid.v4() : group.id;
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.transaction(() async {
        await _db
            .into(_db.buddyGroups)
            .insert(
              BuddyGroupsCompanion.insert(
                id: id,
                diverId: group.diverId,
                name: group.name.trim(),
                diveCenterId: Value(group.diveCenterId),
                notes: Value(group.notes.trim()),
                createdAt: now,
                updatedAt: now,
              ),
            );
        await _syncRepository.markRecordPending(
          entityType: 'buddyGroups',
          recordId: id,
          localUpdatedAt: now,
        );
        await _applyMembers(id, group.memberIds.toSet(), now);
      });
      SyncEventBus.notifyLocalChange();
      return (await getGroup(id))!;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to create buddy group ${group.name}',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Saves [group]'s name, centre and notes. Members are left alone: see
  /// [setMembers]. Throws a [StateError] when the group no longer exists (a
  /// sync deleted it), so an edit is never reported saved when it was not.
  Future<void> updateGroup(BuddyGroup group) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final updated =
          await (_db.update(
            _db.buddyGroups,
          )..where((t) => t.id.equals(group.id))).write(
            BuddyGroupsCompanion(
              name: Value(group.name.trim()),
              diveCenterId: Value(group.diveCenterId),
              notes: Value(group.notes.trim()),
              updatedAt: Value(now),
            ),
          );
      if (updated == 0) {
        throw StateError('Buddy group ${group.id} no longer exists');
      }
      await _syncRepository.markRecordPending(
        entityType: 'buddyGroups',
        recordId: group.id,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to update buddy group ${group.id}',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Deletes the group and its members, tombstoning both. The buddies stay.
  Future<void> deleteGroup(String id) async {
    try {
      await _db.transaction(() async {
        final members = await (_db.select(
          _db.buddyGroupMembers,
        )..where((t) => t.groupId.equals(id))).get();
        for (final m in members) {
          await _syncRepository.logDeletion(
            entityType: 'buddyGroupMembers',
            recordId: m.id,
          );
        }
        await (_db.delete(_db.buddyGroups)..where((t) => t.id.equals(id))).go();
        await _syncRepository.logDeletion(
          entityType: 'buddyGroups',
          recordId: id,
        );
      });
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to delete buddy group $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Makes [buddyIds] the group's members: adds the missing, removes (and
  /// tombstones) the rest. A group or buddy that no longer exists (a sync
  /// deleted it while a page held it) is skipped, so the save goes through.
  Future<void> setMembers(String groupId, Set<String> buddyIds) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.transaction(() async {
      if (!await _groupExists(groupId)) return;
      await _applyMembers(groupId, buddyIds, now);
    });
    SyncEventBus.notifyLocalChange();
  }

  /// Adds [buddyId] to the group; nothing when either is gone, as for
  /// [setMembers].
  Future<void> addBuddyToGroup(String groupId, String buddyId) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.transaction(() async {
      if (!await _groupExists(groupId)) return;
      if ((await _existingBuddyIds({buddyId})).isEmpty) return;
      if (await _memberRow(groupId, buddyId) != null) return;
      await _insertMember(groupId, buddyId, now);
    });
    SyncEventBus.notifyLocalChange();
  }

  Future<void> removeBuddyFromGroup(String groupId, String buddyId) async {
    await _db.transaction(() async {
      final row = await _memberRow(groupId, buddyId);
      if (row != null) await _deleteMember(row.id);
    });
    SyncEventBus.notifyLocalChange();
  }

  Future<void> _applyMembers(String groupId, Set<String> want, int now) async {
    final stored = await (_db.select(
      _db.buddyGroupMembers,
    )..where((t) => t.groupId.equals(groupId))).get();
    final have = {for (final r in stored) r.buddyId};
    for (final r in stored) {
      if (!want.contains(r.buddyId)) await _deleteMember(r.id);
    }
    final adding = want.difference(have);
    for (final buddyId in await _existingBuddyIds(adding)) {
      await _insertMember(groupId, buddyId, now);
    }
  }

  Future<bool> _groupExists(String groupId) async =>
      await (_db.select(
        _db.buddyGroups,
      )..where((t) => t.id.equals(groupId))).getSingleOrNull() !=
      null;

  /// Which of [ids] are buddies that still exist, in chunks well under
  /// SQLite's bound-variable limit.
  Future<Set<String>> _existingBuddyIds(Set<String> ids) async {
    final list = ids.toList();
    final found = <String>{};
    for (var i = 0; i < list.length; i += 500) {
      final chunk = list.sublist(i, min(i + 500, list.length));
      final rows =
          await (_db.selectOnly(_db.buddies)
                ..addColumns([_db.buddies.id])
                ..where(_db.buddies.id.isIn(chunk)))
              .get();
      found.addAll(rows.map((r) => r.read(_db.buddies.id)!));
    }
    return found;
  }

  Future<BuddyGroupMemberRow?> _memberRow(String groupId, String buddyId) =>
      (_db.select(_db.buddyGroupMembers)..where(
            (t) => t.groupId.equals(groupId) & t.buddyId.equals(buddyId),
          ))
          .getSingleOrNull();

  Future<void> _insertMember(String groupId, String buddyId, int now) async {
    final id = _uuid.v4();
    await _db
        .into(_db.buddyGroupMembers)
        .insert(
          BuddyGroupMembersCompanion.insert(
            id: id,
            groupId: groupId,
            buddyId: buddyId,
            createdAt: now,
          ),
        );
    await _syncRepository.markRecordPending(
      entityType: 'buddyGroupMembers',
      recordId: id,
      localUpdatedAt: now,
    );
  }

  Future<void> _deleteMember(String id) async {
    await (_db.delete(
      _db.buddyGroupMembers,
    )..where((t) => t.id.equals(id))).go();
    await _syncRepository.logDeletion(
      entityType: 'buddyGroupMembers',
      recordId: id,
    );
  }

  Future<List<BuddyGroup>> _withMembers(List<BuddyGroupRow> rows) async {
    if (rows.isEmpty) return const [];
    final ids = [for (final r in rows) r.id];
    final members = await (_db.select(
      _db.buddyGroupMembers,
    )..where((t) => t.groupId.isIn(ids))).get();
    final byGroup = <String, List<String>>{};
    for (final m in members) {
      (byGroup[m.groupId] ??= []).add(m.buddyId);
    }
    final groups = [
      for (final r in rows) _fromRow(r, byGroup[r.id] ?? const []),
    ]..sort((a, b) => compareTextForSort(a.name, b.name));
    return groups;
  }

  static BuddyGroup _fromRow(
    BuddyGroupRow row,
    List<String> memberIds,
  ) => BuddyGroup(
    id: row.id,
    diverId: row.diverId,
    name: row.name,
    diveCenterId: row.diveCenterId,
    notes: row.notes,
    memberIds: memberIds,
    createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt, isUtc: true),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt, isUtc: true),
  );
}
