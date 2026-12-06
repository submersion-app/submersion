import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/geography/country_code_save.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/shared_library/library_edit_stamper.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_sites/data/mappers/dive_site_row_mapper.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_classification_repository.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_bulk_edit_request.dart';
import 'package:submersion/features/dive_sites/domain/entry_method_list.dart';

/// Writes a bulk edit of sites (issue #1973) in one transaction and undoes
/// it.
///
/// Only the columns the request carries are written, and a site they would
/// not change is left alone, unwritten and not marked pending. Tags and
/// types go through the classification repository's many-site writers,
/// which mark only the junction rows (#1769). A library site is stamped
/// after the transaction commits, since the stamp goes to the shared
/// library store, which a rollback would not undo.
class BulkSiteEditService {
  BulkSiteEditService({
    LibraryEditStamper? stamper,
    SiteClassificationRepository? classification,
  }) : _stamper = stamper ?? LibraryEditStamper(),
       _classification = classification ?? SiteClassificationRepository();

  final LibraryEditStamper _stamper;
  final SiteClassificationRepository _classification;
  final SyncRepository _sync = SyncRepository();

  AppDatabase get _db => DatabaseService.instance.database;

  /// Ids per `IN (...)` read, well under SQLite's bound-variable limit.
  static const _chunk = 500;

  /// The library field names [LibraryEditStamper.stamp] records for the
  /// two junctions.
  static const _tagsField = 'tags';
  static const _typesField = 'siteTypes';

  /// [siteIds] split into those the profile [actingDiverId] may edit and
  /// the library sites it may not, each in the given order. The answer is a
  /// library's, so it is asked once per library.
  Future<({List<String> editable, List<String> skipped})> partitionEditable(
    List<String> siteIds, {
    String? actingDiverId,
  }) async {
    final rows = await _rows(siteIds);
    final byLibrary = <String, bool>{};
    final editable = <String>[];
    final skipped = <String>[];
    for (final id in siteIds) {
      final library = rows[id]?.sharedLibraryId;
      final may = library == null
          ? true
          : byLibrary[library] ??= await _stamper.mayEdit(
              id,
              actingDiverId: actingDiverId,
            );
      (may ? editable : skipped).add(id);
    }
    return (editable: editable, skipped: skipped);
  }

  /// Applies [req] and returns what [undo] needs to reverse it.
  Future<SiteBulkEditSnapshot> apply(
    SiteBulkEditRequest req, {
    String? actingDiverId,
  }) => ChangeLogScope.bulk(
    DatabaseService.instance.databaseOrNull,
    label: ChangeLogLabels.bulkEdit,
    body: () => _apply(req, actingDiverId),
  );

  Future<SiteBulkEditSnapshot> _apply(
    SiteBulkEditRequest req,
    String? actingDiverId,
  ) async {
    final ids = req.siteIds;
    if (ids.isEmpty || req.isEmpty) return SiteBulkEditSnapshot.empty;
    final prior = await _rows(ids);
    final priorTags = req.tags.isEmpty
        ? const <String, List<String>>{}
        : await _classification.getTagIdsBySite(ids);
    final priorTypes = req.types.isEmpty
        ? const <String, List<String>>{}
        : await _classification.getTypeIdsBySite(ids);

    final written = <String>{};
    await _db.transaction(() async {
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final id in ids) {
        final row = prior[id];
        if (row == null) continue;
        final patch = _patchFor(row, req);
        written.addAll(patch.toColumns(false).keys);
        await _writeIfChanged(row, patch, now);
      }
      await _applyDelta(
        ids,
        priorTags,
        req.tags.addIds,
        req.tags.removeIds,
        add: _classification.addTagsToSites,
        remove: _classification.removeTagsFromSites,
      );
      await _applyDelta(
        ids,
        priorTypes,
        req.types.addIds,
        req.types.removeIds,
        add: _classification.addTypesToSites,
        remove: _classification.removeTypesFromSites,
      );
    });

    final snapshot = SiteBulkEditSnapshot(
      priorRows: prior,
      writtenColumns: written,
      priorTagIds: priorTags,
      priorTypeIds: priorTypes,
      touchedTagIds: [...req.tags.addIds, ...req.tags.removeIds],
      touchedTypeIds: [...req.types.addIds, ...req.types.removeIds],
      librarySiteIds: [
        for (final id in ids)
          if (prior[id]?.sharedLibraryId != null) id,
      ],
    );
    await _stampLibrarySites(snapshot, actingDiverId);
    SyncEventBus.notifyLocalChange();
    return snapshot;
  }

  /// Reverses an [apply]: the columns it wrote go back to each site's own
  /// prior value, and the tags and types it touched to each site's prior
  /// links. Columns it did not write keep whatever they hold now.
  Future<void> undo(SiteBulkEditSnapshot snapshot, {String? actingDiverId}) =>
      ChangeLogScope.bulk(
        DatabaseService.instance.databaseOrNull,
        label: ChangeLogLabels.bulkEdit,
        body: () => _undo(snapshot, actingDiverId),
      );

  Future<void> _undo(SiteBulkEditSnapshot s, String? actingDiverId) async {
    final ids = s.priorRows.keys.toList();
    if (ids.isEmpty) return;
    final current = await _rows(ids);
    await _db.transaction(() async {
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final id in ids) {
        final row = current[id];
        if (row == null) continue;
        await _writeIfChanged(
          row,
          _restoreFor(s.priorRows[id]!, s.writtenColumns),
          now,
        );
      }
      await _restoreLinks(
        ids,
        s.priorTagIds,
        s.touchedTagIds,
        await _classification.getTagIdsBySite(ids),
        add: _classification.addTagsToSites,
        remove: _classification.removeTagsFromSites,
      );
      await _restoreLinks(
        ids,
        s.priorTypeIds,
        s.touchedTypeIds,
        await _classification.getTypeIdsBySite(ids),
        add: _classification.addTypesToSites,
        remove: _classification.removeTypesFromSites,
      );
    });
    await _stampLibrarySites(s, actingDiverId);
    SyncEventBus.notifyLocalChange();
  }

  /// The columns [req] writes on [row]: its scalars, the code read from a
  /// changed country, and the methods worked out from the site's own lists.
  DiveSitesCompanion _patchFor(DiveSite row, SiteBulkEditRequest req) {
    var patch = req.scalars;
    if (req.countryChanged) {
      patch = patch.copyWith(
        countryCode: Value(
          countryCodeOnSave(
            country: patch.country.present ? patch.country.value : row.country,
            known: (country: row.country, code: row.countryCode),
          ),
        ),
      );
    }
    if (req.entryMethods case final op?) {
      patch = patch.copyWith(
        entryMethod: Value(
          encodeEntryMethods(op.applyTo(decodeEntryMethods(row.entryMethod))),
        ),
      );
    }
    if (req.exitMethods case final op?) {
      patch = patch.copyWith(
        exitMethod: Value(
          encodeEntryMethods(op.applyTo(decodeEntryMethods(row.exitMethod))),
        ),
      );
    }
    return patch;
  }

  /// [prior]'s values for [columns] (Drift names), every other column
  /// absent: what undo writes back.
  static DiveSitesCompanion _restoreFor(DiveSite prior, Set<String> columns) {
    Value<T> pick<T>(String column, T value) =>
        columns.contains(column) ? Value(value) : const Value.absent();
    return DiveSitesCompanion(
      country: pick('country', prior.country),
      countryCode: pick('country_code', prior.countryCode),
      region: pick('region', prior.region),
      city: pick('city', prior.city),
      island: pick('island', prior.island),
      bodyOfWater: pick('body_of_water', prior.bodyOfWater),
      waterType: pick('water_type', prior.waterType),
      difficulty: pick('difficulty', prior.difficulty),
      entryMethod: pick('entry_method', prior.entryMethod),
      exitMethod: pick('exit_method', prior.exitMethod),
    );
  }

  /// Writes [patch] over [row] with a fresh `updated_at` and marks it
  /// pending, unless it would change no stored column.
  Future<void> _writeIfChanged(
    DiveSite row,
    DiveSitesCompanion patch,
    int now,
  ) async {
    if (patch.toColumns(false).isEmpty) return;
    if (row.copyWithCompanion(patch) == row) return;
    await (_db.update(_db.diveSites)..where((t) => t.id.equals(row.id))).write(
      patch.copyWith(updatedAt: Value(now)),
    );
    await _sync.markRecordPending(
      entityType: 'diveSites',
      recordId: row.id,
      localUpdatedAt: now,
    );
  }

  /// Adds [addIds] to each site that lacks one and removes [removeIds] from
  /// each site that has one, as [prior] says the sites stand.
  Future<void> _applyDelta(
    List<String> ids,
    Map<String, List<String>> prior,
    List<String> addIds,
    List<String> removeIds, {
    required Future<void> Function(Map<String, List<String>>) add,
    required Future<void> Function(List<String>, List<String>) remove,
  }) async {
    if (addIds.isNotEmpty) {
      final missing = <String, List<String>>{
        for (final id in ids)
          if ([
                for (final a in addIds)
                  if (!(prior[id] ?? const []).contains(a)) a,
              ]
              case final m when m.isNotEmpty)
            id: m,
      };
      if (missing.isNotEmpty) await add(missing);
    }
    if (removeIds.isNotEmpty) await remove(ids, removeIds);
  }

  /// Puts each site's links among [touched] back to [prior], from how they
  /// stand [now].
  Future<void> _restoreLinks(
    List<String> ids,
    Map<String, List<String>> prior,
    List<String> touched,
    Map<String, List<String>> now, {
    required Future<void> Function(Map<String, List<String>>) add,
    required Future<void> Function(List<String>, List<String>) remove,
  }) async {
    if (touched.isEmpty) return;
    final missing = <String, List<String>>{};
    for (final id in ids) {
      final had = prior[id] ?? const <String>[];
      final has = now[id] ?? const <String>[];
      final back = [
        for (final t in touched)
          if (had.contains(t) && !has.contains(t)) t,
      ];
      if (back.isNotEmpty) missing[id] = back;
      final gone = [
        for (final t in touched)
          if (!had.contains(t) && has.contains(t)) t,
      ];
      if (gone.isNotEmpty) await remove([id], gone);
    }
    if (missing.isNotEmpty) await add(missing);
  }

  /// Stamps each library site the edit wrote: the scalar fields that differ
  /// from before, and the junctions when their links were touched.
  Future<void> _stampLibrarySites(
    SiteBulkEditSnapshot s,
    String? actingDiverId,
  ) async {
    if (s.librarySiteIds.isEmpty) return;
    final now = await _rows(s.librarySiteIds);
    for (final id in s.librarySiteIds) {
      final before = s.priorRows[id];
      final after = now[id];
      if (before == null || after == null) continue;
      final fields = {
        ...LibraryEditStamper.changedFields(
          mapDiveSiteRow(before),
          mapDiveSiteRow(after),
        ),
        if (s.touchedTagIds.isNotEmpty) _tagsField,
        if (s.touchedTypeIds.isNotEmpty) _typesField,
      };
      await _stamper.stamp(id, fields, actingDiverId: actingDiverId);
    }
  }

  /// The rows of [ids], by id, read in chunks.
  Future<Map<String, DiveSite>> _rows(List<String> ids) async {
    final out = <String, DiveSite>{};
    for (var i = 0; i < ids.length; i += _chunk) {
      final part = ids.sublist(i, (i + _chunk).clamp(0, ids.length));
      for (final r in await (_db.select(
        _db.diveSites,
      )..where((t) => t.id.isIn(part))).get()) {
        out[r.id] = r;
      }
    }
    return out;
  }
}

final bulkSiteEditServiceProvider = Provider<BulkSiteEditService>(
  (ref) => BulkSiteEditService(),
);
