import 'dart:math' as math;

import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';

/// A record that points at a dive, as it stood when read.
class DiveLinkedRow {
  const DiveLinkedRow({
    required this.entityType,
    required this.id,
    required this.diveId,
  });

  final String entityType;
  final String id;
  final String diveId;
}

/// Keeps the records that merely point at a dive with the dive a consolidate
/// or merge leaves standing (issue #3918).
///
/// Each of these outlives a deleted dive on purpose (`dive_id` is ON DELETE
/// SET NULL), which is right for an intentional delete but silently unlinks
/// them when the dive was folded into another. Routes have the same link but
/// also a primary role and an owner, so they go through
/// `NavTrackRepository.moveLinks`; media and documents have their own moves.
class DiveFoldLinks {
  final _sync = SyncRepository();

  AppDatabase get _db => DatabaseService.instance.database;

  Map<String, TableInfo> get _tables => {
    'diveCenterGearNotes': _db.diveCenterGearNotes,
    'manualPressureObservations': _db.manualPressureObservations,
    'equipmentObservations': _db.equipmentObservations,
    'incidents': _db.incidents,
    'preDiveSessions': _db.preDiveSessions,
  };

  /// Every record linked to [diveIds].
  Future<List<DiveLinkedRow>> read(List<String> diveIds) async {
    final rows = <DiveLinkedRow>[];
    final ids = diveIds.toSet().toList();
    for (final MapEntry(key: entityType, value: table) in _tables.entries) {
      for (final chunk in seriesIdChunks(ids)) {
        final found = await _db
            .customSelect(
              'SELECT id, dive_id FROM ${table.actualTableName} WHERE dive_id '
              'IN (${List.filled(chunk.length, '?').join(', ')})',
              variables: [for (final id in chunk) Variable.withString(id)],
              readsFrom: {table},
            )
            .get();
        rows.addAll(
          found.map(
            (row) => DiveLinkedRow(
              entityType: entityType,
              id: row.read<String>('id'),
              diveId: row.read<String>('dive_id'),
            ),
          ),
        );
      }
    }
    return rows;
  }

  /// Moves every record linked to [fromDiveIds] onto [toDiveId]. Call this
  /// before those dives are deleted.
  Future<void> move({
    required List<String> fromDiveIds,
    required String toDiveId,
    required int now,
  }) async {
    final rows = await read(fromDiveIds);
    await _write([
      for (final row in rows)
        DiveLinkedRow(entityType: row.entityType, id: row.id, diveId: toDiveId),
    ], now: now);
  }

  /// Writes each of [rows] back to the dive it names, which must exist. A
  /// record deleted since it was read stays deleted.
  Future<void> restore(List<DiveLinkedRow> rows, {required int now}) =>
      _write(rows, now: now);

  Future<void> _write(List<DiveLinkedRow> rows, {required int now}) async {
    final tables = _tables;
    for (final row in rows) {
      final table = tables[row.entityType]!;
      final changed = await _db.customUpdate(
        'UPDATE ${table.actualTableName} SET dive_id = ?, updated_at = ? '
        'WHERE id = ?',
        variables: [
          Variable.withString(row.diveId),
          Variable.withInt(now),
          Variable.withString(row.id),
        ],
        updates: {table},
      );
      if (changed == 0) continue;
      await _sync.markRecordPending(
        entityType: row.entityType,
        recordId: row.id,
        localUpdatedAt: now,
      );
    }
  }
}

/// Keeps the Dive Lab scenarios of the dives a merge or combine folds with
/// the dive it leaves standing, and puts them back on undo.
///
/// A scenario's `dive_id` cascades on delete, so a folded dive's scenarios
/// would otherwise go with it. Its branch point is runtime on that dive's
/// profile, which the fold re-bases onto the combined timeline, so it moves
/// by the same offset as the dive's sightings, never before the start
/// (issue #5092). Scenarios sync like dive plans, so every row moved or put
/// back is staged with a fresh clock.
class DiveScenarioFold {
  final _sync = SyncRepository();

  AppDatabase get _db => DatabaseService.instance.database;

  /// Every scenario of [diveIds].
  Future<List<DiveScenario>> read(List<String> diveIds) => (_db.select(
    _db.diveScenarios,
  )..where((t) => t.diveId.isIn(diveIds.toSet().toList()))).get();

  /// Moves the scenarios of each dive in [offsets] onto [toDiveId], shifting
  /// its branch point by that dive's offset on the combined timeline. Call
  /// this before those dives are deleted.
  Future<void> move({
    required Map<String, int> offsets,
    required String toDiveId,
    required int now,
  }) async {
    for (final row in await read(offsets.keys.toList())) {
      final offset = offsets[row.diveId] ?? 0;
      await _write(
        row.copyWith(
          diveId: toDiveId,
          branchSeconds: math.max(0, row.branchSeconds + offset),
          updatedAt: now,
        ),
        now: now,
      );
    }
  }

  /// Puts each of [captured] back on the dive it had, as it stands now in
  /// [current], the scenarios read off the dive that received them before
  /// the undo touched it. A scenario deleted since stays deleted, and every
  /// edit made since is kept: a branch point the diver moved on the combined
  /// timeline goes back by the fold's offset for its dive ([offsets]), and
  /// one they did not touch returns exactly where it was. One the fold left
  /// where it was (the kept dive's own), or one added since, stays on
  /// [survivingDiveId] as it stands, or goes with the dive when none
  /// survives.
  Future<void> restore({
    required List<DiveScenario> captured,
    required List<DiveScenario> current,
    required String? survivingDiveId,
    required Map<String, int> offsets,
    required int now,
  }) async {
    final before = {for (final r in captured) r.id: r};
    for (final row in current) {
      final was = before[row.id];
      if (was == null || was.diveId == row.diveId) {
        if (row.diveId != survivingDiveId) continue;
        await _write(row, now: now, replace: true);
        continue;
      }
      final offset = offsets[was.diveId] ?? 0;
      final foldBranch = math.max(0, was.branchSeconds + offset);
      await _write(
        row.copyWith(
          diveId: was.diveId,
          branchSeconds: row.branchSeconds == foldBranch
              ? was.branchSeconds
              : math.max(0, row.branchSeconds - offset),
          updatedAt: now,
        ),
        now: now,
        replace: true,
      );
    }
  }

  /// Writes [row] and stages it for sync. [replace] inserts it whole, for a
  /// row the undo's dive delete or replace may have cascaded away.
  Future<void> _write(
    DiveScenario row, {
    required int now,
    bool replace = false,
  }) async {
    if (replace) {
      await _db
          .into(_db.diveScenarios)
          .insert(row.toCompanion(false), mode: InsertMode.insertOrReplace);
    } else {
      await (_db.update(
        _db.diveScenarios,
      )..where((t) => t.id.equals(row.id))).write(
        DiveScenariosCompanion(
          diveId: Value(row.diveId),
          branchSeconds: Value(row.branchSeconds),
          updatedAt: Value(row.updatedAt),
        ),
      );
    }
    await _sync.markRecordPending(
      entityType: 'diveScenarios',
      recordId: row.id,
      localUpdatedAt: now,
    );
  }
}
