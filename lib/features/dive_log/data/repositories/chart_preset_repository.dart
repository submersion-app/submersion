import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/core/utils/stream_debounce.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_codec.dart';

/// A diver's named dive profile chart presets (issue #5504), synced: every
/// write marks the row pending, every delete logs a tombstone. The Default
/// preset is not here; it is the default columns of the diver's settings.
class ChartPresetRepository {
  AppDatabase get _db => DatabaseService.instance.database;
  final SyncRepository _syncRepository = SyncRepository();
  final _uuid = const Uuid();

  static const String entity = 'chartPresets';

  Stream<void> watchChartPresetsChanges() => _db
      .tableUpdates(TableUpdateQuery.onTable(_db.chartPresets))
      .debounce(DiveRepository.changeTickDebounce);

  /// [diverId]'s presets in list order, which is the order their rules are
  /// tried in. A switch a row does not hold reads as [builtIn]'s, and a row
  /// whose config cannot be read still lists, with [builtIn]'s values and no
  /// rule.
  Future<List<ChartPreset>> getAll(
    String diverId, {
    required ChartPresetValues builtIn,
  }) async => [for (final row in await _rows(diverId)) _fromRow(row, builtIn)];

  /// Adds a preset at the end of [diverId]'s list, or directly after
  /// [afterId] when that preset is in it.
  Future<ChartPreset> create({
    required String diverId,
    required String name,
    required ChartPresetValues values,
    ChartPresetRule rule = ChartPresetRule.none,
    String? afterId,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = _uuid.v4();
    late final int sortOrder;
    late final List<String> moved;
    await _db.transaction(() async {
      final rows = await _rows(diverId);
      final after = afterId == null
          ? -1
          : rows.indexWhere((row) => row.id == afterId);
      final at = after < 0 ? rows.length : after + 1;
      sortOrder = at;
      await _db
          .into(_db.chartPresets)
          .insert(
            ChartPresetsCompanion(
              id: Value(id),
              diverId: Value(diverId),
              name: Value(name),
              config: Value(encodeChartPresetConfig(values, rule)),
              sortOrder: Value(at),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );
      moved = await _writeOrder(rows, [
        for (final row in rows.take(at)) row.id,
        id,
        for (final row in rows.skip(at)) row.id,
      ], now);
    });
    await _markPending([id, ...moved], now);
    final at = DateTime.fromMillisecondsSinceEpoch(now);
    return ChartPreset(
      id: id,
      diverId: diverId,
      name: name,
      values: values,
      rule: rule,
      sortOrder: sortOrder,
      createdAt: at,
      updatedAt: at,
    );
  }

  Future<void> rename(String id, String name) =>
      _write(id, ChartPresetsCompanion(name: Value(name)));

  /// Writes [values] and [rule] on top of [raw], the preset's config as it
  /// was read, so the keys this build does not know are kept.
  Future<void> updateConfig(
    String id,
    ChartPresetValues values,
    ChartPresetRule rule, {
    Map<String, dynamic> raw = const {},
  }) => _write(
    id,
    ChartPresetsCompanion(
      config: Value(encodeChartPresetConfig(values, rule, raw: raw)),
    ),
  );

  /// Puts [diverId]'s presets in the order of [orderedIds]. Ids that are
  /// not that diver's are ignored, and a preset the list leaves out keeps
  /// its place after those it names. Only rows whose place changed are
  /// written.
  Future<void> reorder(String diverId, List<String> orderedIds) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    late final List<String> moved;
    await _db.transaction(() async {
      final rows = await _rows(diverId);
      final mine = {for (final row in rows) row.id};
      final named = [
        for (final id in orderedIds)
          if (mine.contains(id)) id,
      ];
      moved = await _writeOrder(rows, [
        ...named,
        for (final row in rows)
          if (!named.contains(row.id)) row.id,
      ], now);
    });
    await _markPending(moved, now);
  }

  Future<void> delete(String id) async {
    await (_db.delete(_db.chartPresets)..where((t) => t.id.equals(id))).go();
    await _syncRepository.logDeletion(entityType: entity, recordId: id);
    SyncEventBus.notifyLocalChange();
  }

  /// Puts a just-deleted preset back with its id and its place (the undo
  /// snackbar). The delete logged a tombstone; left in place it would ride
  /// the next changeset beside the upsert, so it goes in the same
  /// transaction.
  Future<void> restore(ChartPreset preset) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.transaction(() async {
      await _db
          .into(_db.chartPresets)
          .insertOnConflictUpdate(
            ChartPresetsCompanion(
              id: Value(preset.id),
              diverId: Value(preset.diverId),
              name: Value(preset.name),
              config: Value(
                encodeChartPresetConfig(
                  preset.values,
                  preset.rule,
                  raw: preset.rawConfig,
                ),
              ),
              sortOrder: Value(preset.sortOrder),
              createdAt: Value(preset.createdAt.millisecondsSinceEpoch),
              updatedAt: Value(now),
            ),
          );
      await _syncRepository.removeDeletion(
        entityType: entity,
        recordId: preset.id,
      );
    });
    await _markPending([preset.id], now);
  }

  Future<List<ChartPresetRow>> _rows(String diverId) =>
      (_db.select(_db.chartPresets)
            ..where((t) => t.diverId.equals(diverId))
            ..orderBy([
              (t) => OrderingTerm(expression: t.sortOrder),
              (t) => OrderingTerm(expression: t.name),
              (t) => OrderingTerm(expression: t.id),
            ]))
          .get();

  /// Numbers [rows] by their place in [orderedIds] and returns the ids of
  /// those whose number changed. An id in the list with no row (one just
  /// inserted with its number) only takes up its place.
  Future<List<String>> _writeOrder(
    List<ChartPresetRow> rows,
    List<String> orderedIds,
    int now,
  ) async {
    final current = {for (final row in rows) row.id: row.sortOrder};
    final moved = <String>[];
    for (final (index, id) in orderedIds.indexed) {
      final before = current[id];
      if (before == null || before == index) continue;
      await (_db.update(_db.chartPresets)..where((t) => t.id.equals(id))).write(
        ChartPresetsCompanion(sortOrder: Value(index), updatedAt: Value(now)),
      );
      moved.add(id);
    }
    return moved;
  }

  /// Writes [changes] to the preset with [id]. A preset another device
  /// already deleted is left alone: marking it pending would queue a record
  /// that no longer exists.
  Future<void> _write(String id, ChartPresetsCompanion changes) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final updated =
        await (_db.update(_db.chartPresets)..where((t) => t.id.equals(id)))
            .write(changes.copyWith(updatedAt: Value(now)));
    if (updated == 0) return;
    await _markPending([id], now);
  }

  Future<void> _markPending(List<String> ids, int now) async {
    if (ids.isEmpty) return;
    for (final id in ids) {
      await _syncRepository.markRecordPending(
        entityType: entity,
        recordId: id,
        localUpdatedAt: now,
      );
    }
    SyncEventBus.notifyLocalChange();
  }

  ChartPreset _fromRow(ChartPresetRow row, ChartPresetValues builtIn) {
    final config = decodeChartPresetConfig(row.config, builtIn: builtIn);
    return ChartPreset(
      id: row.id,
      diverId: row.diverId,
      name: row.name,
      values: config.values,
      rule: config.rule,
      sortOrder: row.sortOrder,
      createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt),
      rawConfig: config.raw,
    );
  }
}
