import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_log/presentation/utils/dive_type_autofill.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/site_types/domain/entities/site_type_dive_type_link.dart';
import 'package:submersion/features/site_types/domain/entities/site_type_entity.dart';

/// Which dive types each site type adds, as the diver edited it (issue
/// #2026). Only the differences from the name match are stored (see
/// [SiteTypeDiveTypeLink]), so a diver who never edits the mapping has no
/// rows and the name match alone applies.
class SiteTypeDiveTypeRepository {
  AppDatabase get _db => DatabaseService.instance.database;
  final SyncRepository _syncRepository = SyncRepository();
  final _uuid = const Uuid();
  final _log = LoggerService.forClass(SiteTypeDiveTypeRepository);

  Stream<void> watchChanges() =>
      _db.tableUpdates(TableUpdateQuery.onTable(_db.siteTypeDiveTypes));

  /// [diverId]'s mapping rows; none without a diver.
  Future<List<SiteTypeDiveTypeLink>> getLinks(String? diverId) async {
    if (diverId == null) return const [];
    final rows = await (_db.select(
      _db.siteTypeDiveTypes,
    )..where((t) => t.diverId.equals(diverId))).get();
    return rows.map(_toEntity).toList();
  }

  /// Makes [siteType] add exactly [selectedDiveTypeIds] of [diveTypes] for
  /// [diverId]. A pair the diver never changed from the name match has no
  /// row; a changed pair gets one saying which way it goes. A row once
  /// written is updated, never deleted, even back to agreeing with the name
  /// match: sync settles two devices' copies of a pair by its natural key
  /// and clock, which a tombstone of one device's id could not reach.
  Future<void> setMapping({
    required String diverId,
    required SiteTypeEntity siteType,
    required List<DiveTypeEntity> diveTypes,
    required Set<String> selectedDiveTypeIds,
  }) async {
    try {
      final matched = diveTypeIdsForSiteTypes(
        siteTypes: [siteType],
        diveTypes: diveTypes,
      ).toSet();
      final now = DateTime.now().millisecondsSinceEpoch;
      var changed = false;
      await _db.transaction(() async {
        // Read inside the write's transaction, so a sync apply landing in
        // between cannot add a row for a pair this would insert again.
        final existing = {
          for (final row
              in await (_db.select(_db.siteTypeDiveTypes)..where(
                    (t) =>
                        t.diverId.equals(diverId) &
                        t.siteTypeId.equals(siteType.id),
                  ))
                  .get())
            row.diveTypeId: row,
        };
        for (final type in diveTypes) {
          final wanted = selectedDiveTypeIds.contains(type.id);
          final row = existing[type.id];
          if (row == null && wanted == matched.contains(type.id)) continue;
          if (row != null && row.linked == wanted) continue;
          final id = row?.id ?? _uuid.v4();
          await _db
              .into(_db.siteTypeDiveTypes)
              .insertOnConflictUpdate(
                SiteTypeDiveTypesCompanion(
                  id: Value(id),
                  diverId: Value(diverId),
                  siteTypeId: Value(siteType.id),
                  diveTypeId: Value(type.id),
                  linked: Value(wanted),
                  createdAt: Value(row?.createdAt ?? now),
                  updatedAt: Value(now),
                ),
              );
          await _syncRepository.markRecordPending(
            entityType: 'siteTypeDiveTypes',
            recordId: id,
            localUpdatedAt: now,
          );
          changed = true;
        }
      });
      if (changed) SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to set the dive types of site type ${siteType.id}',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Restores [diverId]'s mapping rows from an import (issue #2026), by the
  /// (site type, dive type) key: an existing row takes the imported choice,
  /// a missing one is created. Rows the import does not name are kept. A
  /// pair naming a type this database does not have (a custom type the
  /// import left out) is skipped: it could never apply.
  Future<void> importLinks(
    String diverId,
    List<({String siteTypeId, String diveTypeId, bool linked})> imported,
  ) async {
    if (imported.isEmpty) return;
    final siteTypeIds = {
      for (final r in await _db.select(_db.siteTypes).get()) r.id,
    };
    final diveTypeIds = {
      for (final r in await _db.select(_db.diveTypes).get()) r.id,
    };
    final links = [
      for (final link in imported)
        if (siteTypeIds.contains(link.siteTypeId) &&
            diveTypeIds.contains(link.diveTypeId))
          link,
    ];
    if (links.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    var changed = false;
    await _db.transaction(() async {
      // Read inside the transaction, as [setMapping] does.
      final existing = {
        for (final row in await (_db.select(
          _db.siteTypeDiveTypes,
        )..where((t) => t.diverId.equals(diverId))).get())
          (row.siteTypeId, row.diveTypeId): row,
      };
      for (final link in links) {
        final row = existing[(link.siteTypeId, link.diveTypeId)];
        if (row != null && row.linked == link.linked) continue;
        final id = row?.id ?? _uuid.v4();
        await _db
            .into(_db.siteTypeDiveTypes)
            .insertOnConflictUpdate(
              SiteTypeDiveTypesCompanion(
                id: Value(id),
                diverId: Value(diverId),
                siteTypeId: Value(link.siteTypeId),
                diveTypeId: Value(link.diveTypeId),
                linked: Value(link.linked),
                createdAt: Value(row?.createdAt ?? now),
                updatedAt: Value(now),
              ),
            );
        await _syncRepository.markRecordPending(
          entityType: 'siteTypeDiveTypes',
          recordId: id,
          localUpdatedAt: now,
        );
        changed = true;
      }
    });
    if (changed) SyncEventBus.notifyLocalChange();
  }

  static SiteTypeDiveTypeLink _toEntity(SiteTypeDiveTypeRow row) =>
      SiteTypeDiveTypeLink(
        id: row.id,
        diverId: row.diverId,
        siteTypeId: row.siteTypeId,
        diveTypeId: row.diveTypeId,
        linked: row.linked,
        createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt),
      );
}

/// Deletes and tombstones every mapping row naming one of [siteTypeIds] or
/// [diveTypeIds]. Neither id has a foreign key, so a deleted type would
/// otherwise leave its rows behind. Runs inside the caller's transaction.
Future<void> deleteMappingRowsFor(
  AppDatabase db,
  SyncRepository syncRepository, {
  Iterable<String> siteTypeIds = const [],
  Iterable<String> diveTypeIds = const [],
}) async {
  final sites = siteTypeIds.toList();
  final dives = diveTypeIds.toList();
  if (sites.isEmpty && dives.isEmpty) return;
  final rows = await (db.select(
    db.siteTypeDiveTypes,
  )..where((t) => t.siteTypeId.isIn(sites) | t.diveTypeId.isIn(dives))).get();
  for (final row in rows) {
    await (db.delete(
      db.siteTypeDiveTypes,
    )..where((t) => t.id.equals(row.id))).go();
    await syncRepository.logDeletion(
      entityType: 'siteTypeDiveTypes',
      recordId: row.id,
    );
  }
}
