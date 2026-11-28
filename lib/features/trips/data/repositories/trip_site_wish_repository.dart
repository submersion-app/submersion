import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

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
  final _uuid = const Uuid();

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
  /// already has a stored wish for (another device's) is not added again.
  /// Answers whether any row changed.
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
      for (final w in added) {
        await _db
            .into(_db.tripSiteWishes)
            .insert(
              TripSiteWishesCompanion.insert(
                id: w.id,
                tripId: tripId,
                siteId: w.siteId,
                checkedOffAt: Value(w.checkedOffAt?.millisecondsSinceEpoch),
                createdAt: w.createdAt.millisecondsSinceEpoch,
                updatedAt: now,
              ),
              mode: InsertMode.insertOrIgnore,
            );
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
      if (removed.isNotEmpty) {
        await (_db.delete(
          _db.tripSiteWishes,
        )..where((t) => t.id.isIn(removed))).go();
        await _syncRepository.logDeletions(
          entityType: tripSiteWishEntity,
          recordIds: removed,
        );
      }
      final wrote =
          added.isNotEmpty || changed.isNotEmpty || removed.isNotEmpty;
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

  /// Adds a wish for [siteId] to [tripId] and answers its id, or the id of
  /// the trip's wish for that site when it has one already.
  Future<String> createWish({
    required String tripId,
    required String siteId,
    DateTime? checkedOffAt,
  }) async {
    final existing = (await getByTripId(
      tripId,
    )).where((w) => w.siteId == siteId).firstOrNull;
    if (existing != null) return existing.id;
    final now = DateTime.now();
    final wish = TripSiteWish(
      id: _uuid.v4(),
      tripId: tripId,
      siteId: siteId,
      checkedOffAt: checkedOffAt,
      createdAt: now,
      updatedAt: now,
    );
    await applyChanges(tripId, const [], [wish]);
    return wish.id;
  }

  /// Ticks wish [id] off at [at], or takes the tick back when [at] is null.
  /// Answers false when there is no such wish.
  Future<bool> updateCheckedOff(String id, DateTime? at) async {
    final wish = await getById(id);
    if (wish == null) return false;
    await applyChanges(
      wish.tripId,
      [wish],
      [wish.copyWith(checkedOffAt: () => at)],
    );
    return true;
  }

  /// Deletes wish [id], tombstoned for sync. Answers false when there is no
  /// such wish.
  Future<bool> deleteWish(String id) async {
    final wish = await getById(id);
    if (wish == null) return false;
    await applyChanges(wish.tripId, [wish], const []);
    return true;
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
