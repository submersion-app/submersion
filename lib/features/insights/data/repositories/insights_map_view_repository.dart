import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/core/utils/stream_debounce.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';

/// A diver's saved views of the Insights map (issue #6431), synced: every
/// write marks the row pending, every delete logs a tombstone. It stores a
/// view's setup as it is given; what the setup means is the map's business.
class InsightsMapViewRepository {
  AppDatabase get _db => DatabaseService.instance.database;
  final SyncRepository _syncRepository = SyncRepository();
  final _uuid = const Uuid();

  static const String entity = 'insightsMapViews';

  Stream<void> watchInsightsMapViewsChanges() => _db
      .tableUpdates(TableUpdateQuery.onTable(_db.insightsMapViews))
      .debounce(DiveRepository.changeTickDebounce);

  /// [diverId]'s views by name, whatever their case.
  Future<List<InsightsMapViewRow>> getAll(String diverId) =>
      (_db.select(_db.insightsMapViews)
            ..where((t) => t.diverId.equals(diverId))
            ..orderBy([
              (t) => OrderingTerm(expression: t.name.unicodeLower()),
              (t) => OrderingTerm(expression: t.id),
            ]))
          .get();

  /// Adds a view and returns its id.
  Future<String> create({
    required String diverId,
    required String name,
    required String config,
  }) async {
    final id = _uuid.v4();
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db
        .into(_db.insightsMapViews)
        .insert(
          InsightsMapViewsCompanion.insert(
            id: id,
            diverId: diverId,
            name: name,
            config: config,
            createdAt: now,
            updatedAt: now,
          ),
        );
    await _markPending(id, now);
    return id;
  }

  /// Gives the view another setup, and leaves its name. False when another
  /// device has deleted it meanwhile, and nothing was written.
  Future<bool> replaceConfig(String id, String config) =>
      _write(id, InsightsMapViewsCompanion(config: Value(config)));

  /// Gives the view another name, and leaves its setup as it is stored: a
  /// newer build may have written more than this one can read.
  Future<void> rename(String id, String name) =>
      _write(id, InsightsMapViewsCompanion(name: Value(name)));

  Future<void> delete(String id) async {
    await (_db.delete(
      _db.insightsMapViews,
    )..where((t) => t.id.equals(id))).go();
    await _syncRepository.logDeletion(entityType: entity, recordId: id);
    SyncEventBus.notifyLocalChange();
  }

  /// Writes [changes] to the view with [id]. A view another device has
  /// deleted meanwhile has no row to change, and nothing to sync: false.
  Future<bool> _write(String id, InsightsMapViewsCompanion changes) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final changed =
        await (_db.update(_db.insightsMapViews)..where((t) => t.id.equals(id)))
            .write(changes.copyWith(updatedAt: Value(now)));
    if (changed == 0) return false;
    await _markPending(id, now);
    return true;
  }

  Future<void> _markPending(String id, int now) async {
    await _syncRepository.markRecordPending(
      entityType: entity,
      recordId: id,
      localUpdatedAt: now,
    );
    SyncEventBus.notifyLocalChange();
  }
}
