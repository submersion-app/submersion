import 'package:collection/collection.dart';
import 'package:drift/drift.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/geography/country_code_save.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/shared_library/library_edit_stamper.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_log/data/services/derived_metrics_scheduler.dart';
import 'package:submersion/features/dive_sites/data/mappers/dive_site_row_mapper.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_classification_repository.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_bulk_edit_request.dart';
import 'package:submersion/features/dive_sites/domain/entry_method_list.dart';

typedef _LinkReader =
    Future<Map<String, List<String>>> Function(List<String> siteIds);
typedef _LinkAdder = Future<void> Function(Map<String, List<String>> missing);
typedef _LinkRemover =
    Future<void> Function(List<String> siteIds, List<String> linkedIds);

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
  static final _log = LoggerService.forClass(BulkSiteEditService);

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
      // A site deleted since it was selected is neither edited nor counted.
      final row = rows[id];
      if (row == null) continue;
      final library = row.sharedLibraryId;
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

  /// Applies [req] and returns what [undo] needs to reverse it. Sites the
  /// profile may no longer edit are checked again here and left out.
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
    if (req.isEmpty) return SiteBulkEditSnapshot.empty;
    final ids = (await partitionEditable(
      req.siteIds,
      actingDiverId: actingDiverId,
    )).editable;
    if (ids.isEmpty) return SiteBulkEditSnapshot.empty;
    final prior = await _rows(ids);
    final priorTags = req.tags.isEmpty
        ? const <String, List<String>>{}
        : await _chunked(ids, _classification.getTagIdsBySite);
    final priorTypes = req.types.isEmpty
        ? const <String, List<String>>{}
        : await _chunked(ids, _classification.getTypeIdsBySite);

    final patches = <String, DiveSitesCompanion>{};
    for (final id in ids) {
      final row = prior[id];
      if (row == null) continue;
      final patch = _patchFor(row, req);
      if (_changes(row, patch)) patches[id] = patch;
    }
    final tagPlan = _linkPlan(ids, priorTags, req.tags.addIds, {
      ...req.tags.removeIds,
    });
    final typePlan = _linkPlan(ids, priorTypes, req.types.addIds, {
      ...req.types.removeIds,
    });

    await _db.transaction(() async {
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final e in patches.entries) {
        await _write(e.key, e.value, now);
      }
      await _runPlan(
        tagPlan,
        _classification.addTagsToSites,
        _classification.removeTagsFromSites,
      );
      await _runPlan(
        typePlan,
        _classification.addTypesToSites,
        _classification.removeTypesFromSites,
      );
    });

    final snapshot = SiteBulkEditSnapshot(
      priorRows: {for (final id in patches.keys) id: prior[id]!},
      changedColumns: {
        for (final e in patches.entries)
          e.key: _changedColumns(prior[e.key]!, e.value),
      },
      writtenSiteIds: patches.keys.toSet(),
      tagChangedSiteIds: tagPlan.changed,
      typeChangedSiteIds: typePlan.changed,
      priorTagIds: priorTags,
      priorTypeIds: priorTypes,
      touchedTagIds: [...req.tags.addIds, ...req.tags.removeIds],
      touchedTypeIds: [...req.types.addIds, ...req.types.removeIds],
      librarySiteIds: {
        for (final id in ids)
          if (prior[id]?.sharedLibraryId != null) id,
      },
    );
    await _stampBestEffort(
      snapshot.librarySiteIds,
      before: prior,
      written: snapshot.writtenSiteIds,
      tagsChanged: tagPlan.changed,
      typesChanged: typePlan.changed,
      actingDiverId: actingDiverId,
    );
    _sweepIfWaterChanged(snapshot.changedColumns.values);
    SyncEventBus.notifyLocalChange();
    return snapshot;
  }

  /// Reverses an [apply]: the columns it wrote go back to each written
  /// site's own prior value, and the tags and types it touched to each
  /// site's prior links. Columns it did not write, and sites it did not
  /// change, keep whatever they hold now. A site or tag deleted since is
  /// passed over.
  Future<void> undo(SiteBulkEditSnapshot snapshot, {String? actingDiverId}) =>
      ChangeLogScope.bulk(
        DatabaseService.instance.databaseOrNull,
        label: ChangeLogLabels.bulkEdit,
        body: () => _undo(snapshot, actingDiverId),
      );

  Future<void> _undo(SiteBulkEditSnapshot s, String? actingDiverId) async {
    final touched = {
      ...s.writtenSiteIds,
      ...s.tagChangedSiteIds,
      ...s.typeChangedSiteIds,
    }.toList();
    if (touched.isEmpty) return;
    // As apply does: a library site the profile may no longer edit keeps
    // what it holds, rather than diverge from its library.
    final editable = (await partitionEditable(
      touched,
      actingDiverId: actingDiverId,
    )).editable;
    final before = await _rows(editable);
    final live = before.keys.toList();
    final liveTags = await _existing(_db.tags, s.touchedTagIds);
    final liveTypes = await _existing(_db.siteTypes, s.touchedTypeIds);
    final tagPlan = _restorePlan(
      [
        for (final id in live)
          if (s.tagChangedSiteIds.contains(id)) id,
      ],
      s.priorTagIds,
      liveTags,
      liveTags.isEmpty
          ? const {}
          : await _chunked(live, _classification.getTagIdsBySite),
    );
    final typePlan = _restorePlan(
      [
        for (final id in live)
          if (s.typeChangedSiteIds.contains(id)) id,
      ],
      s.priorTypeIds,
      liveTypes,
      liveTypes.isEmpty
          ? const {}
          : await _chunked(live, _classification.getTypeIdsBySite),
    );

    final written = <String>{};
    final restored = <Set<String>>[];
    await _db.transaction(() async {
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final id in s.writtenSiteIds) {
        final row = before[id];
        final prior = s.priorRows[id];
        if (row == null || prior == null) continue;
        final patch = _restoreFor(prior, s.changedColumns[id] ?? const {});
        if (!_changes(row, patch)) continue;
        await _write(id, patch, now);
        written.add(id);
        restored.add(_changedColumns(row, patch));
      }
      await _runPlan(
        tagPlan,
        _classification.addTagsToSites,
        _classification.removeTagsFromSites,
      );
      await _runPlan(
        typePlan,
        _classification.addTypesToSites,
        _classification.removeTypesFromSites,
      );
    });
    await _stampBestEffort(
      {
        for (final id in live)
          if (before[id]!.sharedLibraryId != null) id,
      },
      before: before,
      written: written,
      tagsChanged: tagPlan.changed,
      typesChanged: typePlan.changed,
      actingDiverId: actingDiverId,
    );
    _sweepIfWaterChanged(restored);
    SyncEventBus.notifyLocalChange();
  }

  /// A dive with no water type of its own reads its site's for its SAC
  /// metrics, so a changed site water type makes those stale, as the site
  /// repository's own write treats it.
  static void _sweepIfWaterChanged(Iterable<Set<String>> changedColumns) {
    if (changedColumns.any((c) => c.contains('water_type'))) {
      DerivedMetricsScheduler.instance.scheduleStaleSweep();
    }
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
      if (_mergedMethods(row.entryMethod, op) case (true, final value)) {
        patch = patch.copyWith(entryMethod: Value(value));
      }
    }
    if (req.exitMethods case final op?) {
      if (_exitAfter(row, patch, op) case (true, final value)) {
        patch = patch.copyWith(exitMethod: Value(value));
      }
    }
    return patch;
  }

  /// The exit column after [op], and whether it changes. No exits means
  /// "the same as entry" (`exitDiffersFromEntry`), so such a site's exits
  /// start from its entry, and exits that end up equal to the entry (after
  /// [patch]'s own entry change, if any) are stored as none, mirroring it
  /// again.
  static (bool, String?) _exitAfter(
    DiveSite row,
    DiveSitesCompanion patch,
    SiteMethodsOp op,
  ) {
    // Mirroring is judged on the stored text: a column holding only names
    // this build does not know is a newer peer's exits, not "same as entry".
    final mirrors = (row.exitMethod ?? '').trim().isEmpty;
    final base = mirrors ? row.entryMethod : row.exitMethod;
    final (changed, merged) = _mergedMethods(base, op);
    // Nothing for the exits to change: a mirroring site keeps mirroring,
    // whatever its entry becomes.
    if (!changed && mirrors) return (false, null);
    final entry = patch.entryMethod.present
        ? patch.entryMethod.value
        : row.entryMethod;
    final value = changed ? merged : base;
    final stored =
        !_hasUnknownNames(value) &&
            !exitDiffersFromEntry(
              decodeEntryMethods(entry),
              decodeEntryMethods(value),
            )
        ? null
        : value;
    return (stored != row.exitMethod, stored);
  }

  /// [stored] after [op], and whether that changes the methods at all. Names
  /// this build does not know (from a newer peer) are kept after the known
  /// ones, so an edit here never drops them.
  static (bool, String?) _mergedMethods(String? stored, SiteMethodsOp op) {
    final known = decodeEntryMethods(stored);
    final next = canonicalEntryMethods(op.applyTo(known));
    if (const ListEquality<Object>().equals(next, known)) return (false, null);
    final names = EntryMethod.values.map((m) => m.name).toSet();
    final unknown = [
      for (final t in (stored ?? '').split(','))
        if (t.trim().isNotEmpty && !names.contains(t.trim())) t.trim(),
    ];
    final encoded = [?encodeEntryMethods(next), ...unknown];
    return (true, encoded.isEmpty ? null : encoded.join(','));
  }

  /// Whether [stored] names a method this build does not know.
  static bool _hasUnknownNames(String? stored) {
    final names = EntryMethod.values.map((m) => m.name).toSet();
    return (stored ?? '')
        .split(',')
        .any((t) => t.trim().isNotEmpty && !names.contains(t.trim()));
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

  /// The columns of [patch] whose value differs from [row]'s.
  static Set<String> _changedColumns(DiveSite row, DiveSitesCompanion patch) {
    final stored = row.toColumns(false);
    return {
      for (final e in patch.toColumns(false).entries)
        if (_valueOf(stored[e.key]) != _valueOf(e.value)) e.key,
    };
  }

  static Object? _valueOf(Expression<Object>? e) => switch (e) {
    Variable(:final value) => value,
    Constant(:final value) => value,
    _ => null,
  };

  /// Whether [patch] would change any stored column of [row].
  static bool _changes(DiveSite row, DiveSitesCompanion patch) =>
      patch.toColumns(false).isNotEmpty && row.copyWithCompanion(patch) != row;

  /// Writes [patch] to [siteId] with a fresh `updated_at`, marked pending.
  Future<void> _write(String siteId, DiveSitesCompanion patch, int now) async {
    await (_db.update(_db.diveSites)..where((t) => t.id.equals(siteId))).write(
      patch.copyWith(updatedAt: Value(now)),
    );
    await _sync.markRecordPending(
      entityType: 'diveSites',
      recordId: siteId,
      localUpdatedAt: now,
    );
  }

  /// The links to add per site and the sites to take each removed id off,
  /// from how [prior] says the sites stand.
  static _LinkPlan _linkPlan(
    List<String> ids,
    Map<String, List<String>> prior,
    List<String> addIds,
    Set<String> removeIds,
  ) {
    final add = <String, List<String>>{};
    final remove = <String, List<String>>{};
    for (final id in ids) {
      final has = prior[id] ?? const <String>[];
      final missing = [
        for (final a in addIds)
          if (!has.contains(a)) a,
      ];
      if (missing.isNotEmpty) add[id] = missing;
      for (final r in removeIds) {
        if (has.contains(r)) (remove[r] ??= []).add(id);
      }
    }
    return _LinkPlan(add, remove);
  }

  /// The plan that puts each of [ids]' links among [touched] back to
  /// [prior], from how they stand [now].
  static _LinkPlan _restorePlan(
    List<String> ids,
    Map<String, List<String>> prior,
    Set<String> touched,
    Map<String, List<String>> now,
  ) {
    final add = <String, List<String>>{};
    final remove = <String, List<String>>{};
    for (final id in ids) {
      final had = prior[id] ?? const <String>[];
      final has = now[id] ?? const <String>[];
      final back = [
        for (final t in touched)
          if (had.contains(t) && !has.contains(t)) t,
      ];
      if (back.isNotEmpty) add[id] = back;
      for (final t in touched) {
        if (!had.contains(t) && has.contains(t)) (remove[t] ??= []).add(id);
      }
    }
    return _LinkPlan(add, remove);
  }

  /// Runs [plan]: one insert pass, then one removal pass per linked id.
  static Future<void> _runPlan(
    _LinkPlan plan,
    _LinkAdder add,
    _LinkRemover remove,
  ) async {
    if (plan.add.isNotEmpty) await add(plan.add);
    for (final e in plan.remove.entries) {
      await remove(e.value, [e.key]);
    }
  }

  /// [_stamp], after a committed write: a library store that cannot be
  /// written must not make the edit read as failed, or skip the change
  /// notice, as the site editor's save treats it.
  Future<void> _stampBestEffort(
    Set<String> librarySiteIds, {
    required Map<String, DiveSite> before,
    required Set<String> written,
    required Set<String> tagsChanged,
    required Set<String> typesChanged,
    String? actingDiverId,
  }) async {
    try {
      await _stamp(
        librarySiteIds,
        before: before,
        written: written,
        tagsChanged: tagsChanged,
        typesChanged: typesChanged,
        actingDiverId: actingDiverId,
      );
    } catch (error, stackTrace) {
      _log.error(
        'Library stamp after a bulk site edit failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Stamps each of [librarySiteIds] that changed: the scalar fields that
  /// differ between [before] and the row now, and a junction whose links
  /// changed.
  Future<void> _stamp(
    Set<String> librarySiteIds, {
    required Map<String, DiveSite> before,
    required Set<String> written,
    required Set<String> tagsChanged,
    required Set<String> typesChanged,
    String? actingDiverId,
  }) async {
    if (librarySiteIds.isEmpty) return;
    final after = await _rows(librarySiteIds.toList());
    for (final id in librarySiteIds) {
      final was = before[id];
      final now = after[id];
      if (was == null || now == null) continue;
      final fields = {
        if (written.contains(id))
          ...LibraryEditStamper.changedFields(
            mapDiveSiteRow(was),
            mapDiveSiteRow(now),
          ),
        if (tagsChanged.contains(id)) _tagsField,
        if (typesChanged.contains(id)) _typesField,
      };
      // One site's failure must not leave the rest unstamped.
      try {
        await _stamper.stamp(id, fields, actingDiverId: actingDiverId);
      } catch (error, stackTrace) {
        _log.error(
          'Library stamp of site $id after a bulk edit failed',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
  }

  /// The ids among [ids] that still have a row in [table].
  Future<Set<String>> _existing(
    TableInfo<Table, dynamic> table,
    List<String> ids,
  ) async {
    if (ids.isEmpty) return const {};
    final out = <String>{};
    for (final part in ids.slices(_chunk)) {
      final rows = await _db
          .customSelect(
            'SELECT id FROM ${table.actualTableName} '
            'WHERE id IN (${List.filled(part.length, '?').join(', ')})',
            variables: [for (final id in part) Variable.withString(id)],
            readsFrom: {table},
          )
          .get();
      out.addAll(rows.map((r) => r.read<String>('id')));
    }
    return out;
  }

  /// [read] over [ids] in chunks, merged.
  static Future<Map<String, List<String>>> _chunked(
    List<String> ids,
    _LinkReader read,
  ) async {
    final out = <String, List<String>>{};
    for (final part in ids.slices(_chunk)) {
      out.addAll(await read(part));
    }
    return out;
  }

  /// The rows of [ids], by id, read in chunks.
  Future<Map<String, DiveSite>> _rows(List<String> ids) async {
    final out = <String, DiveSite>{};
    for (final part in ids.slices(_chunk)) {
      for (final r in await (_db.select(
        _db.diveSites,
      )..where((t) => t.id.isIn(part))).get()) {
        out[r.id] = r;
      }
    }
    return out;
  }
}

/// Links to insert per site, and the sites to take each id off.
class _LinkPlan {
  final Map<String, List<String>> add;
  final Map<String, List<String>> remove;

  const _LinkPlan(this.add, this.remove);

  /// Every site this plan changes.
  Set<String> get changed => {
    ...add.keys,
    for (final sites in remove.values) ...sites,
  };
}

final bulkSiteEditServiceProvider = Provider<BulkSiteEditService>(
  (ref) => BulkSiteEditService(),
);
