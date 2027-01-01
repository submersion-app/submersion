import 'package:drift/drift.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_child_row_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/dive_log/data/services/unmatched_cylinders.dart';
import 'package:submersion/features/dive_log/domain/entities/tank_shared_computers.dart';
import 'package:submersion/features/rules/data/services/rule_applier_support.dart';

const _log = LoggerService('BackupCylinderSweep');

/// The extra cylinders of one computer, by dive.
class BackupCylinderPlan {
  const BackupCylinderPlan({
    this.unused = const {},
    this.withReadings = const {},
  });

  /// Dive id to the cylinders that are only a gas the computer listed.
  final Map<String, List<String>> unused;

  /// Dive id to the cylinders the computer recorded in use: a pressure, a
  /// pressure series or a gas switch goes with them.
  final Map<String, List<String>> withReadings;

  bool get isEmpty => unused.isEmpty && withReadings.isEmpty;

  /// The cylinders to remove, [withReadings] only when asked for.
  Map<String, List<String>> selected({required bool includeReadings}) => {
    for (final id in {
      ...unused.keys,
      if (includeReadings) ...withReadings.keys,
    })
      id: [...?unused[id], if (includeReadings) ...?withReadings[id]],
  };
}

/// How many cylinders on how many dives [selection] holds.
({int cylinders, int dives}) countCylinders(
  Map<String, List<String>> selection,
) => (
  cylinders: selection.values.fold(0, (sum, ids) => sum + ids.length),
  dives: selection.length,
);

/// What a run removed, for its summary and its Undo.
typedef BackupCylinderResult = ({
  int cylinders,
  List<String> diveIds,
  int failedDives,
  String? operationId,
});

/// Removes the cylinders a backup computer added to dives another computer
/// is primary for (issue #6410), as one History entry. They came in with
/// merges made before the computer was marked as a backup.
///
/// A cylinder qualifies when it is this computer's alone, and the dive still
/// has one to breathe from without it. One the diver edited or linked to
/// gear, a trip cylinder or a fill card never does. Each is recorded as
/// removed, so a re-parse does not add it back.
class BackupCylinderSweep {
  BackupCylinderSweep({
    required this.db,
    DiveChildRowRepository? rows,
    void Function(Iterable<String> diveIds) afterDiveWrites =
        refreshAfterRuleWrites,
  }) : _rows = rows ?? DiveChildRowRepository(database: db),
       _afterDiveWrites = afterDiveWrites;

  final AppDatabase db;
  final DiveChildRowRepository _rows;
  final void Function(Iterable<String> diveIds) _afterDiveWrites;

  /// The cylinders [computerId] added.
  Future<BackupCylinderPlan> plan(String computerId) async {
    final candidates = await db
        .customSelect(
          'SELECT DISTINCT d.id FROM dive_tanks t '
          'JOIN dives d ON d.id = t.dive_id '
          'WHERE t.computer_id = ?1 AND d.is_planned = 0 '
          'AND COALESCE((SELECT s.computer_id FROM dive_data_sources s '
          'WHERE s.dive_id = d.id AND s.is_primary = 1 LIMIT 1), '
          "d.computer_id, '') NOT IN ('', ?1)",
          variables: [Variable.withString(computerId)],
          readsFrom: {db.diveTanks, db.dives, db.diveDataSources},
        )
        .map((row) => row.read<String>('id'))
        .get();
    final extraByDive = <String, List<String>>{};
    for (final chunk in seriesIdChunks(candidates)) {
      final byDive = <String, List<DiveTank>>{};
      for (final tank in await (db.select(
        db.diveTanks,
      )..where((t) => t.diveId.isIn(chunk))).get()) {
        (byDive[tank.diveId] ??= []).add(tank);
      }
      for (final MapEntry(key: diveId, value: tanks) in byDive.entries) {
        bool isExtra(DiveTank t) =>
            t.computerId == computerId &&
            (decodeSharedComputerIds(t.sharedComputerIds) ?? const []).isEmpty;
        final keepsOne = tanks.any(
          (t) => !isExtra(t) && TankRole.fromName(t.tankRole).isBreathingGas,
        );
        if (!keepsOne) continue;
        extraByDive[diveId] = [
          for (final t in tanks)
            if (isExtra(t)) t.id,
        ];
      }
    }
    final holds = await cylinderHolds(db, [
      for (final ids in extraByDive.values) ...ids,
    ]);
    Map<String, List<String>> holding(CylinderHold? hold) => {
      for (final MapEntry(key: diveId, value: ids) in extraByDive.entries)
        if (ids.any((id) => holds[id] == hold))
          diveId: [
            for (final id in ids)
              if (holds[id] == hold) id,
          ],
    };
    return BackupCylinderPlan(
      unused: holding(null),
      withReadings: holding(CylinderHold.readings),
    );
  }

  /// Removes [selection], dive id to cylinder ids. A dive that fails is left
  /// whole and counted; the others go on.
  Future<BackupCylinderResult> remove(
    Map<String, List<String>> selection, {
    void Function(int done, int total)? onProgress,
  }) async {
    var cylinders = 0;
    var failedDives = 0;
    String? operationId;
    final changed = <String>[];
    await ChangeLogScope.run(
      db,
      source: ChangeLogSource.manual,
      label: ChangeLogLabels.removeBackupCylinders,
      body: () async {
        operationId = ChangeLogScope.currentOperationId;
        for (final (i, MapEntry(key: diveId, value: ids))
            in selection.entries.indexed) {
          onProgress?.call(i, selection.length);
          try {
            final removed = await db.transaction(() async {
              var n = 0;
              for (final id in ids) {
                if (await _rows.deleteTank(id, recordRemoval: true)) n++;
              }
              return n;
            });
            if (removed == 0) continue;
            cylinders += removed;
            changed.add(diveId);
          } catch (error, stackTrace) {
            failedDives++;
            _log.warning(
              'Could not remove the backup cylinders of dive $diveId',
              error: error,
              stackTrace: stackTrace,
            );
          }
        }
        onProgress?.call(selection.length, selection.length);
      },
    );
    announce(changed);
    return (
      cylinders: cylinders,
      diveIds: changed,
      failedDives: failedDives,
      operationId: operationId,
    );
  }

  /// Refreshes what is derived from [diveIds], after a run or its Undo.
  void announce(List<String> diveIds) {
    if (diveIds.isEmpty) return;
    SyncEventBus.notifyLocalChange();
    _afterDiveWrites(diveIds);
  }
}
