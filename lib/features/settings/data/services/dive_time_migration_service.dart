import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/data_quality/data/services/quality_scan_service.dart';
import 'package:submersion/features/dive_log/data/services/derived_metrics_scheduler.dart';
import 'package:submersion/features/dive_log/data/services/dive_clock_shift.dart';
import 'package:submersion/features/equipment/data/services/sensor_summary_scheduler.dart';
import 'package:submersion/features/pre_dive/data/services/checklist_dive_linker.dart';

/// Lightweight DTO for the bulk-fix preview (avoids requiring all Dive fields).
class DiveTimePreview {
  const DiveTimePreview({
    required this.id,
    required this.dateTime,
    this.diveNumber,
    this.siteName,
  });

  final String id;
  final DateTime dateTime;
  final int? diveNumber;
  final String? siteName;
}

class DiveTimeMigrationService {
  /// [checklistLinker] relinks checklist runs against a moved start, and
  /// [scheduleRefresh] queues the moved dives' rescan; tests pass their own.
  DiveTimeMigrationService(
    this._db, {
    ChecklistDiveLinker? checklistLinker,
    @visibleForTesting
    void Function(Iterable<String> diveIds) scheduleRefresh = _refreshMoved,
  }) : _checklistLinker = checklistLinker,
       _scheduleRefresh = scheduleRefresh;

  final AppDatabase _db;
  final ChecklistDiveLinker? _checklistLinker;
  final void Function(Iterable<String> diveIds) _scheduleRefresh;

  /// The moved dives' findings are found again, so an open clock_offset
  /// finding does not offer the same shift twice, and their sensor
  /// summaries and derived metrics are rebuilt, as the inbox's own time
  /// shift queues them.
  static void _refreshMoved(Iterable<String> diveIds) {
    scheduleQualityScan(diveIds);
    scheduleSensorSummaryRefresh(diveIds, force: true);
    scheduleDerivedMetricsRefresh(diveIds, force: true);
  }

  /// Compute a shifted epoch by the given number of hours.
  static int computeShiftedEpoch(int epochMs, int hours) {
    return epochMs + (hours * 3600 * 1000);
  }

  /// Get dives matching a date range for the bulk-fix preview.
  Future<List<DiveTimePreview>> getDivesForPreview({
    DateTime? rangeStart,
    DateTime? rangeEnd,
  }) async {
    final query = _db.select(_db.dives);
    if (rangeStart != null) {
      query.where(
        (t) => t.diveDateTime.isBiggerOrEqualValue(
          rangeStart.millisecondsSinceEpoch,
        ),
      );
    }
    if (rangeEnd != null) {
      query.where(
        (t) => t.diveDateTime.isSmallerOrEqualValue(
          rangeEnd.millisecondsSinceEpoch,
        ),
      );
    }
    query.orderBy([(t) => OrderingTerm.desc(t.diveDateTime)]);
    final rows = await query.get();
    return rows
        .map(
          (row) => DiveTimePreview(
            id: row.id,
            dateTime: DateTime.fromMillisecondsSinceEpoch(
              row.diveDateTime,
              isUtc: true,
            ),
            diveNumber: row.diveNumber,
          ),
        )
        .toList();
  }

  /// Apply an hour offset to the specified dive IDs.
  /// Uses Drift's typed update API to avoid SQL injection.
  ///
  /// Each dive's primary source moves with it: it is the recording the
  /// logbook mirrors, and left behind, a later Set primary would copy its
  /// old window back over the fix (#3655). Every moved row is marked
  /// pending so the fix reaches the diver's other devices. A dive moved to
  /// another day stretches its trip, as a resync does; then its checklist
  /// runs are relinked and its derived state is queued again.
  ///
  /// The move is one bulk edit, its Change Log entry opened and closed
  /// inside the write's transaction: the log's context is database-wide,
  /// so no other writer, such as a sync apply, can be filed under it.
  /// Returns that entry, for what else follows from the move; null when
  /// nothing was moved.
  Future<String?> applyOffset({
    required List<String> diveIds,
    required int hours,
  }) async {
    if (diveIds.isEmpty || hours == 0) return null;
    final offsetMs = hours * 3600 * 1000;
    final sync = SyncRepository(database: _db);
    final moved = <Dive>[];

    Future<void> shiftRows(List<String> ids, Duration _) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final id in ids) {
        final row = await (_db.select(
          _db.dives,
        )..where((t) => t.id.equals(id))).getSingleOrNull();
        if (row == null) continue;
        final shifted = row.copyWith(
          diveDateTime: row.diveDateTime + offsetMs,
          entryTime: Value(
            row.entryTime != null ? row.entryTime! + offsetMs : null,
          ),
          exitTime: Value(
            row.exitTime != null ? row.exitTime! + offsetMs : null,
          ),
        );
        await (_db.update(_db.dives)..where((t) => t.id.equals(id))).write(
          DivesCompanion(
            diveDateTime: Value(shifted.diveDateTime),
            entryTime: Value(shifted.entryTime),
            exitTime: Value(shifted.exitTime),
            updatedAt: Value(now),
          ),
        );
        await sync.markRecordPending(
          entityType: 'dives',
          recordId: id,
          localUpdatedAt: now,
        );
        moved.add(shifted);
      }
    }

    final operationId = await _db.transaction(
      () => ChangeLogScope.bulk(
        _db,
        label: ChangeLogLabels.bulkEdit,
        body: () async {
          await shiftDiveClocks(
            _db,
            diveIds: diveIds,
            offset: Duration(hours: hours),
            shiftDiveRows: shiftRows,
          );
          return ChangeLogScope.currentOperationId;
        },
      ),
    );
    SyncEventBus.notifyLocalChange();
    if (moved.isEmpty) return null;

    // Checklist runs were linked against the old start; link them again
    // against the moved one, as the Apple Watch time repair does.
    // Best-effort, as on import. Filed under the move's entry, reopened in
    // a transaction of its own, so reverting the move takes these back too.
    final linker = _checklistLinker ?? ChecklistDiveLinker();
    await _db.transaction(
      () => ChangeLogScope.bulk(
        _db,
        label: ChangeLogLabels.bulkEdit,
        reopenId: operationId,
        body: () async {
          for (final dive in moved) {
            await linker.autoLinkForDive(
              diveId: dive.id,
              diverId: dive.diverId,
              diveStart: wallClockUtcFromMillis(
                dive.entryTime ?? dive.diveDateTime,
              ),
            );
          }
        },
      ),
    );
    _scheduleRefresh([for (final dive in moved) dive.id]);
    return operationId;
  }
}
