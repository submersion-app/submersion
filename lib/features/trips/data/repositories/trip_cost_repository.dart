import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/trips/data/side_trip_sql.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';

/// A trip's cost lines (issue #5286), planned and paid. Each line is the
/// money of the diver profile that entered it, so every read is for one
/// diver: a trip shared between profiles keeps each one's lines apart.
class TripCostRepository {
  AppDatabase get _db => DatabaseService.instance.database;
  final SyncRepository _syncRepository = SyncRepository();
  final _uuid = const Uuid();
  final _log = LoggerService.forClass(TripCostRepository);

  Stream<void> watchChanges() =>
      _db.tableUpdates(TableUpdateQuery.onTable(_db.tripCosts));

  /// [diverId]'s lines on [tripId] in list order. With [includeSideTrips]
  /// the lines on its valid side trips come too, as the trip's other
  /// figures count the side trips' dives.
  Future<List<TripCost>> getForTrip(
    String tripId, {
    required String diverId,
    bool includeSideTrips = true,
  }) async {
    final scope = includeSideTrips
        ? '(trip_id = ?1 OR trip_id IN (${sideTripIdsSql('?1')}))'
        : 'trip_id = ?1';
    final rows = await _db
        .customSelect(
          'SELECT * FROM trip_costs WHERE $scope AND diver_id = ?2 '
          'ORDER BY sort_order, created_at',
          variables: [Variable<String>(tripId), Variable<String>(diverId)],
          readsFrom: {_db.tripCosts, _db.trips},
        )
        .get();
    return [for (final r in rows) fromRow(_db.tripCosts.map(r.data))];
  }

  Future<TripCost?> getById(String id) async {
    final row = await (_db.select(
      _db.tripCosts,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    return row == null ? null : fromRow(row);
  }

  /// Insert [cost]; an empty id is replaced with a fresh uuid.
  Future<TripCost> create(TripCost cost) async {
    try {
      final id = cost.id.isEmpty ? _uuid.v4() : cost.id;
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db
          .into(_db.tripCosts)
          .insert(
            _companion(cost).copyWith(
              id: Value(id),
              tripId: Value(cost.tripId),
              diverId: Value(cost.diverId),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );
      await _markPending(id, now);
      return (await getById(id))!;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to create a cost line on ${cost.tripId}',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<void> update(TripCost cost) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await (_db.update(_db.tripCosts)..where((t) => t.id.equals(cost.id)))
          .write(_companion(cost).copyWith(updatedAt: Value(now)));
      await _markPending(cost.id, now);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to update cost line ${cost.id}',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<void> delete(String id) async {
    try {
      await _db.transaction(() async {
        await (_db.delete(_db.tripCosts)..where((t) => t.id.equals(id))).go();
        await _syncRepository.logDeletion(
          entityType: 'tripCosts',
          recordId: id,
        );
      });
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to delete cost line $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Deletes and tombstones every profile's lines on [tripId], for the trip
  /// delete. Runs inside the caller's transaction.
  Future<void> deleteByTripId(String tripId) async {
    final rows = await (_db.select(
      _db.tripCosts,
    )..where((t) => t.tripId.equals(tripId))).get();
    if (rows.isEmpty) return;
    await (_db.delete(
      _db.tripCosts,
    )..where((t) => t.tripId.equals(tripId))).go();
    for (final row in rows) {
      await _syncRepository.logDeletion(
        entityType: 'tripCosts',
        recordId: row.id,
      );
    }
    _log.info('Deleted ${rows.length} cost lines for trip: $tripId');
  }

  Future<void> _markPending(String id, int now) async {
    await _syncRepository.markRecordPending(
      entityType: 'tripCosts',
      recordId: id,
      localUpdatedAt: now,
    );
    SyncEventBus.notifyLocalChange();
  }

  /// The diver-editable columns of [cost].
  static TripCostsCompanion _companion(TripCost cost) => TripCostsCompanion(
    diveCenterId: Value(cost.diveCenterId),
    sourcePriceId: Value(cost.sourcePriceId),
    kind: Value(cost.kind.name),
    description: Value(cost.description.trim()),
    quantity: Value(cost.quantity),
    unitAmount: Value(cost.unitAmount),
    currency: Value(_codeOrNull(cost.currency)),
    status: Value(cost.status.name),
    paidOn: Value(cost.isPaid ? cost.paidOn?.millisecondsSinceEpoch : null),
    notes: Value(cost.notes.trim()),
    sortOrder: Value(cost.sortOrder),
  );

  static String? _codeOrNull(String? code) {
    final trimmed = code?.trim().toUpperCase();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  static DateTime _utc(int ms) =>
      DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);

  static TripCost fromRow(TripCostRow row) => TripCost(
    id: row.id,
    tripId: row.tripId,
    diverId: row.diverId,
    diveCenterId: row.diveCenterId,
    sourcePriceId: row.sourcePriceId,
    kind: DiveCenterPrice.kindFromName(row.kind),
    description: row.description,
    quantity: row.quantity,
    unitAmount: row.unitAmount,
    currency: row.currency,
    status: TripCost.statusFromName(row.status),
    paidOn: row.paidOn == null ? null : _utc(row.paidOn!),
    notes: row.notes,
    sortOrder: row.sortOrder,
    createdAt: _utc(row.createdAt),
    updatedAt: _utc(row.updatedAt),
  );
}
