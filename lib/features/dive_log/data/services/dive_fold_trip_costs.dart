import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/trip_cost_dive_identity.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/trips/data/trip_cost_dive_sql.dart';

/// Keeps the trip cost line a folded dive used with the dive a combine or a
/// consolidation leaves standing, and puts it back on undo (issue #5959).
///
/// A link (`trip_cost_dives`) cascades with its dive and leaves no
/// tombstone, so without this a combined dive would fall off its package.
class DiveFoldTripCosts {
  DiveFoldTripCosts(this._db, this._sync);

  final AppDatabase _db;
  final SyncRepository _sync;

  static const _entityType = 'tripCostDives';

  Future<List<TripCostDiveRow>> readLinks(List<String> diveIds) async => [
    for (final chunk in seriesIdChunks(diveIds.toSet().toList()))
      ...await (_db.select(
        _db.tripCostDives,
      )..where((t) => t.diveId.isIn(chunk))).get(),
  ];

  /// The first of [links] whose line counts [diveId], or the first of all
  /// when none does. A dive that changed trip keeps a link that no longer
  /// counts, which must not stand in the way of one that does.
  Future<TripCostDiveRow> _pick(
    List<TripCostDiveRow> links,
    String diveId,
  ) async {
    final counting = <String>{};
    for (final chunk in seriesIdChunks(
      {for (final link in links) link.tripCostId}.toList(),
    )) {
      final marks = List.filled(chunk.length, '?').join(', ');
      final rows = await _db
          .customSelect(
            'SELECT tc.id FROM trip_costs tc JOIN dives d ON d.id = ? '
            'WHERE tc.id IN ($marks) '
            "AND ${countedTripCostDiveSql(cost: 'tc', dive: 'd')}",
            variables: [
              Variable.withString(diveId),
              for (final id in chunk) Variable.withString(id),
            ],
          )
          .get();
      counting.addAll([for (final row in rows) row.read<String>('id')]);
    }
    return links.firstWhere(
      (link) => counting.contains(link.tripCostId),
      orElse: () => links.first,
    );
  }

  /// Leaves [toDiveId] on one line and takes [fromDiveIds] off theirs: its
  /// own line, or that of the first of [fromDiveIds] on one, a line that
  /// counts it going first ([_pick]). Call this before they are deleted.
  Future<void> move({
    required List<String> fromDiveIds,
    required String toDiveId,
    required int now,
  }) async {
    final linkOf = {
      for (final link in await readLinks([toDiveId, ...fromDiveIds]))
        link.diveId: link,
    };
    final own = linkOf[toDiveId];
    final folded = [
      for (final id in fromDiveIds)
        if (id != toDiveId) ?linkOf[id],
    ];
    if (folded.isEmpty) return;
    final picked = await _pick([?own, ...folded], toDiveId);
    if (picked != own) {
      await _write(
        picked.copyWith(id: tripCostDiveId(toDiveId), diveId: toDiveId),
        now,
      );
    }
    for (final link in folded) {
      await _remove(link.id);
    }
  }

  /// Puts [links], read before a fold onto [keptDiveId], back on their own
  /// dives, which must exist again.
  ///
  /// [keptLinksBefore] is the kept dive's link as it was before the undo
  /// touched it. When the kept dive survives ([keptDiveSurvives], a
  /// consolidation's target, whose REPLACE cascades its link away) that link
  /// comes back too. If it is the one the fold gave it, the kept dive's own
  /// from before the fold comes back in its place, if it had one.
  Future<void> restore({
    required List<TripCostDiveRow> links,
    required String keptDiveId,
    required List<TripCostDiveRow> keptLinksBefore,
    required bool keptDiveSurvives,
    required int now,
  }) async {
    final folded = [
      for (final l in links)
        if (l.diveId != keptDiveId) l,
    ];
    final own = links.where((l) => l.diveId == keptDiveId).firstOrNull;
    final kept = keptLinksBefore.firstOrNull;
    // The fold copies a link whole, its creation time too; one the diver
    // makes has its own.
    final given =
        kept != null &&
        folded.any(
          (l) =>
              l.tripCostId == kept.tripCostId && l.createdAt == kept.createdAt,
        );
    final back = kept == null || !keptDiveSurvives
        ? null
        : given
        ? own
        : kept;
    if (kept != null && back == null) await _remove(kept.id);
    for (final link in [...folded, ?back]) {
      if (await _exists(_db.dives, link.diveId) &&
          await _exists(_db.tripCosts, link.tripCostId)) {
        await _write(link, now);
      }
    }
  }

  Future<void> _write(TripCostDiveRow link, int now) async {
    await _db.into(_db.tripCostDives).insertOnConflictUpdate(link);
    // Ids are deterministic: an earlier fold or undo may have tombstoned
    // this one, and the tombstone would delete it on peers.
    await _sync.removeDeletion(entityType: _entityType, recordId: link.id);
    await _sync.markRecordPending(
      entityType: _entityType,
      recordId: link.id,
      localUpdatedAt: now,
    );
  }

  /// Tombstoned even when already gone: a dive delete's cascade logs none.
  Future<void> _remove(String linkId) async {
    await (_db.delete(
      _db.tripCostDives,
    )..where((t) => t.id.equals(linkId))).go();
    await _sync.logDeletion(entityType: _entityType, recordId: linkId);
  }

  Future<bool> _exists(TableInfo table, String id) async =>
      (await _db
              .customSelect(
                'SELECT 1 FROM ${table.actualTableName} WHERE id = ? LIMIT 1',
                variables: [Variable.withString(id)],
                readsFrom: {table},
              )
              .get())
          .isNotEmpty;
}
