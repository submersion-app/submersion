import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/trips/data/side_trip_sql.dart';
import 'package:submersion/features/trips/data/trip_cost_dive_links.dart';
import 'package:submersion/features/trips/data/trip_cost_dive_sql.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';

/// A trip's cost lines (issue #5286), planned and paid. Each line is the
/// money of the diver profile that entered it, so every read is for one
/// diver: a trip shared between profiles keeps each one's lines apart.
class TripCostRepository {
  AppDatabase get _db => DatabaseService.instance.database;
  final SyncRepository _syncRepository = SyncRepository();
  final _uuid = const Uuid();
  final _log = LoggerService.forClass(TripCostRepository);

  TripCostDiveLinks get _links => TripCostDiveLinks(_db, _syncRepository);

  /// Ticks when the lines or the dives they count change: a dive that moves
  /// to another trip, or a side trip that is detached, changes both.
  Stream<void> watchChanges() => _db.tableUpdates(
    TableUpdateQuery.onAllTables([
      _db.tripCosts,
      _db.tripCostDives,
      _db.dives,
      _db.trips,
    ]),
  );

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
    return _withDives(rows);
  }

  Future<TripCost?> getById(String id) async {
    final rows = await _db
        .customSelect(
          'SELECT * FROM trip_costs WHERE id = ?',
          variables: [Variable<String>(id)],
          readsFrom: {_db.tripCosts},
        )
        .get();
    return (await _withDives(rows)).firstOrNull;
  }

  /// The line [diveId] counts on, if any (issue #5959).
  Future<TripCost?> getForDive(String diveId) async =>
      (await getForDives([diveId]))[diveId];

  /// The line each of [diveIds] counts on, by dive id; a dive on none has no
  /// entry.
  Future<Map<String, TripCost>> getForDives(List<String> diveIds) async {
    final result = <String, TripCost>{};
    for (final chunk in seriesIdChunks(diveIds)) {
      final marks = List.filled(chunk.length, '?').join(', ');
      final rows = await _db
          .customSelect(
            'SELECT DISTINCT tc.* FROM trip_cost_dives tcd '
            'JOIN trip_costs tc ON tc.id = tcd.trip_cost_id '
            'JOIN dives d ON d.id = tcd.dive_id '
            'WHERE d.id IN ($marks) '
            "AND ${countedTripCostDiveSql(cost: 'tc', dive: 'd')}",
            variables: [for (final id in chunk) Variable<String>(id)],
            readsFrom: {_db.tripCostDives, _db.tripCosts, _db.dives, _db.trips},
          )
          .get();
      final asked = chunk.toSet();
      for (final line in await _withDives(rows)) {
        for (final id in line.diveIds) {
          if (asked.contains(id)) result[id] = line;
        }
      }
    }
    return result;
  }

  /// The lines that pay for [courseId], on any trip: a deposit and its
  /// balance may sit on different ones (issue #5959).
  Future<List<TripCost>> getForCourse(String courseId) async {
    final rows = await _db
        .customSelect(
          'SELECT tc.* FROM trip_costs tc WHERE tc.course_id = ? '
          "AND tc.kind = 'course' ORDER BY tc.created_at, tc.id",
          variables: [Variable<String>(courseId)],
          readsFrom: {_db.tripCosts},
        )
        .get();
    return _withDives(rows);
  }

  /// Every line that pays for a course, for the course list. Their dives are
  /// not read: a course line covers none.
  Future<List<TripCost>> getCourseLines() async {
    final rows = await _db
        .customSelect(
          'SELECT tc.* FROM trip_costs tc WHERE tc.course_id IS NOT NULL '
          "AND tc.kind = 'course' ORDER BY tc.created_at, tc.id",
          readsFrom: {_db.tripCosts},
        )
        .get();
    return [for (final r in rows) fromRow(_db.tripCosts.map(r.data))];
  }

  Future<List<TripCost>> _withDives(List<QueryRow> rows) async {
    final costs = [for (final r in rows) fromRow(_db.tripCosts.map(r.data))];
    final dives = await _links.diveIdsFor([for (final c in costs) c.id]);
    return [
      for (final c in costs) c.copyWith(diveIds: dives[c.id] ?? const []),
    ];
  }

  /// Insert [cost]; an empty id is replaced with a fresh uuid.
  Future<TripCost> create(TripCost cost) async {
    try {
      final id = cost.id.isEmpty ? _uuid.v4() : cost.id;
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.transaction(() async {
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
        if (cost.divesCovered > 0) {
          await _links.setDives(id, cost.diveIds, now: now);
        }
      });
      SyncEventBus.notifyLocalChange();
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

  /// Saves [cost] and the dives on it. A change to its dives alone does not
  /// touch the line, so an edit to the line made elsewhere still lands. A
  /// line that covers no dives lets go of all of them.
  ///
  /// [loaded] is the line as an edit read it when it opened: only what
  /// differs between the two is written, so a field changed since then keeps
  /// its value, and a dive put on or taken off since then its place.
  Future<void> update(TripCost cost, {TripCost? loaded}) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.transaction(() async {
        final before = await (_db.select(
          _db.tripCosts,
        )..where((t) => t.id.equals(cost.id))).getSingleOrNull();
        if (before == null) return;
        final from = _companion(loaded ?? fromRow(before)).toColumns(false);
        final changed = {
          for (final MapEntry(key: column, :value) in _companion(
            cost,
          ).toColumns(false).entries)
            if (value != from[column]) column: value,
        };
        if (changed.isNotEmpty) {
          await (_db.update(
            _db.tripCosts,
          )..where((t) => t.id.equals(cost.id))).write(
            RawValuesInsertable({
              ...changed,
              _db.tripCosts.updatedAt.name: Variable<int>(now),
            }),
          );
          await _markPending(cost.id, now);
        }
        // Read again: what the line covers may have changed elsewhere.
        final saved = await (_db.select(
          _db.tripCosts,
        )..where((t) => t.id.equals(cost.id))).getSingle();
        if (fromRow(saved).divesCovered > 0) {
          await _links.setDives(
            cost.id,
            cost.diveIds,
            loaded: loaded?.diveIds,
            now: now,
          );
        } else {
          await _links.releaseAll([cost.id]);
        }
      });
      SyncEventBus.notifyLocalChange();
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
        await _links.releaseAll([id]);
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
    await _links.releaseAll([for (final row in rows) row.id]);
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

  Future<void> _markPending(String id, int now) =>
      _syncRepository.markRecordPending(
        entityType: 'tripCosts',
        recordId: id,
        localUpdatedAt: now,
      );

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
    divesEach: Value(cost.divesEach),
    courseId: Value(cost.courseId),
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
    divesEach: row.divesEach,
    courseId: row.courseId,
    createdAt: _utc(row.createdAt),
    updatedAt: _utc(row.updatedAt),
  );
}
