import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/trip_cost_dive_identity.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';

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

  /// The link [links] give a dive with none of its own: the first, in the
  /// order of [foldOrder].
  static TripCostDiveRow? _firstOf(
    List<TripCostDiveRow> links,
    List<String> foldOrder,
  ) {
    for (final diveId in foldOrder) {
      for (final link in links) {
        if (link.diveId == diveId) return link;
      }
    }
    return null;
  }

  /// Gives [toDiveId] the line of the first of [fromDiveIds] on one, unless
  /// it is on one already, and takes those dives off theirs. Call this
  /// before they are deleted.
  Future<void> move({
    required List<String> fromDiveIds,
    required String toDiveId,
    required int now,
  }) async {
    final from = [
      for (final id in fromDiveIds)
        if (id != toDiveId) id,
    ];
    final links = await readLinks(from);
    if (links.isEmpty) return;
    if ((await readLinks([toDiveId])).isEmpty) {
      await _write(
        _firstOf(
          links,
          from,
        )!.copyWith(id: tripCostDiveId(toDiveId), diveId: toDiveId),
        now,
      );
    }
    for (final link in links) {
      await _remove(link.id);
    }
  }

  /// Puts [links], read before a fold onto [keptDiveId] in [foldOrder], back
  /// on their own dives, which must exist again.
  ///
  /// [keptLinksBefore] is the kept dive's link as it was before the undo
  /// touched it. When the kept dive survives ([keptDiveSurvives], a
  /// consolidation's target, whose REPLACE cascades its link away) that link
  /// comes back too, unless it is the one the fold gave it.
  Future<void> restore({
    required List<TripCostDiveRow> links,
    required String keptDiveId,
    required List<String> foldOrder,
    required List<TripCostDiveRow> keptLinksBefore,
    required bool keptDiveSurvives,
    required int now,
  }) async {
    final folded = [
      for (final l in links)
        if (l.diveId != keptDiveId) l,
    ];
    final hadOwn = folded.length < links.length;
    final given = hadOwn ? null : _firstOf(folded, foldOrder);
    final kept = keptLinksBefore.firstOrNull;
    final keptIsTheirs =
        kept != null &&
        keptDiveSurvives &&
        kept.tripCostId != given?.tripCostId;
    if (kept != null && !keptIsTheirs) await _remove(kept.id);
    for (final link in [...folded, if (keptIsTheirs) kept]) {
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
