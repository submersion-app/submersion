import 'package:drift/drift.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_repair/unlinked_dives.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/event_scope_tombstone.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_energy/data/services/departing_watch_energy.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/safety_findings_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_series_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_source_links.dart';
import 'package:submersion/features/dive_log/data/services/hand_set_fields.dart';
import 'package:submersion/features/dive_log/data/services/primary_source_promotion.dart';
import 'package:submersion/features/dive_log/data/services/source_departure_dive_start.dart';
import 'package:submersion/features/dive_log/data/services/source_row_ownership.dart';
import 'package:submersion/features/dive_log/domain/entities/profile_series.dart'
    as series;
import 'package:submersion/features/dive_log/domain/entities/tank_shared_computers.dart';
import 'package:submersion/features/dive_log/domain/services/unreadable_series_exception.dart';
import 'package:submersion/features/trips/data/repositories/trip_date_stretch.dart';

/// What a source removal did, for its Undo.
class SourceRemoval {
  const SourceRemoval({required this.operationId});

  /// The removal's change log entry, which a revert undoes whole. Null with
  /// no database to log to.
  final String? operationId;
}

/// What a batch of source removals did (issue #4574).
class SourceRemovals {
  const SourceRemovals({
    required this.operationId,
    required this.removed,
    required this.failed,
  });

  /// The batch's one change log entry, null when nothing was removed or
  /// there is no database to log to.
  final String? operationId;

  /// The sources that were removed, with their dives.
  final List<({String diveId, String sourceId})> removed;

  /// How many removals threw and were skipped.
  final int failed;
}

/// Removes one data source from a dive with everything it owns: its profile
/// series, pressure series, events, gas switches and the tanks only it uses
/// (issue #4393). The same rows Split moves to a new dive (see
/// [SourceOwnership]), deleted instead. The logbook entry stays.
///
/// When the primary leaves, the earliest remaining source is promoted and
/// the dive starts over on it, as Split does. The removal runs under its own
/// change log operation labelled [ChangeLogLabels.removeSource], which also
/// records the series edits a promotion makes, so one revert restores the
/// dive whole. It always opens its own operation, even inside another scope.
class DiveSourceRemovalService {
  static const _log = LoggerService('DiveSourceRemovalService');
  final _sync = SyncRepository();
  final _profileSeries = ProfileSeriesRepository();
  final _tankSeries = TankPressureSeriesRepository();

  AppDatabase get _db => DatabaseService.instance.database;

  /// Whether [sourceId] shares its dive computer with another source of
  /// [diveId] (a combined split pair, #1045), which [remove] refuses: their
  /// rows cannot be told apart by computer. Lets a caller explain before
  /// asking the diver to confirm.
  Future<bool> sharesComputer({
    required String diveId,
    required String sourceId,
  }) async {
    final sources = await (_db.select(
      _db.diveDataSources,
    )..where((t) => t.diveId.equals(diveId))).get();
    final source = sources.where((s) => s.id == sourceId).firstOrNull;
    return source != null && _sharesComputer(source, sources);
  }

  /// The condition [sharesComputer] reports and [remove] refuses.
  static bool _sharesComputer(
    DiveDataSourcesData source,
    List<DiveDataSourcesData> sources,
  ) =>
      source.computerId != null &&
      sources.any(
        (s) => s.id != source.id && s.computerId == source.computerId,
      );

  /// Throws [ArgumentError] when the source is not on the dive or is its
  /// only source, and [UnreadableSeriesException] when a series of the dive
  /// cannot be decoded (its tank could not be told apart safely).
  Future<SourceRemoval> remove({
    required String diveId,
    required String sourceId,
  }) async {
    String? operationId;
    // run, not bulk: bulk joins a scope already open, and the label is what
    // records the series edits a promotion makes.
    await ChangeLogScope.run(
      DatabaseService.instance.databaseOrNull,
      source: ChangeLogSource.manual,
      label: ChangeLogLabels.removeSource,
      body: () async {
        operationId = ChangeLogScope.currentOperationId;
        await _remove(diveId: diveId, sourceId: sourceId);
      },
    );
    return SourceRemoval(operationId: operationId);
  }

  /// Removes every source of [removals] under one change log operation, so
  /// one revert restores them all (issue #4574). [beforeEach] runs inside
  /// that operation ahead of each removal (the redundant-source cleanup
  /// carries a serial over there). A removal that throws is skipped and
  /// counted in [SourceRemovals.failed]; the others stay.
  Future<SourceRemovals> removeAll(
    List<({String diveId, String sourceId})> removals, {
    Future<void> Function(String diveId, String sourceId)? beforeEach,
    void Function(int done, int total)? onProgress,
  }) async {
    String? operationId;
    final removed = <({String diveId, String sourceId})>[];
    var failed = 0;
    await ChangeLogScope.run(
      DatabaseService.instance.databaseOrNull,
      source: ChangeLogSource.manual,
      label: ChangeLogLabels.removeSource,
      body: () async {
        operationId = ChangeLogScope.currentOperationId;
        for (var i = 0; i < removals.length; i++) {
          onProgress?.call(i, removals.length);
          final r = removals[i];
          try {
            await _db.transaction(() async {
              await beforeEach?.call(r.diveId, r.sourceId);
              await _remove(diveId: r.diveId, sourceId: r.sourceId);
            });
            removed.add(r);
          } catch (error, stackTrace) {
            failed++;
            _log.warning(
              'Could not remove source ${r.sourceId} of dive ${r.diveId}',
              error: error,
              stackTrace: stackTrace,
            );
          }
        }
        onProgress?.call(removals.length, removals.length);
      },
    );
    return SourceRemovals(
      operationId: removed.isEmpty ? null : operationId,
      removed: removed,
      failed: failed,
    );
  }

  /// Whether removing [sourceId] would take any profile series, pressure
  /// series, tank, event or gas switch of [diveId] with it, by the very
  /// rules the removal deletes by ([SourceOwnership]). The redundant-source
  /// cleanup removes only a source for which this is false (issue #4574).
  Future<bool> takesRows({
    required String diveId,
    required String sourceId,
  }) async {
    final source = await (_db.select(
      _db.diveDataSources,
    )..where((t) => t.id.equals(sourceId))).getSingleOrNull();
    if (source == null) return false;
    final ownership = SourceOwnership(source);
    final profiles = await _profileSeries.getSeriesForDive(diveId);
    if (profiles.any(
      (s) =>
          ownership.ownsProfile(s) ||
          (source.computerId == null &&
              s.computerId == null &&
              s.sourceId == source.id),
    )) {
      return true;
    }
    final pressures = await _tankSeries.getSeriesForDive(diveId);
    if (pressures.any(ownership.ownsPressure)) return true;
    final tanks = await (_db.select(
      _db.diveTanks,
    )..where((t) => t.diveId.equals(diveId))).get();
    if (tanks.any((t) => ownership.ownsTank(t) || ownership.sharesTank(t))) {
      return true;
    }
    final events = await (_db.select(
      _db.diveProfileEvents,
    )..where((t) => t.diveId.equals(diveId))).get();
    if (events.any((r) => ownership.ownedByComputer(r.computerId))) {
      return true;
    }
    final switches = await (_db.select(
      _db.gasSwitches,
    )..where((t) => t.diveId.equals(diveId))).get();
    return switches.any((r) => ownership.ownedByComputer(r.computerId));
  }

  Future<void> _remove({
    required String diveId,
    required String sourceId,
  }) async {
    final sources =
        await (_db.select(_db.diveDataSources)
              ..where((t) => t.diveId.equals(diveId))
              ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
            .get();
    final source = sources.where((s) => s.id == sourceId).firstOrNull;
    if (source == null) {
      throw ArgumentError('source $sourceId does not belong to dive $diveId');
    }
    if (sources.length < 2) {
      throw ArgumentError('cannot remove the only source of dive $diveId');
    }
    // Two sources of one computer (a combined split pair, #1045) cannot be
    // told apart by the computer rules, so removing one would take the
    // other's tanks and events with it. Split moves them and can be undone
    // by moving back; a removal deletes, so it refuses.
    if (_sharesComputer(source, sources)) {
      throw ArgumentError(
        'source $sourceId shares its computer with another source of $diveId',
      );
    }
    // As in Split: tank_pressure_series cascades on tank_id, so a series that
    // will not decode is invisible to the reference check and would go with
    // its tank, untombstoned.
    final unreadable = [
      ...await _profileSeries.unreadableSeriesIds([diveId]),
      ...await _tankSeries.unreadableSeriesIds([diveId]),
    ];
    if (unreadable.isNotEmpty) throw UnreadableSeriesException(unreadable);

    final ownership = SourceOwnership(source);
    final now = DateTime.now().millisecondsSinceEpoch;

    await _db.transaction(() async {
      final diveRow = await (_db.select(
        _db.dives,
      )..where((t) => t.id.equals(diveId))).getSingle();
      // Everything is read before the source row goes: source_id is ON
      // DELETE SET NULL on series and tanks, and the rules read it.
      final allProfileSeries = await _profileSeries.getSeriesForDive(diveId);
      final liveEditIds = await _profileSeries.liveEditIds(diveId);
      final allPressureSeries = await _tankSeries.getSeriesForDive(diveId);
      final allTanks = await (_db.select(
        _db.diveTanks,
      )..where((t) => t.diveId.equals(diveId))).get();
      final allEvents = await (_db.select(
        _db.diveProfileEvents,
      )..where((t) => t.diveId.equals(diveId))).get();
      final switchRows = await (_db.select(
        _db.gasSwitches,
      )..where((t) => t.diveId.equals(diveId))).get();

      // The diver's edited profile is their own work, not the source's: it
      // stays to describe the dive (Split carries it to the new dive
      // instead; a removal has nowhere else to put it).
      // A computer-less source's own primary series (one with no computer
      // that names it) goes too: the legacy rule leaves it behind, as Split
      // keeps the dive's profile that way, but a removed file import's
      // profile must not stay on as the dive's and block promotion. Another
      // computer's series that merely names it stays, unlinked below.
      bool ownedBySource(series.ProfileSeries s) =>
          ownership.ownsProfile(s) ||
          (source.computerId == null &&
              s.computerId == null &&
              s.sourceId == source.id);
      final leavingProfiles = allProfileSeries
          .where((s) => ownedBySource(s) && !liveEditIds.contains(s.id))
          .toList();
      final leavingPressures = allPressureSeries
          .where(ownership.ownsPressure)
          .toList();
      final leavingEvents = allEvents
          .where((r) => ownership.ownedByComputer(r.computerId))
          .toList();

      // Membership by id: the domain series compare every sample for ==.
      final leavingPressureIds = {for (final s in leavingPressures) s.id};
      final leavingEventIds = {for (final r in leavingEvents) r.id};
      final leavingProfileIds = {for (final s in leavingProfiles) s.id};

      // What stays on the dive. A tank still needed is one these rows, or
      // a computer that shares it, still use. Judged by what is leaving, not
      // by computer: a file-imported source's own series has no computer and
      // would otherwise read as another computer's.
      final remainingPressures = allPressureSeries
          .where((s) => !leavingPressureIds.contains(s.id))
          .toList();
      final remainingEvents = allEvents
          .where((r) => !leavingEventIds.contains(r.id))
          .toList();
      final remainingSwitches = switchRows
          .where((r) => !ownership.ownedByComputer(r.computerId))
          .toList();
      String? remainingUserOf(DiveTank tank) => [
        for (final s in remainingPressures)
          if (s.tankId == tank.id) s.computerId,
        for (final r in remainingEvents)
          if (r.tankId == tank.id) r.computerId,
        for (final r in remainingSwitches)
          if (r.tankId == tank.id) r.computerId,
      ].nonNulls.firstOrNull;
      bool stillUsed(DiveTank tank) =>
          remainingPressures.any((s) => s.tankId == tank.id) ||
          remainingEvents.any((r) => r.tankId == tank.id) ||
          remainingSwitches.any((r) => r.tankId == tank.id) ||
          (decodeSharedComputerIds(tank.sharedComputerIds)?.isNotEmpty ??
              false);

      final deletedTankIds = <String>[];
      for (final tank in allTanks.where(ownership.ownsTank)) {
        if (stillUsed(tank)) {
          await ownership.handTankToHeir(
            _db,
            _sync,
            tank: tank,
            sources: sources,
            now: now,
            fallbackHeir: remainingUserOf(tank),
          );
        } else {
          deletedTankIds.add(tank.id);
        }
      }
      for (final tank in allTanks.where(ownership.sharesTank)) {
        await ownership.stopSharingTank(_db, _sync, tank: tank, now: now);
      }

      // The source's own gas switches go with it, as Split moves them, plus
      // any switch on a tank that is leaving (the FK would cascade it
      // untombstoned otherwise).
      final leavingSwitches = [
        for (final r in switchRows)
          if (ownership.ownedByComputer(r.computerId) ||
              deletedTankIds.contains(r.tankId))
            r.id,
      ];
      if (leavingSwitches.isNotEmpty) {
        await (_db.delete(
          _db.gasSwitches,
        )..where((t) => t.id.isIn(leavingSwitches))).go();
        await _sync.logDeletions(
          entityType: 'gasSwitches',
          recordIds: leavingSwitches,
        );
      }
      // A pressure series on a deleted tank goes too, whoever recorded it:
      // tankStillNeeded kept every tank another computer's series sits on.
      await _tankSeries.deleteByIds([
        for (final s in allPressureSeries)
          if (leavingPressureIds.contains(s.id) ||
              deletedTankIds.contains(s.tankId))
            s.id,
      ]);
      await _profileSeries.deleteByIds(leavingProfileIds.toList());
      if (leavingEvents.isNotEmpty) {
        await (_db.delete(
          _db.diveProfileEvents,
        )..where((t) => t.id.isIn([for (final r in leavingEvents) r.id]))).go();
        // One scope tombstone for the computer's events (#1926), plus the
        // diver's own events, which no scope reaches (#4109).
        await _sync.logScopedDeletion(
          EventScopeTombstone(diveId: diveId, computerId: source.computerId!),
        );
        final userEvents = [
          for (final r in leavingEvents)
            if (r.source == EventSource.user.name) r.id,
        ];
        if (userEvents.isNotEmpty) {
          await _sync.logDeletions(
            entityType: 'diveProfileEvents',
            recordIds: userEvents,
          );
        }
      }
      if (deletedTankIds.isNotEmpty) {
        await _sync.logDeletions(
          entityType: 'diveTanks',
          recordIds: deletedTankIds,
        );
        await (_db.delete(
          _db.diveTanks,
        )..where((t) => t.id.isIn(deletedTankIds))).go();
      }

      // Rows that stay but still name this source (a tank or series the
      // computer rule gave to another computer) lose the link under a clock
      // of their own, not through the FK's silent SET NULL, which no peer
      // would hear of.
      await clearTankSourceLinks(
        _db,
        _sync,
        (t) => t.sourceId.equals(source.id),
        now: now,
      );
      await _profileSeries.clearSource(source.id, now: now);
      await (_db.delete(
        _db.diveDataSources,
      )..where((t) => t.id.equals(source.id))).go();
      await _sync.logDeletion(
        entityType: 'diveDataSources',
        recordId: source.id,
      );
      await DepartingWatchEnergy(
        _db,
        leaving: source,
        sources: sources,
      ).delete();

      var diveUpdate = DivesCompanion(updatedAt: Value(now));
      if (source.isPrimary) {
        diveUpdate = await promoteAfterPrimaryLeaves(
          db: _db,
          sync: _sync,
          profileSeries: _profileSeries,
          tankSeries: _tankSeries,
          diveId: diveId,
          leaving: source,
          sources: sources,
          diveRow: diveRow,
          liveEditIds: liveEditIds,
          remainingProfileSeries: allProfileSeries.where(
            (s) => !leavingProfileIds.contains(s.id),
          ),
          leavingProfileIds: leavingProfileIds,
          now: now,
        );
      } else if (leavingProfiles.any((s) => s.isPrimary)) {
        // A source that is not primary can still have live samples (each
        // segment of a combined dive). The stored review graded them, and
        // they are gone, as a promotion's own clear says for the primary.
        await SafetyFindingsRepository.clearReviewForDive(_db, _sync, diveId);
      }
      await (_db.update(
        _db.dives,
      )..where((t) => t.id.equals(diveId))).write(diveUpdate);
      // A value the promotion refreshed from the next source is no longer
      // the one the diver set, so its mark goes, as Split does (#4909).
      await carryHandSetMarks(_db, diveId, [diveRow]);
      await _sync.markRecordPending(
        entityType: 'dives',
        recordId: diveId,
        localUpdatedAt: now,
      );
      await repairStartAfterSourceLeft(_db, diveId);
      await leaveUnlinkedDivesToNextOpen(_db, [diveId]);
      // A promoted source that starts the dive on another day takes its
      // trip along, as the dive editor's Save does.
      await stretchTripForMovedDive(_db, _sync, before: diveRow, now: now);
    });

    SyncEventBus.notifyLocalChange();
  }
}
