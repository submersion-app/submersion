import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/trip_cost_dive_identity.dart';
import 'package:submersion/features/trips/data/trip_cost_dive_sql.dart';

/// The `trip_cost_dives` rows: which dives used a cost line (issue #5959).
///
/// Run the writes inside the caller's transaction. Each stamps the link and
/// nothing else: neither the dive nor the line is re-stamped.
class TripCostDiveLinks {
  TripCostDiveLinks(this._db, this._syncRepository);

  final AppDatabase _db;
  final SyncRepository _syncRepository;

  static const _entityType = 'tripCostDives';

  /// Ids per query, well under SQLite's bound-variable limit.
  static const _chunkSize = 500;

  /// The dives that count on each of [costIds], oldest first. A line with
  /// none has no entry.
  Future<Map<String, List<String>>> diveIdsFor(List<String> costIds) async {
    final result = <String, List<String>>{};
    for (var i = 0; i < costIds.length; i += _chunkSize) {
      final chunk = costIds.skip(i).take(_chunkSize).toList();
      final marks = List.filled(chunk.length, '?').join(', ');
      final rows = await _db
          .customSelect(
            'SELECT tc.id AS cost_id, d.id AS dive_id '
            'FROM trip_cost_dives tcd '
            'JOIN trip_costs tc ON tc.id = tcd.trip_cost_id '
            'JOIN dives d ON d.id = tcd.dive_id '
            'WHERE tc.id IN ($marks) '
            "AND ${countedTripCostDiveSql(cost: 'tc', dive: 'd')} "
            'ORDER BY d.dive_date_time, d.dive_number, d.id',
            variables: [for (final id in chunk) Variable<String>(id)],
            readsFrom: {_db.tripCostDives, _db.tripCosts, _db.dives, _db.trips},
          )
          .get();
      for (final row in rows) {
        result
            .putIfAbsent(row.read<String>('cost_id'), () => [])
            .add(row.read<String>('dive_id'));
      }
    }
    return result;
  }

  /// Makes [diveIds] the dives that count on [costId], taking each from any
  /// line it was on. A link that does not count right now is left alone, and
  /// a dive that would not count on this line stays on the line it is on.
  ///
  /// [loaded] is the dives the change to [diveIds] was made from, when that
  /// was read earlier: only what differs between the two is written, so a
  /// dive put on or taken off the line since stays that way. Without it the
  /// change is made from the dives on the line now.
  Future<void> setDives(
    String costId,
    List<String> diveIds, {
    List<String>? loaded,
    required int now,
  }) async {
    final held = {
      ...?(await diveIdsFor([costId]))[costId],
    };
    final from = loaded?.toSet() ?? held;
    final wanted = diveIds.toSet();
    await _release([
      for (final diveId in held.intersection(from).difference(wanted))
        tripCostDiveId(diveId),
    ]);
    final added = wanted.difference(from).difference(held);
    for (final diveId in await _countable(costId, added.toList())) {
      final id = tripCostDiveId(diveId);
      await _db
          .into(_db.tripCostDives)
          .insertOnConflictUpdate(
            TripCostDivesCompanion.insert(
              id: id,
              tripCostId: costId,
              diveId: diveId,
              createdAt: now,
            ),
          );
      await _syncRepository.removeDeletion(
        entityType: _entityType,
        recordId: id,
      );
      await _syncRepository.markRecordPending(
        entityType: _entityType,
        recordId: id,
        localUpdatedAt: now,
      );
    }
  }

  /// Those of [diveIds] that would count on [costId]: a dive chosen for it
  /// may have been deleted or moved to another trip since.
  Future<List<String>> _countable(String costId, List<String> diveIds) async {
    final found = <String>[];
    for (var i = 0; i < diveIds.length; i += _chunkSize) {
      final chunk = diveIds.skip(i).take(_chunkSize).toList();
      final marks = List.filled(chunk.length, '?').join(', ');
      final rows = await _db
          .customSelect(
            'SELECT d.id AS dive_id FROM trip_costs tc '
            'JOIN dives d ON d.id IN ($marks) '
            'WHERE tc.id = ? '
            "AND ${countedTripCostDiveSql(cost: 'tc', dive: 'd')}",
            variables: [
              for (final id in [...chunk, costId]) Variable<String>(id),
            ],
            readsFrom: {_db.tripCosts, _db.dives, _db.trips},
          )
          .get();
      found.addAll([for (final row in rows) row.read<String>('dive_id')]);
    }
    return found;
  }

  /// Takes every dive off [costIds], counted or not, logging each deletion.
  Future<void> releaseAll(List<String> costIds) async {
    for (var i = 0; i < costIds.length; i += _chunkSize) {
      final chunk = costIds.skip(i).take(_chunkSize).toList();
      final links = await (_db.select(
        _db.tripCostDives,
      )..where((t) => t.tripCostId.isIn(chunk))).get();
      await _release([for (final link in links) link.id]);
    }
  }

  Future<void> _release(List<String> linkIds) async {
    if (linkIds.isEmpty) return;
    for (var i = 0; i < linkIds.length; i += _chunkSize) {
      final chunk = linkIds.skip(i).take(_chunkSize).toList();
      await (_db.delete(
        _db.tripCostDives,
      )..where((t) => t.id.isIn(chunk))).go();
    }
    await _syncRepository.logDeletions(
      entityType: _entityType,
      recordIds: linkIds,
    );
  }
}
