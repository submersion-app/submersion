import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart' as db;
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_computer/domain/services/computer_item_merge_rules.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_merge_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/equipment/data/services/equipment_item_fold.dart';

/// What an item merge did, for the snackbar and for navigation.
class DiveComputerItemMergeResult {
  const DiveComputerItemMergeResult({
    required this.keptItemId,
    required this.foldedItemIds,
    this.survivorComputerId,
    required this.mergedComputerIds,
  });

  /// The Equipment item that is now the device's one entry.
  final String keptItemId;

  /// The items folded into [keptItemId] and deleted.
  final List<String> foldedItemIds;

  /// The registration bound to [keptItemId], or null when none of the
  /// items had one.
  final String? survivorComputerId;

  /// The registrations folded into [survivorComputerId] and deleted.
  final List<String> mergedComputerIds;
}

/// Merges Dive Computer Equipment items into the one the diver keeps
/// (issue #5840), including an item added by hand.
///
/// Composes the two merges that already exist: the registrations behind the
/// items fold into one with [DiveComputerMergeRepository.mergeComputers],
/// the surviving registration is bound to the kept item, and every other
/// item folds into it with [EquipmentItemFold]. The steps commit one after
/// another rather than in one transaction, as the registration merge already
/// does with its own item fold: each leaves valid data, so an interrupted
/// merge leaves duplicates to merge again, never a dangling link.
class DiveComputerItemMerge {
  DiveComputerItemMerge({
    DiveComputerMergeRepository? computerMerge,
    EquipmentItemFold? itemFold,
    DiveComputerRepository? computers,
    SyncRepository? syncRepository,
  }) : _computerMerge = computerMerge ?? DiveComputerMergeRepository(),
       _itemFold = itemFold ?? EquipmentItemFold(),
       _computers = computers ?? DiveComputerRepository(),
       _syncRepository = syncRepository ?? SyncRepository();

  final DiveComputerMergeRepository _computerMerge;
  final EquipmentItemFold _itemFold;
  final DiveComputerRepository _computers;
  final SyncRepository _syncRepository;
  final _log = LoggerService.forClass(DiveComputerItemMerge);

  db.AppDatabase get _db => DatabaseService.instance.database;

  /// Merges [itemIds] into [keepItemId].
  ///
  /// Throws [StateError], writing nothing, when an item is missing, and
  /// [ArgumentError] when an item is not a dive computer, the items belong
  /// to different divers, [keepItemId] is not among them, or there is
  /// nothing to merge. Throws [StateError] after the registrations merged
  /// when an item cannot be folded.
  ///
  /// [looseComputerIds] are registrations with no item that join the merge
  /// (see [planComputerItemMerge]); one that has an item throws
  /// [ArgumentError].
  Future<DiveComputerItemMergeResult> merge({
    required List<String> itemIds,
    required String keepItemId,
    List<String> looseComputerIds = const [],
  }) =>
      // One Merge in the change log: the registration merge and the folds
      // open their own scopes, which join this one.
      ChangeLogScope.bulk(
        DatabaseService.instance.databaseOrNull,
        label: ChangeLogLabels.merge,
        body: () => _merge(itemIds, keepItemId, looseComputerIds),
      );

  Future<DiveComputerItemMergeResult> _merge(
    List<String> itemIds,
    String keepItemId,
    List<String> looseComputerIds,
  ) async {
    final (:plan, :loose) = await _plan(itemIds, keepItemId, looseComputerIds);
    final survivor = plan.survivorComputerId;
    _log.info(
      'Merging computer items ${plan.foldItemIds} into $keepItemId '
      '(registrations ${plan.duplicateComputerIds} into $survivor)',
    );

    if (survivor != null && plan.duplicateComputerIds.isNotEmpty) {
      await _computerMerge.mergeComputers(
        survivorId: survivor,
        duplicateIds: plan.duplicateComputerIds,
      );
    }
    // Before the folds: the fold refuses an item a registration still
    // stands for, and the survivor's old item is one of those it folds.
    if (survivor != null) await _bind(survivor, keepItemId);

    for (final itemId in plan.foldItemIds) {
      // The registration merge folds its duplicates' items on its own.
      if (await _itemRow(itemId) == null) continue;
      final folded = await _itemFold.fold(fromId: itemId, intoId: keepItemId);
      if (!folded) {
        throw StateError('Could not fold equipment $itemId into $keepItemId');
      }
    }
    // A record with no item has no item to fold, so its notes join the kept
    // item here; the mirror below would otherwise overwrite them.
    await _absorbNotes(keepItemId, [for (final c in loose) c.notes]);
    // After the folds, which may have filled the kept item's blanks and
    // combined its notes.
    if (survivor != null) await _mirrorItem(survivor, keepItemId);

    SyncEventBus.notifyLocalChange();
    return DiveComputerItemMergeResult(
      keptItemId: keepItemId,
      foldedItemIds: plan.foldItemIds,
      survivorComputerId: survivor,
      mergedComputerIds: plan.duplicateComputerIds,
    );
  }

  /// Distinct dives a merge of [itemIds] into [keepItemId] would move: those
  /// the registration merge moves, and those any folded item is on.
  Future<int> countAffectedDives({
    required List<String> itemIds,
    required String keepItemId,
    List<String> looseComputerIds = const [],
  }) async {
    final (:plan, loose: _) = await _plan(
      itemIds,
      keepItemId,
      looseComputerIds,
    );
    final survivor = plan.survivorComputerId;
    final dives = <String>{
      if (survivor != null && plan.duplicateComputerIds.isNotEmpty)
        ...await _computerMerge.affectedDiveIds(
          survivorId: survivor,
          duplicateIds: plan.duplicateComputerIds,
        ),
    };
    if (plan.foldItemIds.isNotEmpty) {
      final linked =
          await (_db.selectOnly(_db.diveEquipment, distinct: true)
                ..addColumns([_db.diveEquipment.diveId])
                ..where(_db.diveEquipment.equipmentId.isIn(plan.foldItemIds)))
              .map((r) => r.read(_db.diveEquipment.diveId)!)
              .get();
      dives.addAll(linked);
    }
    return dives.length;
  }

  /// Distinct dives recorded by [computerIds] together: a dive two of them
  /// both hold a source for counts once, unlike the sum of their per-record
  /// counts.
  Future<int> countItemDives(List<String> computerIds) async {
    final ids = computerIds.toSet().toList();
    if (ids.isEmpty) return 0;
    final marks = List.filled(ids.length, '?').join(', ');
    final row = await _db
        .customSelect(
          'SELECT COUNT(*) AS dives FROM ('
          'SELECT dive_id FROM dive_data_sources WHERE computer_id IN ($marks) '
          'UNION SELECT id FROM dives WHERE computer_id IN ($marks))',
          variables: [
            for (final id in [...ids, ...ids]) Variable<String>(id),
          ],
          readsFrom: {_db.diveDataSources, _db.dives},
        )
        .getSingle();
    return row.read<int>('dives');
  }

  /// Loads and validates the items, then plans the merge. Writes nothing.
  /// Also returns the loose registrations as they were before the merge.
  Future<({ComputerItemMergePlan plan, List<DiveComputer> loose})> _plan(
    List<String> itemIds,
    String keepItemId,
    List<String> looseComputerIds,
  ) async {
    final candidates = <MergeCandidate>[];
    final owners = <String?>{};
    for (final itemId in itemIds.toSet()) {
      final row = await _itemRow(itemId);
      if (row == null) throw StateError('Equipment $itemId not found');
      if (row.type != 'computer') {
        throw ArgumentError.value(itemId, 'itemIds', 'is not a dive computer');
      }
      owners.add(row.diverId);
      candidates.add((
        itemId: itemId,
        computers: await _computers.getComputersForEquipment(itemId),
      ));
    }
    final loose = <DiveComputer>[];
    for (final id in looseComputerIds.toSet()) {
      final computer = await _computers.getComputerById(id);
      if (computer == null) throw StateError('Dive computer $id not found');
      if (computer.equipmentId != null) {
        throw ArgumentError.value(id, 'looseComputerIds', 'has an item');
      }
      loose.add(computer);
    }
    if (owners.length > 1) {
      throw ArgumentError('Items belong to different divers');
    }
    // A record with no item joins only its own diver's item: binding
    // another diver's computer to this gear would put it on their dives.
    final owner = owners.firstOrNull;
    for (final computer in loose) {
      if (owner != null &&
          computer.diverId != null &&
          computer.diverId != owner) {
        throw ArgumentError.value(
          computer.id,
          'looseComputerIds',
          'belongs to another diver',
        );
      }
    }
    final plan = planComputerItemMerge(
      candidates: candidates,
      keepItemId: keepItemId,
      loose: loose,
    );
    return (plan: plan, loose: loose);
  }

  Future<db.EquipmentData?> _itemRow(String id) => (_db.select(
    _db.equipment,
  )..where((t) => t.id.equals(id))).getSingleOrNull();

  /// Binds registration [computerId] to item [itemId]: its gear link, which
  /// no other write changes once a computer is registered.
  Future<void> _bind(String computerId, String itemId) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final changed =
        await (_db.update(_db.diveComputers)..where(
              (t) =>
                  t.id.equals(computerId) &
                  (t.equipmentId.isNull() | t.equipmentId.equals(itemId).not()),
            ))
            .write(
              db.DiveComputersCompanion(
                equipmentId: Value(itemId),
                updatedAt: Value(now),
              ),
            );
    if (changed == 0) return;
    await _syncRepository.markRecordPending(
      entityType: 'diveComputers',
      recordId: computerId,
      localUpdatedAt: now,
    );
  }

  /// Appends [notes] the kept item [itemId] does not already hold, trimmed
  /// and once each, as the item fold and the registration merge do.
  Future<void> _absorbNotes(String itemId, List<String> notes) async {
    final item = await _itemRow(itemId);
    if (item == null) return;
    final parts = <String>[];
    final seen = <String>{};
    for (final n in [item.notes, ...notes]) {
      final trimmed = n.trim();
      if (trimmed.isEmpty || !seen.add(trimmed)) continue;
      parts.add(trimmed);
    }
    final merged = parts.join('\n\n');
    if (merged == item.notes.trim()) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await (_db.update(_db.equipment)..where((t) => t.id.equals(itemId))).write(
      db.EquipmentCompanion(notes: Value(merged), updatedAt: Value(now)),
    );
    await _syncRepository.markRecordPending(
      entityType: 'equipment',
      recordId: itemId,
      localUpdatedAt: now,
    );
  }

  /// Gives registration [computerId] the name and notes of item [itemId],
  /// the invariant the Equipment editor and the Connect flow keep.
  Future<void> _mirrorItem(String computerId, String itemId) async {
    final item = await _itemRow(itemId);
    if (item == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final changed =
        await (_db.update(_db.diveComputers)..where(
              (t) =>
                  t.id.equals(computerId) &
                  (t.name.equals(item.name).not() |
                      t.notes.equals(item.notes).not()),
            ))
            .write(
              db.DiveComputersCompanion(
                name: Value(item.name),
                notes: Value(item.notes),
                updatedAt: Value(now),
              ),
            );
    if (changed == 0) return;
    await _syncRepository.markRecordPending(
      entityType: 'diveComputers',
      recordId: computerId,
      localUpdatedAt: now,
    );
  }
}
