import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart' hide Trip;
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/checklists/data/repositories/checklist_template_repository.dart';
import 'package:submersion/features/checklists/domain/services/checklist_rows.dart';
import 'package:submersion/features/checklists/domain/entities/checklist_template.dart'
    as domain;
import 'package:submersion/features/checklists/domain/entities/trip_checklist_item.dart'
    as domain;
import 'package:submersion/features/checklists/domain/entities/trip_checklist_section.dart'
    as domain;
import 'package:submersion/features/checklists/data/repositories/trip_checklist_gear_link.dart';
import 'package:submersion/features/trips/data/repositories/trip_equipment_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';

import 'package:submersion/features/checklists/data/repositories/trip_checklist_section_repository.dart';

/// One checklist's sections and items, as a caller holds them.
typedef ChecklistRows = ({
  List<domain.TripChecklistSection> sections,
  List<domain.TripChecklistItem> items,
});

/// Item CRUD for one of a trip's checklists (issue #3356).
class TripChecklistRepository {
  AppDatabase get _db => DatabaseService.instance.database;
  final SyncRepository _syncRepository = SyncRepository();
  final _uuid = const Uuid();
  final _log = LoggerService.forClass(TripChecklistRepository);
  final _sections = TripChecklistSectionRepository();

  /// Ticks on equipment, its shares and trips too: a gear item reads as a
  /// plain one while its equipment is missing or unusable by the trip's
  /// diver (gearFollowsPacking), and turns back when that changes, a trip
  /// handed to another diver included.
  Stream<void> watchTripChecklistChanges() => _db.tableUpdates(
    TableUpdateQuery.onAllTables([
      _db.tripChecklistItems,
      _db.tripEquipment,
      _db.equipment,
      _db.equipmentShares,
      _db.trips,
    ]),
  );

  Stream<void> watchTripChecklistSectionChanges() =>
      _sections.watchTripChecklistSectionChanges();

  /// Every section of every checklist of [tripId], in one read.
  Future<List<domain.TripChecklistSection>> getSectionsForTrip(String tripId) =>
      _sections.getSectionsForTrip(tripId);

  Future<List<domain.TripChecklistSection>> getSectionsForChecklist(
    String checklistId,
  ) => _sections.getSectionsForChecklist(checklistId);

  /// Creates an empty section at the end of the checklist's section order.
  Future<domain.TripChecklistSection> createSection({
    required String checklistId,
    required String title,
    String? id,
  }) => _sections.createSection(checklistId: checklistId, title: title, id: id);

  Future<void> renameSection(String id, String title) =>
      _sections.renameSection(id, title);

  /// Persists a new section order. [orderedIds] must list every section of
  /// the checklist exactly once; sort order is the list position.
  Future<void> reorderSections(String checklistId, List<String> orderedIds) =>
      _sections.reorderSections(checklistId, orderedIds);

  /// Deletes a section. When [moveItemsToSectionId] is given, its items are
  /// reassigned there first; otherwise they are deleted with it. There is no
  /// third "leave items without a section" option here -- the diver already
  /// chose between these two in the delete confirmation dialog.
  Future<void> deleteSection(String id, {String? moveItemsToSectionId}) =>
      _sections.deleteSection(id, moveItemsToSectionId: moveItemsToSectionId);

  /// Resolves [title] to an existing section of [checklistId]
  /// (case-insensitive, matching the grouping fold the UI has always used),
  /// or creates one. Null or blank resolves to no section. Used by the item
  /// editor's section picker and by [applyTemplate], so re-applying a
  /// template is idempotent against sections exactly as it already is
  /// against items.
  Future<String?> findOrCreateSectionId(String checklistId, String? title) =>
      _sections.findOrCreateSectionId(checklistId, title);

  /// Moves [itemId] to [targetSectionId] (null = no section) and persists
  /// the checklist's full new item order in the same write. [orderedIds]
  /// must list every item of the checklist exactly once, in its new display
  /// order, the same contract [reorderSections] has for sections. One
  /// call covers both a same-section reorder (pass the item's current
  /// section again) and a cross-section move.
  Future<void> moveItem({
    required String checklistId,
    required String itemId,
    required String? targetSectionId,
    required List<String> orderedIds,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    // Only rows whose section or position actually changes are written and
    // queued for sync. Restamping every item in the checklist on each nudge
    // would queue a record per item, and its fresh clock could win a merge
    // over a concurrent edit made to an untouched item on another device.
    final changedIds = await _db.transaction(() async {
      final current = {
        for (final row in await (_db.select(
          _db.tripChecklistItems,
        )..where((t) => t.checklistId.equals(checklistId))).get())
          row.id: row,
      };
      final changed = <String>{};
      final moved = current[itemId];
      if (moved != null && moved.sectionId != targetSectionId) {
        await (_db.update(_db.tripChecklistItems)..where(
              (t) => t.id.equals(itemId) & t.checklistId.equals(checklistId),
            ))
            .write(
              TripChecklistItemsCompanion(
                sectionId: Value(targetSectionId),
                updatedAt: Value(now),
              ),
            );
        changed.add(itemId);
      }
      for (var i = 0; i < orderedIds.length; i++) {
        final row = current[orderedIds[i]];
        if (row == null || row.sortOrder == i) continue;
        await (_db.update(_db.tripChecklistItems)..where(
              (t) =>
                  t.id.equals(orderedIds[i]) &
                  t.checklistId.equals(checklistId),
            ))
            .write(
              TripChecklistItemsCompanion(
                sortOrder: Value(i),
                updatedAt: Value(now),
              ),
            );
        changed.add(orderedIds[i]);
      }
      return changed;
    });
    if (changedIds.isEmpty) return;
    for (final id in changedIds) {
      await _syncRepository.markRecordPending(
        entityType: 'tripChecklistItems',
        recordId: id,
        localUpdatedAt: now,
      );
    }
    SyncEventBus.notifyLocalChange();
  }

  /// Every item across every checklist of [tripId] (issue #3356), joined
  /// through `trip_checklists`. Used by the trip overview card, which needs
  /// individual due dates for its overdue/due-soon counts rather than just
  /// the done/total counts [getProgressForTrips] returns.
  ///
  /// With [viewerId], a gear item whose equipment that diver cannot use
  /// reads as a plain item (see gearFollowsPacking).
  Future<List<domain.TripChecklistItem>> getAllItemsForTrip(
    String tripId, {
    String? viewerId,
  }) async {
    try {
      return await _readItems(tripId: tripId, viewerId: viewerId);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get checklist items for trip $tripId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// One checklist's items; [viewerId] as in [getAllItemsForTrip].
  Future<List<domain.TripChecklistItem>> getByChecklistId(
    String checklistId, {
    String? viewerId,
  }) async {
    try {
      return await _readItems(checklistId: checklistId, viewerId: viewerId);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get checklist items for checklist $checklistId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<List<domain.TripChecklistItem>> _readItems({
    String? tripId,
    String? checklistId,
    String? viewerId,
  }) async {
    final items = _db.tripChecklistItems;
    final checklists = _db.tripChecklists;
    final packs = _db.tripEquipment;
    final gear = _db.equipment;
    final trips = _db.trips;
    final query =
        _db.select(items).join([
            innerJoin(checklists, checklists.id.equalsExp(items.checklistId)),
            leftOuterJoin(
              packs,
              packs.tripId.equalsExp(checklists.tripId) &
                  packs.equipmentId.equalsExp(items.equipmentId),
            ),
            leftOuterJoin(
              trips,
              trips.id.equalsExp(checklists.tripId),
              useColumns: false,
            ),
            leftOuterJoin(
              gear,
              gear.id.equalsExp(items.equipmentId) &
                  gearFollowsPacking(
                    _db,
                    gear,
                    trips.diverId,
                    viewerId: viewerId,
                  ),
              useColumns: false,
            ),
          ])
          ..addColumns([gear.id])
          ..orderBy([
            OrderingTerm.asc(checklists.sortOrder),
            OrderingTerm.asc(checklists.createdAt),
            OrderingTerm.asc(items.sortOrder),
          ]);
    if (tripId != null) query.where(checklists.tripId.equals(tripId));
    if (checklistId != null) query.where(items.checklistId.equals(checklistId));
    return query.map((row) {
      final item = _mapRow(row.readTable(items));
      if (item.equipmentId == null) return item;
      // The equipment was deleted since it was planned, has not synced here
      // yet, or is not usable on this trip (gearFollowsPacking): the row
      // reads as a plain item, ticked by its own is_done, so it never sits
      // there unticked for good.
      if (row.read(gear.id) == null) return item.copyWith(equipmentId: null);
      final packed = row.readTableOrNull(packs);
      return item.copyWith(
        isDone: packed != null,
        completedAt: packed == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(packed.createdAt),
      );
    }).get();
  }

  /// Adds [item] at the end of its checklist, or, with [keepSortOrder], at
  /// its own sort order (an editing sitting's rows, issue #4527).
  Future<domain.TripChecklistItem> createItem(
    domain.TripChecklistItem item, {
    bool keepSortOrder = false,
  }) async {
    try {
      final id = item.id.isEmpty ? _uuid.v4() : item.id;
      final now = DateTime.now().millisecondsSinceEpoch;
      final sortOrder = keepSortOrder
          ? item.sortOrder
          : await _nextSortOrder(item.checklistId);
      await _db
          .into(_db.tripChecklistItems)
          .insert(
            TripChecklistItemsCompanion(
              id: Value(id),
              checklistId: Value(item.checklistId),
              title: Value(item.title),
              equipmentId: Value(item.equipmentId),
              sectionId: Value(item.sectionId),
              notes: Value(item.notes),
              dueDate: Value(item.dueDate?.millisecondsSinceEpoch),
              dueOffsetDays: Value(item.dueOffsetDays),
              isDone: Value(item.equipmentId == null && item.isDone),
              completedAt: Value(
                item.equipmentId == null
                    ? item.completedAt?.millisecondsSinceEpoch
                    : null,
              ),
              sortOrder: Value(sortOrder),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );
      await _syncRepository.markRecordPending(
        entityType: 'tripChecklistItems',
        recordId: id,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
      final created = item.copyWith(
        id: id,
        sortOrder: sortOrder,
        createdAt: DateTime.fromMillisecondsSinceEpoch(now),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(now),
      );
      if (item.equipmentId == null) return created;
      // A gear item's tick is its gear's packing, not the caller's isDone:
      // answer the row as every read will.
      return (await _readItems(checklistId: item.checklistId)).firstWhere(
        (i) => i.id == id,
        orElse: () => created.copyWith(isDone: false, completedAt: null),
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to create checklist item',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<void> updateItem(domain.TripChecklistItem item) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await (_db.update(
        _db.tripChecklistItems,
      )..where((t) => t.id.equals(item.id))).write(
        TripChecklistItemsCompanion(
          title: Value(item.title),
          sectionId: Value(item.sectionId),
          notes: Value(item.notes),
          dueDate: Value(item.dueDate?.millisecondsSinceEpoch),
          dueOffsetDays: Value(item.dueOffsetDays),
          isDone: Value(item.equipmentId == null && item.isDone),
          completedAt: Value(
            item.equipmentId == null
                ? item.completedAt?.millisecondsSinceEpoch
                : null,
          ),
          sortOrder: Value(item.sortOrder),
          updatedAt: Value(now),
        ),
      );
      await _syncRepository.markRecordPending(
        entityType: 'tripChecklistItems',
        recordId: item.id,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to update checklist item ${item.id}',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<void> toggleDone(String id, {required bool isDone}) async {
    try {
      final items = _db.tripChecklistItems;
      final checklists = _db.tripChecklists;
      final trips = _db.trips;
      final row =
          await (_db.select(items).join([
                  innerJoin(
                    checklists,
                    checklists.id.equalsExp(items.checklistId),
                  ),
                  leftOuterJoin(
                    trips,
                    trips.id.equalsExp(checklists.tripId),
                    useColumns: false,
                  ),
                ])
                ..addColumns([trips.diverId])
                ..where(items.id.equals(id)))
              .getSingleOrNull();
      final equipmentId = row?.readTable(items).equipmentId;
      // The link is soft: equipment deleted since it was planned, or not
      // usable on this trip (gearFollowsPacking), leaves a plain item,
      // ticked below by is_done as every read shows it. So wishlist gear,
      // or gear the trip's diver cannot use, is never packed from here.
      final follows =
          equipmentId != null &&
          await (_db.selectOnly(_db.equipment)
                    ..addColumns([_db.equipment.id])
                    ..where(
                      _db.equipment.id.equals(equipmentId) &
                          gearFollowsPacking(
                            _db,
                            _db.equipment,
                            Variable<String>(row!.read(trips.diverId)),
                          ),
                    ))
                  .getSingleOrNull() !=
              null;
      if (follows) {
        final tripId = row.readTable(checklists).tripId;
        final packs = TripEquipmentRepository();
        if (isDone) {
          await packs.pack(tripId, [equipmentId]);
        } else {
          await packs.unpack(tripId, equipmentId);
        }
        return;
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      await (_db.update(
        _db.tripChecklistItems,
      )..where((t) => t.id.equals(id))).write(
        TripChecklistItemsCompanion(
          isDone: Value(isDone),
          completedAt: Value(isDone ? now : null),
          updatedAt: Value(now),
        ),
      );
      await _syncRepository.markRecordPending(
        entityType: 'tripChecklistItems',
        recordId: id,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to toggle checklist item $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<void> deleteItem(String id) async {
    try {
      await (_db.delete(
        _db.tripChecklistItems,
      )..where((t) => t.id.equals(id))).go();
      await _syncRepository.logDeletion(
        entityType: 'tripChecklistItems',
        recordId: id,
      );
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to delete checklist item $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Clears a checklist's items but keeps its sections (the "Clear
  /// checklist" overflow action: its confirmation copy promises only
  /// items are removed, and a diver who laid out empty sections in advance
  /// should not lose that structure by clearing the checklist before a new
  /// trip). Scoped to one checklist: a trip's other checklists are
  /// untouched.
  Future<void> clearItems(String checklistId) async {
    try {
      final existing = await getByChecklistId(checklistId);
      if (existing.isEmpty) return;
      await (_db.delete(
        _db.tripChecklistItems,
      )..where((t) => t.checklistId.equals(checklistId))).go();
      for (final item in existing) {
        await _syncRepository.logDeletion(
          entityType: 'tripChecklistItems',
          recordId: item.id,
        );
      }
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to clear checklist items for checklist $checklistId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Replaces a checklist's entire content with [templateId] (issue #3356):
  /// unlike [clearItems], this also drops the checklist's sections, since
  /// the point is to swap in a different template wholesale, not to clear
  /// items while keeping a manually-laid-out structure. The caller is
  /// responsible for confirming this destructive swap with the diver first.
  ///
  /// The reads, the deletes and [applyTemplate]'s own copy run inside one
  /// shared transaction. A template deleted concurrently makes applyTemplate
  /// throw its StateError, which unwinds the whole transaction, so the
  /// checklist stays exactly as it was rather than emptied with nothing to
  /// show for it. And a row written just before the delete is in the read,
  /// so it gets a tombstone and cannot survive on a peer.
  Future<({int added, int skipped})> replaceWithTemplate({
    required String templateId,
    required String checklistId,
    required Trip trip,
  }) async {
    try {
      final (result, itemIds, sectionIds) = await _db.transaction(() async {
        final items = await getByChecklistId(checklistId);
        final sections = await getSectionsForChecklist(checklistId);
        await (_db.delete(
          _db.tripChecklistItems,
        )..where((t) => t.checklistId.equals(checklistId))).go();
        await (_db.delete(
          _db.tripChecklistSections,
        )..where((s) => s.checklistId.equals(checklistId))).go();
        final applied = await applyTemplate(
          templateId: templateId,
          checklistId: checklistId,
          trip: trip,
        );
        return (
          applied,
          items.map((i) => i.id).toList(),
          sections.map((s) => s.id).toList(),
        );
      });

      // Reached only once the transaction above has committed, so these
      // tombstones never fire for a replace that rolled back.
      await _syncRepository.logDeletions(
        entityType: 'tripChecklistItems',
        recordIds: itemIds,
      );
      await _syncRepository.logDeletions(
        entityType: 'tripChecklistSections',
        recordIds: sectionIds,
      );
      SyncEventBus.notifyLocalChange();
      return result;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to replace checklist $checklistId with template $templateId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Copy-on-apply: copies template items into [checklistId], resolving due
  /// offsets against the trip start date. Items whose title and resolved
  /// section match an existing item of that checklist are skipped so
  /// re-apply is idempotent.
  ///
  /// The transaction only covers the reads and writes; sync bookkeeping
  /// (markRecordPending/notifyLocalChange) runs after it commits so a
  /// rolled-back transaction never leaves stray pending-sync markers.
  Future<({int added, int skipped})> applyTemplate({
    required String templateId,
    required String checklistId,
    required Trip trip,
  }) async {
    try {
      final templateRepository = ChecklistTemplateRepository();
      final now = DateTime.now().millisecondsSinceEpoch;
      final pendingIds = <String>[];
      final pendingSectionIds = <String>[];

      final result = await _db.transaction(() async {
        final template = await templateRepository.getTemplateById(templateId);
        if (template == null) {
          throw StateError('Checklist template $templateId no longer exists');
        }
        final templateItems = await templateRepository.getItemsForTemplate(
          templateId,
        );
        final templateSections = await templateRepository
            .getSectionsForTemplate(templateId);
        final rows = checklistRowsFromTemplate(
          templateItems: templateItems,
          templateSections: templateSections,
          checklistId: checklistId,
          tripStart: trip.startDate,
          existingItems: await getByChecklistId(checklistId),
          existingSections: await getSectionsForChecklist(checklistId),
          newId: _uuid.v4,
          now: DateTime.fromMillisecondsSinceEpoch(now),
        );
        for (final section in rows.sections) {
          await _sections.createSectionRow(
            checklistId,
            section.title,
            section.sortOrder,
            id: section.id,
          );
          pendingSectionIds.add(section.id);
        }
        for (final item in rows.items) {
          await _db
              .into(_db.tripChecklistItems)
              .insert(
                TripChecklistItemsCompanion(
                  id: Value(item.id),
                  checklistId: Value(checklistId),
                  title: Value(item.title),
                  sectionId: Value(item.sectionId),
                  notes: Value(item.notes),
                  dueDate: Value(item.dueDate?.millisecondsSinceEpoch),
                  dueOffsetDays: Value(item.dueOffsetDays),
                  isDone: const Value(false),
                  sortOrder: Value(item.sortOrder),
                  createdAt: Value(now),
                  updatedAt: Value(now),
                ),
              );
          pendingIds.add(item.id);
        }
        return (added: rows.added, skipped: rows.skipped);
      });

      // Sync bookkeeping for both the items and any section the loop above
      // created runs after the transaction commits, matching the existing
      // item-only comment above this method: a rolled-back transaction must
      // never leave a stray pending-sync marker.
      for (final id in pendingSectionIds) {
        await _syncRepository.markRecordPending(
          entityType: 'tripChecklistSections',
          recordId: id,
          localUpdatedAt: now,
        );
      }
      for (final id in pendingIds) {
        await _syncRepository.markRecordPending(
          entityType: 'tripChecklistItems',
          recordId: id,
          localUpdatedAt: now,
        );
      }
      if (pendingIds.isNotEmpty || pendingSectionIds.isNotEmpty) {
        SyncEventBus.notifyLocalChange();
      }
      return result;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to apply template $templateId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Reverse copy: snapshot one checklist as a reusable template.
  /// Absolute due dates convert back to offsets from the trip start date
  /// (only when the due date is on or before the start); dateless items
  /// stay dateless.
  ///
  /// With [rows], the checklist is taken as they have it rather than as
  /// stored: a trip page's sitting, whose changes wait for its Save (issue
  /// #4527).
  Future<domain.ChecklistTemplate> saveAsTemplate({
    required String checklistId,
    required DateTime? tripStartDate,
    required String name,
    String? diverId,
    ChecklistRows? rows,
  }) async {
    try {
      final templateRepository = ChecklistTemplateRepository();
      final items = rows?.items ?? await getByChecklistId(checklistId);
      final sections =
          rows?.sections ?? await getSectionsForChecklist(checklistId);
      final template = await templateRepository.createTemplate(
        domain.ChecklistTemplate(
          id: '',
          diverId: diverId,
          name: name,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      );
      // Bridge the checklist's sections to the new template's own sections
      // by title, resolving each distinct one once (find-or-create is
      // async, so this runs before the synchronous item-mapping pass
      // below).
      final newTemplateSectionIdByChecklistSectionId = <String, String?>{};
      for (final section in sections) {
        newTemplateSectionIdByChecklistSectionId[section.id] =
            await templateRepository.findOrCreateSectionId(
              template.id,
              section.title,
            );
      }
      final templateItems = items.map((item) {
        // An item keeps its own offset where no date says otherwise: its
        // trip has no dates (issue #5287), or it has no due date yet.
        int? offset = item.dueOffsetDays;
        final due = item.dueDate;
        if (due != null && tripStartDate != null) {
          // Date-only difference so results are stable across DST
          // transitions: two DateTimes at local midnight always differ by
          // a whole number of calendar days.
          final startDay = DateTime(
            tripStartDate.year,
            tripStartDate.month,
            tripStartDate.day,
          );
          final dueDay = DateTime(due.year, due.month, due.day);
          final days = startDay.difference(dueDay).inDays;
          offset = days >= 0 ? days : null;
        }
        return domain.ChecklistTemplateItem(
          id: '',
          templateId: template.id,
          title: item.title,
          sectionId: item.sectionId == null
              ? null
              : newTemplateSectionIdByChecklistSectionId[item.sectionId],
          notes: item.notes,
          dueOffsetDays: offset,
          sortOrder: item.sortOrder,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );
      }).toList();
      await templateRepository.saveItems(template.id, templateItems);
      return template;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to save checklist $checklistId as template',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Done/total for several trips in one query, keyed by trip id and summed
  /// across every checklist of that trip (issue #3356: a trip's home-screen
  /// badge shows its combined progress rather than favouring one of several
  /// checklists).
  ///
  /// A trip with no items at all is absent from the result rather than
  /// present with zeroes: GROUP BY only yields rows that exist. Callers
  /// ranking trips read that absence as "nothing to show for this one".
  ///
  /// Batched deliberately. The caller (home screen) needs to look past a trip
  /// whose list is empty, and doing that one trip at a time would
  /// fan a per-trip query -- and, through the provider family, a per-trip
  /// table subscription -- out of a widget that rebuilds on every dashboard
  /// paint. Mirrors PreDiveSessionRepository.getItemsForSessions.
  ///
  /// [viewerId] as in [getAllItemsForTrip], so the counts agree with the
  /// rows that diver reads.
  Future<Map<String, ({int done, int total})>> getProgressForTrips(
    List<String> tripIds, {
    String? viewerId,
  }) async {
    if (tripIds.isEmpty) return {};
    try {
      // Only the placeholder count is interpolated; every id is bound.
      final placeholders = List.filled(tripIds.length, '?').join(', ');
      final viewer = viewerId == null ? '' : 'AND $gearUsableByViewerSql ';
      final rows = await _db
          .customSelect(
            'SELECT c.trip_id AS trip_id, COUNT(*) AS total, '
            // A gear item whose equipment is gone or unusable counts by
            // is_done, as _readItems reads it.
            'SUM(CASE WHEN e.id IS NULL THEN i.is_done '
            'WHEN p.id IS NOT NULL THEN 1 ELSE 0 END) AS done '
            'FROM trip_checklist_items i '
            'JOIN trip_checklists c ON c.id = i.checklist_id '
            'LEFT JOIN trips t ON t.id = c.trip_id '
            'LEFT JOIN equipment e ON e.id = i.equipment_id '
            'AND $gearFollowsPackingSql '
            '$viewer'
            'LEFT JOIN trip_equipment p '
            'ON p.trip_id = c.trip_id AND p.equipment_id = i.equipment_id '
            'WHERE c.trip_id IN ($placeholders) '
            'GROUP BY c.trip_id',
            variables: [
              if (viewerId != null)
                for (var n = 0; n < 3; n++) Variable.withString(viewerId),
              for (final id in tripIds) Variable.withString(id),
            ],
            readsFrom: {
              _db.tripChecklistItems,
              _db.tripChecklists,
              _db.tripEquipment,
              _db.equipment,
              _db.equipmentShares,
              _db.trips,
            },
          )
          .get();
      return {
        for (final row in rows)
          row.read<String>('trip_id'): (
            done: row.read<int?>('done') ?? 0,
            total: row.read<int>('total'),
          ),
      };
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get checklist progress in bulk',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<int> _nextSortOrder(String checklistId) async {
    final row = await _db
        .customSelect(
          'SELECT COALESCE(MAX(sort_order), -1) + 1 AS next '
          'FROM trip_checklist_items WHERE checklist_id = ?',
          variables: [Variable.withString(checklistId)],
        )
        .getSingle();
    return row.read<int>('next');
  }

  domain.TripChecklistItem _mapRow(TripChecklistItem row) =>
      domain.TripChecklistItem(
        id: row.id,
        checklistId: row.checklistId,
        title: row.title,
        equipmentId: row.equipmentId,
        sectionId: row.sectionId,
        notes: row.notes,
        dueDate: row.dueDate == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(row.dueDate!),
        dueOffsetDays: row.dueOffsetDays,
        isDone: row.isDone,
        completedAt: row.completedAt == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(row.completedAt!),
        sortOrder: row.sortOrder,
        createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt),
      );
}
