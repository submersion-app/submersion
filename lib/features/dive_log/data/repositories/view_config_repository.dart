import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/core/view_only/trusted_writes.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/dive_log/domain/entities/view_field_config.dart'
    as domain;

/// Repository for persisting dive list view configurations and field presets.
class ViewConfigRepository {
  final AppDatabase _db;
  final SyncRepository _syncRepository = SyncRepository();
  static const _uuid = Uuid();

  ViewConfigRepository(this._db);

  /// Emits whenever a saved field preset changes so the preset providers
  /// refresh after a sync or any other write that bypasses the notifiers.
  Stream<void> watchPresetsChanges() =>
      _db.tableUpdates(TableUpdateQuery.onTable(_db.fieldPresets));

  // ---------------------------------------------------------------------------
  // Table Config
  // ---------------------------------------------------------------------------

  /// Returns the saved [domain.TableViewConfig] for [diverId], or the default.
  Future<domain.TableViewConfig> getTableConfig(String diverId) async {
    final row = await _rowFor(diverId, ListViewMode.table.name);

    if (row == null) return domain.TableViewConfig.defaultConfig();
    return domain.TableViewConfig.fromJson(
      jsonDecode(row.configJson) as Map<String, dynamic>,
    );
  }

  /// Persists [config] as the active table config for [diverId].
  Future<void> saveTableConfig(
    String diverId,
    domain.TableViewConfig config,
  ) async {
    await _upsertViewConfig(
      diverId: diverId,
      viewMode: ListViewMode.table.name,
      configJson: jsonEncode(config.toJson()),
    );
  }

  // ---------------------------------------------------------------------------
  // Generic Config (entity-type-agnostic)
  // ---------------------------------------------------------------------------

  /// Returns the raw JSON config string for [diverId] and [viewModeKey], or
  /// null if none is saved. Used by generic [EntityTableConfigNotifier] with
  /// keys like `"table_sites"`, `"table_trips"`, etc.
  Future<String?> getRawConfig(String diverId, String viewModeKey) async {
    final row = await _rowFor(diverId, viewModeKey);
    return row?.configJson;
  }

  /// Persists a raw JSON config string for [diverId] and [viewModeKey].
  Future<void> saveRawConfig(
    String diverId,
    String viewModeKey,
    String configJson,
  ) async {
    await _upsertViewConfig(
      diverId: diverId,
      viewMode: viewModeKey,
      configJson: configJson,
    );
  }

  // ---------------------------------------------------------------------------
  // Card Config
  // ---------------------------------------------------------------------------

  /// The view key of the compact view's optional stats (issue #6240).
  ///
  /// They have a row of their own. An app from before them saves the compact
  /// layout whole, so in that row they would be lost on every device as soon
  /// as it did; a view key it does not know, it leaves alone.
  static const compactOptionalStatsKey = 'compact_optional_stats';

  /// Returns the saved [domain.CardViewConfig] for [diverId] and [mode], or
  /// the appropriate default if none is saved.
  Future<domain.CardViewConfig> getCardConfig(
    String diverId,
    ListViewMode mode,
  ) async {
    final row = await _rowFor(diverId, mode.name);
    final config = row == null
        ? _defaultCardConfig(mode)
        : domain.CardViewConfig.fromJson(
            jsonDecode(row.configJson) as Map<String, dynamic>,
          );
    if (mode != ListViewMode.compact) return config;
    return config.withOptionalSlots(await _compactOptionalStats(diverId));
  }

  Future<Object?> _compactOptionalStats(String diverId) async {
    final row = await _rowFor(diverId, compactOptionalStatsKey);
    return row == null ? null : jsonDecode(row.configJson);
  }

  /// Completes, never with an error, once the last card config save is over.
  Future<void>? _lastCardSave;

  /// Persists [config] as the active card config for [diverId].
  ///
  /// One save at a time, in the order they were asked for: the notifier does
  /// not wait for them, and a save that reads the optional stats while an
  /// older one is still writing would let the older stats win.
  Future<void> saveCardConfig(
    String diverId,
    domain.CardViewConfig config,
  ) async {
    final previous = _lastCardSave;
    final done = Completer<void>();
    _lastCardSave = done.future;
    try {
      await previous;
      await _writeCardConfig(diverId, config);
    } finally {
      done.complete();
    }
  }

  Future<void> _writeCardConfig(
    String diverId,
    domain.CardViewConfig config,
  ) async {
    await _upsertViewConfig(
      diverId: diverId,
      viewMode: config.mode.name,
      configJson: jsonEncode(config.toJson()),
    );
    if (config.mode != ListViewMode.compact) return;

    // Only a change is written: a stat from a newer app, which reads as empty
    // here, stays until the diver picks another.
    final saved = config.withOptionalSlots(
      await _compactOptionalStats(diverId),
    );
    if (saved == config) return;
    await _upsertViewConfig(
      diverId: diverId,
      viewMode: compactOptionalStatsKey,
      configJson: jsonEncode(config.optionalSlotsToJson()),
    );
  }

  // ---------------------------------------------------------------------------
  // Presets
  // ---------------------------------------------------------------------------

  /// Returns all [domain.FieldPreset]s for [diverId] and [mode], ordered by
  /// creation time.
  Future<List<domain.FieldPreset>> getPresetsForMode(
    String diverId,
    ListViewMode mode,
  ) async {
    final rows =
        await (_db.select(_db.fieldPresets)
              ..where(
                (r) => r.diverId.equals(diverId) & r.viewMode.equals(mode.name),
              )
              ..orderBy([(r) => OrderingTerm.asc(r.createdAt)]))
            .get();

    return rows.map(_mapRowToPreset).toList();
  }

  /// Upserts [preset] for [diverId] into the field presets table.
  ///
  /// On conflict (same [preset.id]), updates all fields except [createdAt] so
  /// the original creation timestamp is preserved across renames/edits.
  Future<void> savePreset(String diverId, domain.FieldPreset preset) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final companion = FieldPresetsCompanion.insert(
      id: preset.id,
      diverId: diverId,
      viewMode: preset.viewMode.name,
      name: preset.name,
      configJson: jsonEncode(preset.configJson),
      isBuiltIn: Value(preset.isBuiltIn),
      createdAt: now,
    );
    await _db
        .into(_db.fieldPresets)
        .insert(
          companion,
          onConflict: DoUpdate(
            (_) => FieldPresetsCompanion(
              diverId: Value(diverId),
              viewMode: Value(preset.viewMode.name),
              name: Value(preset.name),
              configJson: Value(jsonEncode(preset.configJson)),
              isBuiltIn: Value(preset.isBuiltIn),
              // createdAt intentionally omitted to preserve original timestamp
            ),
          ),
        );

    // Mark pending so the edit is protected during merge and gets an HLC
    // stamped onto the row. field_presets is an HLC-filtered changeset entity,
    // so an unstamped preset (hlc == null) is silently dropped from every
    // incremental sync once the base watermark is established.
    await _syncRepository.markRecordPending(
      entityType: 'fieldPresets',
      recordId: preset.id,
      localUpdatedAt: now,
    );
    SyncEventBus.notifyLocalChange();
  }

  /// Deletes the preset with [presetId] only if it is not a built-in preset.
  Future<void> deletePreset(String presetId) async {
    final deleted = await (_db.delete(
      _db.fieldPresets,
    )..where((r) => r.id.equals(presetId) & r.isBuiltIn.equals(false))).go();
    if (deleted > 0) {
      await _syncRepository.logDeletion(
        entityType: 'fieldPresets',
        recordId: presetId,
      );
      SyncEventBus.notifyLocalChange();
    }
  }

  /// Seeds the built-in table presets for [diverId], refreshing them if the
  /// built-in definitions have changed.
  ///
  /// Idempotent in the strict sense: a row that already matches its built-in
  /// definition is left alone, so a repeat call issues no write at all. That
  /// matters because drift raises a `field_presets` update for every write
  /// statement it executes, changed rows or not, and the presets provider
  /// listens to that stream while seeding from inside its own build. An
  /// unconditional upsert therefore made the provider invalidate itself on its
  /// own write and rebuild without end (issue #1355).
  ///
  /// [createdAt] carries over from the stored row so a refresh preserves the
  /// original creation time, which is also the preset list's sort key.
  Future<void> ensureBuiltInPresets(String diverId) =>
      trustedWrites(TrustedWriter.computedResult, () async {
        final builtIns = domain.FieldPreset.builtInTablePresets();
        if (builtIns.isEmpty) return;

        final ids = builtIns.map((p) => p.id).toList();
        final rows = await (_db.select(
          _db.fieldPresets,
        )..where((r) => r.id.isIn(ids))).get();
        final existing = {for (final row in rows) row.id: row};

        final now = DateTime.now().millisecondsSinceEpoch;
        for (final preset in builtIns) {
          final row = existing[preset.id];
          final configJson = jsonEncode(preset.configJson);
          final unchanged =
              row != null &&
              row.diverId == diverId &&
              row.viewMode == preset.viewMode.name &&
              row.name == preset.name &&
              row.configJson == configJson &&
              row.isBuiltIn;
          if (unchanged) continue;

          await _db
              .into(_db.fieldPresets)
              .insertOnConflictUpdate(
                FieldPresetsCompanion.insert(
                  id: preset.id,
                  diverId: diverId,
                  viewMode: preset.viewMode.name,
                  name: preset.name,
                  configJson: configJson,
                  isBuiltIn: const Value(true),
                  createdAt: row?.createdAt ?? now,
                ),
              );
        }
      });

  // ---------------------------------------------------------------------------
  // Private helpers
  // ---------------------------------------------------------------------------

  /// The saved row for [diverId] and [viewMode], or null.
  ///
  /// Only a database that upgraded through v62 has the unique index on
  /// (diver_id, view_mode); a fresh install has none, and sync merges these
  /// rows by id, so two devices can each leave a row for the same view
  /// (issue #3343). The newest row wins, in the order the sync merge uses
  /// (HLC first, then updatedAt, then the lower id), rather than a "Too many
  /// elements" throw.
  Future<ViewConfig?> _rowFor(String diverId, String viewMode) =>
      (_db.select(_db.viewConfigs)
            ..where(
              (r) => r.diverId.equals(diverId) & r.viewMode.equals(viewMode),
            )
            ..orderBy([
              (r) => OrderingTerm.asc(r.hlc.isNull()),
              (r) => OrderingTerm.desc(r.hlc),
              (r) => OrderingTerm.desc(r.updatedAt),
              (r) => OrderingTerm.asc(r.id),
            ])
            ..limit(1))
          .getSingleOrNull();

  Future<void> _upsertViewConfig({
    required String diverId,
    required String viewMode,
    required String configJson,
  }) async {
    // A view-only browser (issue #4165) shows the change until the page is
    // left, and tells no one: resizing a column is reading, not editing.
    if (!offersLogbookChanges) return;
    final now = DateTime.now().millisecondsSinceEpoch;

    final existing = await _rowFor(diverId, viewMode);

    final String rowId;
    if (existing != null) {
      rowId = existing.id;
      await (_db.update(
        _db.viewConfigs,
      )..where((r) => r.id.equals(existing.id))).write(
        ViewConfigsCompanion(
          configJson: Value(configJson),
          updatedAt: Value(now),
        ),
      );
    } else {
      rowId = _uuid.v4();
      await _db
          .into(_db.viewConfigs)
          .insert(
            ViewConfigsCompanion(
              id: Value(rowId),
              diverId: Value(diverId),
              viewMode: Value(viewMode),
              configJson: Value(configJson),
              updatedAt: Value(now),
            ),
          );
    }

    // Mark pending so the edit is protected during merge and gets an HLC
    // stamped onto the row (cross-device config edits resolve by HLC).
    await _syncRepository.markRecordPending(
      entityType: 'viewConfigs',
      recordId: rowId,
      localUpdatedAt: now,
    );
    SyncEventBus.notifyLocalChange();
  }

  domain.CardViewConfig _defaultCardConfig(ListViewMode mode) {
    switch (mode) {
      case ListViewMode.compact:
        return domain.CardViewConfig.defaultCompact();
      case ListViewMode.dense:
        return domain.CardViewConfig.defaultDense();
      case ListViewMode.detailed:
        return domain.CardViewConfig.defaultDetailed();
      case ListViewMode.table:
        return domain.CardViewConfig.defaultDetailed();
    }
  }

  domain.FieldPreset _mapRowToPreset(FieldPreset row) {
    return domain.FieldPreset(
      id: row.id,
      name: row.name,
      viewMode: ListViewMode.fromName(row.viewMode),
      configJson: jsonDecode(row.configJson) as Map<String, dynamic>,
      isBuiltIn: row.isBuiltIn,
    );
  }
}
