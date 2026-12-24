import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/trip_site_wish_identity.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/trips/domain/entities/trip_site_wish.dart';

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
  ///
  /// A sync since [loaded] was read may have settled a wish on another
  /// device's copy, under that copy's id, so a tick or a removal goes to the
  /// row the site has by now. A removal is logged under the wish's shared id
  /// too ([tripSiteWishId]), which is how it reaches the copies other devices
  /// made of the wish; while a wish for the site stands, none is kept there.
  ///
  /// The shared id names the site, not one wish for it: a site taken off and
  /// wished for again has the id it had. Such a wish is written over the row
  /// that has its id, with the date it was wished for again, or added when a
  /// sync has removed that row.
  Future<bool> applyChanges(
    String tripId,
    List<TripSiteWish> loaded,
    List<TripSiteWish> current,
  ) async {
    try {
      final before = {for (final w in loaded) w.id: w};
      final after = {for (final w in current) w.id};
      final removedSites = {
        for (final w in loaded)
          if (!after.contains(w.id)) w.siteId,
      };
      final stored = await getByTripId(tripId);
      final storedSites = {
        for (final w in stored)
          if (after.contains(w.id) || !removedSites.contains(w.siteId))
            w.siteId,
      };
      final storedIds = {for (final w in stored) w.siteId: w.id};
      bool isNew(TripSiteWish w) => switch (before[w.id]) {
        null => true,
        final was =>
          was.createdAt != w.createdAt && !storedIds.containsKey(w.siteId),
      };
      final added = [
        for (final w in current)
          if (isNew(w) && storedSites.add(w.siteId)) w,
      ];
      final changed = [
        for (final w in current)
          if (isNew(w)
              ? removedSites.contains(w.siteId) && storedIds[w.siteId] == w.id
              : before[w.id] != w)
            w,
      ];
      final wished = {for (final w in current) w.siteId};
      final removed = {
        for (final w in [...loaded, ...stored])
          if (!after.contains(w.id) && removedSites.contains(w.siteId)) w.id,
      };
      final now = DateTime.now().millisecondsSinceEpoch;
      // Removals first: a site taken off and wished for again in one save
      // frees its pair before the new wish claims it.
      if (removed.isNotEmpty) {
        await (_db.delete(
          _db.tripSiteWishes,
        )..where((t) => t.id.isIn(removed))).go();
        await _syncRepository.logDeletions(
          entityType: tripSiteWishEntity,
          recordIds: {
            ...removed,
            for (final siteId in removedSites.difference(wished))
              tripSiteWishId(tripId, siteId),
          },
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
        await _syncRepository.removeDeletion(
          entityType: tripSiteWishEntity,
          recordId: tripSiteWishId(tripId, w.siteId),
        );
        await _syncRepository.markRecordPending(
          entityType: tripSiteWishEntity,
          recordId: w.id,
          localUpdatedAt: now,
        );
      }
      for (final w in changed) {
        final id = storedIds[w.siteId] ?? w.id;
        final wishedAgain = before[w.id]?.createdAt != w.createdAt;
        await (_db.update(
          _db.tripSiteWishes,
        )..where((t) => t.id.equals(id))).write(
          TripSiteWishesCompanion(
            checkedOffAt: Value(w.checkedOffAt?.millisecondsSinceEpoch),
            createdAt: wishedAgain
                ? Value(w.createdAt.millisecondsSinceEpoch)
                : const Value.absent(),
            updatedAt: Value(now),
          ),
        );
        await _syncRepository.markRecordPending(
          entityType: tripSiteWishEntity,
          recordId: id,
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
