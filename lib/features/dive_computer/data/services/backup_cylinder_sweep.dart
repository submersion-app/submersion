import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_child_row_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/safety_findings_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/dive_log/data/services/starter_cylinder_store.dart';
import 'package:submersion/features/dive_log/data/services/unmatched_cylinders.dart';
import 'package:submersion/features/dive_log/domain/entities/tank_shared_computers.dart';
import 'package:submersion/features/dive_log/domain/services/tank_source_index.dart';
import 'package:submersion/features/rules/data/services/rule_applier_support.dart';

const _log = LoggerService('BackupCylinderSweep');

TankRole _roleOf(DiveTank tank) => TankRole.fromName(tank.tankRole);

/// The extra cylinders of one computer, by dive.
class BackupCylinderPlan {
  const BackupCylinderPlan({
    required this.computerId,
    this.unused = const {},
    this.withReadings = const {},
  });

  /// The computer that added them.
  final String computerId;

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
/// A cylinder qualifies when this computer recorded it and no other can have
/// listed it, and the dive still has one to breathe from without it, a
/// placeholder of the new-dive form not counted. One the diver edited or
/// linked to gear, a trip cylinder or a fill card never does
/// ([cylinderHolds]), nor the one that says which gas this computer was set
/// to ([soleGasOf]). Each is recorded as removed, so a re-parse does not add
/// it back.
class BackupCylinderSweep {
  BackupCylinderSweep({
    required this.db,
    DiveChildRowRepository? rows,
    void Function(Iterable<String> diveIds) afterDiveWrites =
        refreshAfterRuleWrites,
  }) : _rows = rows ?? DiveChildRowRepository(database: db),
       _sync = SyncRepository(database: db),
       _afterDiveWrites = afterDiveWrites;

  final AppDatabase db;
  final DiveChildRowRepository _rows;
  final SyncRepository _sync;
  final void Function(Iterable<String> diveIds) _afterDiveWrites;

  /// The cylinders [computerId] added, on [diveId] alone when given.
  Future<BackupCylinderPlan> plan(String computerId, {String? diveId}) async {
    final candidates = await db
        .customSelect(
          'SELECT DISTINCT d.id FROM dive_tanks t '
          'JOIN dives d ON d.id = t.dive_id '
          'LEFT JOIN dive_data_sources s '
          'ON s.dive_id = d.id AND s.is_primary = 1 '
          'WHERE t.computer_id = ?1 AND d.is_planned = 0 '
          // The primary recording may name no computer, as a file's does.
          "AND COALESCE(s.computer_id, d.computer_id, '') <> ?1 "
          'AND (s.id IS NOT NULL OR d.computer_id IS NOT NULL) '
          // Left out rather than bound to null, which would scan every
          // cylinder for each dive of a run.
          "${diveId == null ? '' : 'AND t.dive_id = ?2'}",
          variables: [
            Variable.withString(computerId),
            if (diveId != null) Variable.withString(diveId),
          ],
          readsFrom: {db.diveTanks, db.dives, db.diveDataSources},
        )
        .map((row) => row.read<String>('id'))
        .get();
    final extraByDive = <String, List<String>>{};
    for (final chunk in seriesIdChunks(candidates)) {
      extraByDive.addAll(await _extrasOf(computerId, chunk));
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
      computerId: computerId,
      unused: holding(null),
      withReadings: holding(CylinderHold.readings),
    );
  }

  /// Dive id to the cylinders of [diveIds] only [computerId] lists, whatever
  /// they hold.
  Future<Map<String, List<String>>> _extrasOf(
    String computerId,
    List<String> diveIds,
  ) async {
    final byDive = <String, List<DiveTank>>{};
    for (final tank in await (db.select(
      db.diveTanks,
    )..where((t) => t.diveId.isIn(diveIds))).get()) {
      (byDive[tank.diveId] ??= []).add(tank);
    }
    final bySource = await computersBySource(db, diveIds);
    final unnamedSources = <String, Set<String>>{};
    for (final source in await (db.select(
      db.diveDataSources,
    )..where((s) => s.diveId.isIn(diveIds) & s.computerId.isNull())).get()) {
      (unnamedSources[source.diveId] ??= {}).add(source.id);
    }
    // Only an unattributed cylinder can be a placeholder, so no dive is read
    // for the many that hold none.
    final placeholders = await untouchedStarterIdsOf([
      for (final MapEntry(key: diveId, value: tanks) in byDive.entries)
        if (tanks.any((t) => t.computerId == null && t.sourceTankIndex == null))
          diveId,
    ]);
    return {
      for (final MapEntry(key: diveId, value: tanks) in byDive.entries)
        diveId: _extrasAmong(
          computerId,
          [
            for (final t in tanks)
              if (!placeholders.contains(t.id)) t,
          ],
          bySource: bySource,
          unnamedSources: unnamedSources[diveId] ?? {},
        ),
    };
  }

  /// The cylinders of one dive, out of [tanks], that only [computerId] lists
  /// and the dive can lose. [bySource] are the computers the recordings name
  /// ([computersBySource]), and [unnamedSources] the dive's that name none.
  List<String> _extrasAmong(
    String computerId,
    List<DiveTank> tanks, {
    required Map<String, String> bySource,
    required Set<String> unnamedSources,
  }) {
    List<String> sharedBy(DiveTank t) =>
        decodeSharedComputerIds(t.sharedComputerIds) ?? const [];

    // A merge records which computers share a cylinder, but cannot for a
    // recording that names none. One merged into the backup's dive may have
    // listed the backup's own cylinder, and added its others behind it; one
    // the backup was merged into holds its cylinders in front.
    final unnamedOrders = [
      for (final t in tanks)
        if (t.computerId == null &&
            (t.sourceId == null || unnamedSources.contains(t.sourceId)))
          t.tankOrder,
    ];
    bool mayBeShared(DiveTank t) =>
        unnamedSources.isNotEmpty &&
        !unnamedOrders.any((order) => order < t.tankOrder);

    // The computer id alone does not say the computer recorded it: a merge
    // stamps it on every cylinder of the dive, one added by hand and one of
    // a third computer too.
    bool isOwn(DiveTank t) =>
        (bySource[t.sourceId] ?? t.computerId) == computerId;
    bool isExtra(DiveTank t) =>
        t.computerId == computerId &&
        isOwn(t) &&
        (t.sourceTankIndex ?? kNoSourceTankIndex) != kNoSourceTankIndex &&
        sharedBy(t).isEmpty &&
        !mayBeShared(t);

    final keepsOne = tanks.any((t) => !isExtra(t) && _roleOf(t).isBreathingGas);
    if (!keepsOne) return const [];
    final extras = tanks.where(isExtra).toList()
      ..sort((a, b) => a.tankOrder.compareTo(b.tankOrder));
    final setGas = soleGasOf(extras, _roleOf);
    final kept =
        setGas != null && _isSetGas(setGas, computerId, tanks, isOwn, isExtra)
        ? setGas.id
        : null;
    return [
      for (final t in extras)
        if (t.id != kept) t.id,
    ];
  }

  /// Whether [candidate], the best of the computer's extras, is the gas it
  /// was set to, and not one of the cylinders it shares with another
  /// computer. Between two of one rank the first it listed is: a shared
  /// cylinder another computer owns keeps that computer's index, so only the
  /// very first is known to come before it.
  static bool _isSetGas(
    DiveTank candidate,
    String computerId,
    List<DiveTank> tanks,
    bool Function(DiveTank) isOwn,
    bool Function(DiveTank) isExtra,
  ) {
    final rank = startingGasRank(_roleOf(candidate))!;
    final index = candidate.sourceTankIndex!;
    return !tanks.any((t) {
      final own = isOwn(t);
      final shares =
          decodeSharedComputerIds(t.sharedComputerIds) ?? const <String>[];
      final isListed = own ? !isExtra(t) : shares.contains(computerId);
      final otherRank = startingGasRank(_roleOf(t));
      if (!isListed || otherRank == null || otherRank > rank) return false;
      if (otherRank < rank) return true;
      final otherIndex = own ? t.sourceTankIndex : null;
      return otherIndex == null ? index > 0 : otherIndex <= index;
    });
  }

  /// Removes [plan]'s cylinders, the ones with readings only with
  /// [includeReadings]. Each dive is judged again as it is removed from, so
  /// a cylinder edited or read since [plan], here or by a sync, stays. A dive
  /// that fails is left whole and counted; the others go on.
  Future<BackupCylinderResult> remove(
    BackupCylinderPlan plan, {
    required bool includeReadings,
    void Function(int done, int total)? onProgress,
  }) async {
    final selection = plan.selected(includeReadings: includeReadings);
    var cylinders = 0;
    var failedDives = 0;
    final entryId = const Uuid().v4();
    final changed = <String>[];
    for (final (i, MapEntry(key: diveId, value: ids))
        in selection.entries.indexed) {
      onProgress?.call(i, selection.length);
      try {
        // One short transaction per dive, all filed under one entry: the
        // log's context is database-wide, so the scope opens and closes
        // inside the transaction and no sync write lands in it.
        final removed = await db.transaction(
          () => ChangeLogScope.run(
            db,
            source: ChangeLogSource.manual,
            label: ChangeLogLabels.removeBackupCylinders,
            reopenId: entryId,
            body: () async {
              final current = (await this.plan(
                plan.computerId,
                diveId: diveId,
              )).selected(includeReadings: includeReadings)[diveId];
              var n = 0;
              for (final id in ids) {
                if (!(current?.contains(id) ?? false)) continue;
                if (await _rows.deleteTank(id, recordRemoval: true)) n++;
              }
              // Graded on the cylinders and switches just removed.
              if (n > 0) {
                await SafetyFindingsRepository.clearReviewForDive(
                  db,
                  _sync,
                  diveId,
                );
              }
              return n;
            },
          ),
        );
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
    announce(changed);
    return (
      cylinders: cylinders,
      diveIds: changed,
      failedDives: failedDives,
      operationId: changed.isEmpty ? null : entryId,
    );
  }

  /// Refreshes what is derived from [diveIds], after a run or its Undo.
  void announce(List<String> diveIds) {
    if (diveIds.isEmpty) return;
    SyncEventBus.notifyLocalChange();
    _afterDiveWrites(diveIds);
  }
}
