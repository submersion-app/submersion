import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/trips/domain/entities/trip_site_wish.dart';

/// The sync entity of `trip_site_wishes`.
const tripSiteWishEntity = 'tripSiteWishes';

/// A trip's site wish list: the dive sites the diver wants to dive there.
class TripSiteWishRepository {
  AppDatabase get _db => DatabaseService.instance.database;
  final SyncRepository _syncRepository = SyncRepository();
  final _log = LoggerService.forClass(TripSiteWishRepository);

  /// Emits whenever the table changes, a sync's writes among them.
  Stream<void> watchChanges() =>
      _db.tableUpdates(TableUpdateQuery.onTable(_db.tripSiteWishes));

  /// [tripId]'s wishes in the order they were added.
  Future<List<TripSiteWish>> getByTripId(String tripId) async {
    try {
      final rows =
          await (_db.select(_db.tripSiteWishes)
                ..where((t) => t.tripId.equals(tripId))
                ..orderBy([
                  (t) => OrderingTerm.asc(t.createdAt),
                  (t) => OrderingTerm.asc(t.id),
                ]))
              .get();
      return rows.map(_fromRow).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to read site wishes for trip: $tripId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Writes [current] over [loaded], as a trip's sitting saves its wish
  /// list: wishes missing from [current] are deleted, changed ones updated
  /// and new ones added, keeping their ids. A new wish for a site the trip
  /// already has a stored wish for (another device's) is not added again,
  /// nor staged for sync. Answers whether any row changed.
  Future<bool> applyChanges(
    String tripId,
    List<TripSiteWish> loaded,
    List<TripSiteWish> current,
  ) async {
    try {
      final before = {for (final w in loaded) w.id: w};
      final after = {for (final w in current) w.id};
      final storedSites = {
        for (final w in await getByTripId(tripId))
          if (!before.containsKey(w.id) || after.contains(w.id)) w.siteId,
      };
      final added = [
        for (final w in current)
          if (!before.containsKey(w.id) && storedSites.add(w.siteId)) w,
      ];
      final changed = [
        for (final w in current)
          if (before[w.id] case final was? when was != w) w,
      ];
      final removed = [
        for (final w in loaded)
          if (!after.contains(w.id)) w.id,
      ];
      final now = DateTime.now().millisecondsSinceEpoch;
      // Removals first: a site taken off and wished for again in one save
      // frees its pair before the new wish claims it.
      if (removed.isNotEmpty) {
        await (_db.delete(
          _db.tripSiteWishes,
        )..where((t) => t.id.isIn(removed))).go();
        await _syncRepository.logDeletions(
          entityType: tripSiteWishEntity,
          recordIds: removed,
        );
      }
      var inserted = 0;
      for (final w in added) {
        // Null when the pair was claimed since it was read, by a sync or
        // another save: that wish stands for this one, and nothing is staged.
        final row = await _db
            .into(_db.tripSiteWishes)
            .insertReturningOrNull(
              TripSiteWishesCompanion.insert(
                id: w.id,
                tripId: tripId,
                siteId: w.siteId,
                checkedOffAt: Value(w.checkedOffAt?.millisecondsSinceEpoch),
                createdAt: w.createdAt.millisecondsSinceEpoch,
                updatedAt: now,
              ),
              // No target: a clash on the (trip, site) key does nothing too.
              onConflict: DoNothing(target: const []),
            );
        if (row == null) continue;
        inserted++;
        await _syncRepository.markRecordPending(
          entityType: tripSiteWishEntity,
          recordId: w.id,
          localUpdatedAt: now,
        );
      }
      for (final w in changed) {
        await (_db.update(
          _db.tripSiteWishes,
        )..where((t) => t.id.equals(w.id))).write(
          TripSiteWishesCompanion(
            checkedOffAt: Value(w.checkedOffAt?.millisecondsSinceEpoch),
            updatedAt: Value(now),
          ),
        );
        await _syncRepository.markRecordPending(
          entityType: tripSiteWishEntity,
          recordId: w.id,
          localUpdatedAt: now,
        );
      }
      final wrote = inserted > 0 || changed.isNotEmpty || removed.isNotEmpty;
      if (wrote) SyncEventBus.notifyLocalChange();
      return wrote;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to save site wishes for trip: $tripId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Wish [id], or null when there is none.
  Future<TripSiteWish?> getById(String id) async {
    final row = await (_db.select(
      _db.tripSiteWishes,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    return row == null ? null : _fromRow(row);
  }

  TripSiteWish _fromRow(TripSiteWishRow row) => TripSiteWish(
    id: row.id,
    tripId: row.tripId,
    siteId: row.siteId,
    checkedOffAt: row.checkedOffAt == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(row.checkedOffAt!),
    createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt),
  );
}
