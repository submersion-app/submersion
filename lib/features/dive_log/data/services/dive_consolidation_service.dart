import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/features/dive_log/data/repositories/fill_card_links.dart';
import 'package:submersion/features/dive_log/data/services/cylinder_hand_set_fields.dart';
import 'package:submersion/features/dive_log/data/services/hand_set_fields.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/media/data/repositories/media_dive_relink.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_repair/unlinked_dives.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/courses/data/dive_course_links.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_series_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_source_links.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/data/services/consolidation_copy_matcher.dart';
import 'package:submersion/features/dive_log/data/services/consolidation_sighting_times.dart';
import 'package:submersion/features/dive_log/data/services/dive_consolidation_field_fill.dart';
import 'package:submersion/features/dive_log/data/services/unmatched_cylinders.dart';
import 'package:submersion/features/dive_log/data/services/user_event_preservation.dart';
import 'package:submersion/features/dive_log/domain/services/annotation_links.dart';
import 'package:submersion/features/dive_log/data/services/dive_fold_credits.dart';
import 'package:submersion/features/dive_log/data/services/dive_fold_findings.dart';
import 'package:submersion/features/dive_log/data/services/dive_fold_trip_costs.dart';
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';
import 'package:submersion/features/dive_log/data/services/dive_fold_links.dart';
import 'package:submersion/features/dive_log/data/services/dive_merge_snapshot.dart';
import 'package:submersion/features/dive_log/domain/services/dive_consolidation_builder.dart';
import 'package:submersion/features/dive_log/domain/services/profile_alignment.dart';
import 'package:submersion/features/dive_log/domain/services/tank_source_index.dart';
import 'package:submersion/features/dive_log/domain/services/unreadable_series_exception.dart';
import 'package:submersion/features/dive_log/domain/entities/tank_shared_computers.dart';
import 'package:submersion/features/dive_roles/data/repositories/dive_role_link_repository.dart';
import 'package:submersion/features/dive_roles/domain/services/dive_role_set.dart';
import 'package:submersion/features/documents/data/repositories/document_repository.dart';
import 'package:submersion/features/documents/domain/entities/document.dart';
import 'package:submersion/features/nav_track/data/repositories/nav_track_repository.dart';
import 'package:submersion/features/dive_log/data/services/merged_tank_serial_fill.dart';
import 'package:submersion/features/dive_log/data/services/starter_cylinder_store.dart';
import 'package:submersion/features/transmitters/data/services/transmitter_auto_registrar.dart';

/// Result of a successful consolidation: the target dive id plus the
/// pre-consolidation snapshot needed to undo it.
class DiveConsolidationOutcome {
  const DiveConsolidationOutcome({
    required this.targetDiveId,
    required this.snapshot,
  });
  final String targetDiveId;
  final DiveMergeSnapshot snapshot;
}

/// Folds one or more secondary dive-computer downloads into an existing
/// target dive as additional computer sources (multi-computer
/// consolidation). Mirrors the DiveMergeService shape: snapshot -> one
/// transaction -> one SyncEventBus notify.
///
/// Unlike DiveMergeService.apply, the target dive is MODIFIED in place (its
/// row is never re-created), and the secondaries are folded into it and
/// tombstoned. A consolidation can be applied repeatedly onto the same
/// target -- each pass unions in another computer's data sources rather
/// than nesting.
class DiveConsolidationService {
  DiveConsolidationService(this._diveRepo);

  final DiveRepository _diveRepo;

  final _uuid = const Uuid();
  final _builder = const DiveConsolidationBuilder();
  final _sync = SyncRepository();
  final _roleLinks = DiveRoleLinkRepository();
  final _profileSeries = ProfileSeriesRepository();
  final _tankSeries = TankPressureSeriesRepository();
  final _navTracks = NavTrackRepository();
  final _foldLinks = DiveFoldLinks();
  final _scenarios = DiveScenarioFold();

  AppDatabase get _db => DatabaseService.instance.database;

  /// Folds [secondaryDiveIds] into [targetDiveId] as additional computer
  /// sources. Throws [ArgumentError] (with the ConsolidationInvalidReason in
  /// the message) when the selection cannot be consolidated. All-or-nothing:
  /// nothing is written to the DB if validation fails.
  ///
  /// [alignment] null requires every secondary to overlap the target in
  /// time. With a mode, a secondary that does not is placed by that mode
  /// (#552); see [DiveConsolidationBuilder.build]. [placements] puts the
  /// secondaries it names where the caller knows they belong; see
  /// [DiveConsolidationBuilder.classify].
  ///
  /// When another dive of the fold brings a dive computer's cylinders, a
  /// cylinder the new-dive form added and the diver never touched, merged
  /// with none of the other dive's, is a placeholder and goes (issue
  /// #5798), the target's and a secondary's alike.
  ///
  /// [leaveOutTankIds] are the secondaries' cylinders the diver chose not to
  /// add (issue #6410); one that merged into a target cylinder is not added
  /// anyway. Null leaves the choice to each computer's backup setting
  /// ([UnmatchedCylinder.leftOutByDefault]), which [treatAsBackup] overrides
  /// for this merge. A cylinder left out is recorded
  /// as removed, so a re-parse does not add it back. None is left out when
  /// the target would be left with no cylinder to breathe from.
  Future<DiveConsolidationOutcome> apply({
    required String targetDiveId,
    required List<String> secondaryDiveIds,
    ConsolidationAlignment? alignment,
    Map<String, int> placements = const {},
    Set<String>? leaveOutTankIds,
    bool? treatAsBackup,
  }) => _applyInner(
    targetDiveId: targetDiveId,
    secondaryDiveIds: secondaryDiveIds,
    alignment: alignment,
    placements: placements,
    leaveOutTankIds: leaveOutTankIds,
    treatAsBackup: treatAsBackup,
  );

  /// The cylinders [plan] would add to [targetDiveId] that match none there,
  /// for the diver to choose from.
  Future<List<UnmatchedCylinder>> unmatchedCylinders(
    DiveConsolidationPlan plan,
  ) async => unmatchedCylindersOf(
    _db,
    plan,
    // As [apply] sees it: a placeholder it takes away is no cylinder.
    removedTankIds: await unclaimedStarterIdsOfFold(plan),
  );

  /// Runs [body] in one transaction filed under one change log entry
  /// labelled [label], or under [reopenId] when given, and returns the
  /// entry's id. The log's context is database-wide, so the entry is opened
  /// and closed inside the transaction, as a re-parse's is: no other writer,
  /// such as a sync apply, can be filed under it, nor it under theirs.
  Future<String?> _inEntry(
    String label,
    Future<void> Function() body, {
    String? reopenId,
  }) => _db.transaction(
    () => ChangeLogScope.bulk(
      _db,
      label: label,
      reopenId: reopenId,
      body: () async {
        await body();
        return ChangeLogScope.currentOperationId;
      },
    ),
  );

  Future<DiveConsolidationOutcome> _applyInner({
    required String targetDiveId,
    required List<String> secondaryDiveIds,
    ConsolidationAlignment? alignment,
    required Map<String, int> placements,
    Set<String>? leaveOutTankIds,
    bool? treatAsBackup,
  }) async {
    final allIds = [targetDiveId, ...secondaryDiveIds];
    // Every series this operation will carry across has to decode: it
    // re-bases the samples onto the merged timeline and then deletes the
    // dives that hold them, and reads answer an unreadable blob with null,
    // so one would be dropped on the way through and then deleted with its
    // dive. Checked before anything is written.
    final unreadable = [
      ...await _profileSeries.unreadableSeriesIds(allIds),
      ...await _tankSeries.unreadableSeriesIds(allIds),
    ];
    if (unreadable.isNotEmpty) throw UnreadableSeriesException(unreadable);

    final dives = await _diveRepo.getDivesByIds(allIds);

    // classify() silently falls back to the earliest dive if primaryDiveId
    // matches nothing in the loaded selection, so the service must validate
    // the target id itself before handing off to the builder.
    if (!dives.any((d) => d.id == targetDiveId)) {
      throw ArgumentError('targetDiveId not in selection');
    }

    // Rejected here with the reason first, like the FK guard below, so
    // callers can map the message: build() would throw a generic one.
    final classification = _builder.classify(
      dives,
      primaryDiveId: targetDiveId,
      alignment: alignment,
      placements: placements,
    );
    if (classification is ConsolidationInvalid) {
      throw ArgumentError(
        '${classification.reason.name}: selection cannot be consolidated',
      );
    }
    final plan = _builder.build(
      dives,
      primaryDiveId: targetDiveId,
      alignment: alignment,
      placements: placements,
      classified: classification,
    );
    final snapshot = await DiveMergeSnapshot.capture(
      _db,
      allIds,
      targetDiveId,
      foldedDives: {
        for (final id in secondaryDiveIds) id: plan.offsetsSeconds[id] ?? 0,
      },
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    final nowDt = DateTime.now();

    // Raw rows for columns the domain entity does not carry.
    final targetRow = snapshot.diveRows.firstWhere((r) => r.id == targetDiveId);
    // Service-level same-computer guard on the FK itself (the builder can
    // only see serials).
    for (final id in secondaryDiveIds) {
      // An exact copy of a stretch of the target is the one same-computer
      // record the builder lets through; the FK is checked for the rest.
      if (plan.duplicateIds.contains(id)) continue;
      final row = snapshot.diveRows.firstWhere((r) => r.id == id);
      if (row.computerId != null && row.computerId == targetRow.computerId) {
        throw ArgumentError('sameComputer: $id shares ${row.computerId}');
      }
    }

    final foldedEventIds = <String, String>{}; // old event id -> id on target
    // What the target already holds of the stretch an exact copy repeats:
    // its pressure series, read before anything is written.
    final targetTankSeries = plan.duplicateIds.isEmpty
        ? null
        : await _tankSeries.getSeriesForDive(targetDiveId);
    final operationId = await _inEntry(ChangeLogLabels.merge, () async {
      // Before the attribution below gives the placeholder a source.
      final starterIds = await unclaimedStarterIdsOfFold(
        plan,
        among: {for (final r in snapshot.tankRows) r.id},
      );
      // Read before anything is written, from the secondaries as they are.
      final leftOutIds = {
        for (final u in await unmatchedCylindersOf(
          _db,
          plan,
          removedTankIds: starterIds,
          treatAsBackup: treatAsBackup,
        ))
          if (leaveOutTankIds?.contains(u.tankId) ?? u.leftOutByDefault)
            u.tankId,
      };
      final leftOut = <RemovedCylinder>[];
      await deleteStarterCylinders(_db, starterIds);
      final keptTankRows = [
        for (final r in snapshot.tankRows)
          if (!starterIds.contains(r.id)) r,
      ];
      await _diveRepo.backfillPrimaryDataSource(targetDiveId);
      // Read before the attribution below, which gives a cylinder the diver
      // added by hand the target's only source too.
      final readingTankIds = await _readingTankIds(targetDiveId);

      // A target with a single source owns its unattributed pressure series
      // through it. Attributed before the secondaries' series join them,
      // since after that nothing tells the two apart (issue #2440). A target
      // already holding several sources is left alone, like the v232
      // backfill: its unattributed series could belong to any of them.
      final targetSources = await (_db.select(
        _db.diveDataSources,
      )..where((s) => s.diveId.equals(targetDiveId))).get();
      if (targetSources.length == 1) {
        await _tankSeries.stampSourceWhereNull(
          targetDiveId,
          targetSources.single.id,
          now: now,
        );
      }
      // Its tanks too, for the same reason (issue #2716): once the
      // secondaries' copies join them, two sources that name no computer
      // leave nothing else to tell one cylinder's copies apart.
      await attributeTankSources(_db, _sync, targetDiveId, now: now);

      // First consolidation: stamp the target's own children with the
      // primary computer so null stays reserved for manual entries.
      if (targetRow.computerId != null) {
        // Only the reading's cylinders: one the diver added by hand is a
        // manual entry, and once it names the computer Remove source and
        // Split take it with that computer's reading.
        //
        // With a fresh clock, like the events below: a peer's newer copy of
        // the tank, still without a computer, would otherwise clear it
        // (#2644).
        await (_db.update(_db.diveTanks)..where(
              (t) =>
                  t.diveId.equals(targetDiveId) &
                  t.computerId.isNull() &
                  t.id.isIn(readingTankIds),
            ))
            .write(
              DiveTanksCompanion(
                computerId: Value(targetRow.computerId),
                hlc: Value(await _sync.issueRowClock()),
              ),
            );
        await _tankSeries.stampComputerWhereNull(
          targetDiveId,
          targetRow.computerId!,
          now: now,
        );
        // With a fresh clock: stamping moves these events into any scope
        // tombstone the computer already has on this dive (#1926), and with
        // their old clocks a relayed copy of that scope would delete them.
        // Not the diver's own events (#4109): a computer that owned them
        // could take them away from the Notes that link them.
        await (_db.update(_db.diveProfileEvents)..where(
              (t) =>
                  t.diveId.equals(targetDiveId) &
                  t.computerId.isNull() &
                  nonUserEvent(t),
            ))
            .write(
              DiveProfileEventsCompanion(
                computerId: Value(targetRow.computerId),
                hlc: Value(await _sync.issueRowClock()),
              ),
            );
        // Not the gas switches (#2582): a download stamps its own and v258
        // attributed the stored ones it could place, so a switch still
        // unattributed is one the diver entered or one that could be either
        // computer's. Claiming it for the primary would let a later Replace
        // Source of that computer delete it.
      }

      var nextTankOrder =
          snapshot.tankRows
              .where((r) => r.diveId == targetDiveId)
              .fold<int>(-1, (m, r) => r.tankOrder > m ? r.tankOrder : m) +
          1;
      final tankIdMap = <String, String>{}; // old secondary id -> id on target
      // The computers sharing each target tank, seeded from what the tanks
      // already record (a target consolidated before) and grown by every
      // secondary tank merged into one below.
      final sharedByTargetTank = <String, List<String>>{
        for (final r in snapshot.tankRows.where(
          (r) => r.diveId == targetDiveId,
        ))
          r.id:
              decodeSharedComputerIds(r.sharedComputerIds) ?? const <String>[],
      };

      // Junction/child tables the snapshot also captures but a fold
      // previously left behind for bulkDeleteDives' cascade to drop (#449
      // review finding 1): tags, buddies, equipment, dive types, and
      // sightings union by their referenced id -- target wins, secondary
      // fills gaps. Weights copy over only when the target has none,
      // mirroring #449's avoid-double-counting-lead rule. Custom fields
      // union by key. Tracked here (outside the per-secondary loop) so a
      // second secondary in the same call, or one that duplicates the
      // first secondary's tag/buddy/etc, never double-inserts.
      final targetTagIds = <String>{
        for (final r in snapshot.tagRows.where((r) => r.diveId == targetDiveId))
          r.tagId,
      };
      final targetBuddyIds = <String>{
        for (final r in snapshot.buddyRows.where(
          (r) => r.diveId == targetDiveId,
        ))
          r.buddyId,
      };
      final targetEquipmentIds = <String>{
        for (final r in snapshot.equipmentRows.where(
          (r) => r.diveId == targetDiveId,
        ))
          r.equipmentId,
      };
      final targetDiveTypeIds = <String>{
        for (final r in snapshot.diveTypeRows.where(
          (r) => r.diveId == targetDiveId,
        ))
          r.diveTypeId,
      };
      final targetSpeciesIds = <String>{
        for (final r in snapshot.sightingRows.where(
          (r) => r.diveId == targetDiveId,
        ))
          r.speciesId,
      };
      final targetCustomFieldKeys = <String>{
        for (final r in snapshot.customFieldRows.where(
          (r) => r.diveId == targetDiveId,
        ))
          r.fieldKey,
      };
      var targetHasWeights = snapshot.weightRows.any(
        (r) => r.diveId == targetDiveId,
      );

      // Where a folded-in dive's own merge slots have to land so they do not
      // collide with the target's (issue #1451). A slot names a strand
      // WITHIN one dive, so two dives that were each combined from halves
      // both carry slot 0, and copying those over verbatim would collapse
      // all four rows into a single chip. Rebased past whatever the target
      // already uses, the same way timeOffsetSeconds composes below.
      // Secondaries with no slots of their own leave this untouched.
      var nextMergeSlot =
          1 +
          snapshot.dataSourceRows
              .where((r) => r.diveId == targetDiveId)
              .map((r) => r.mergeSourceSlot)
              .nonNulls
              .fold<int>(-1, (a, b) => a > b ? a : b);

      // Role sets (issue #1221): resolved once from the capture, then the
      // target's are widened as each secondary folds in.
      final capturedBuddyRoles = snapshot.resolvedBuddyRoles();
      final capturedDiverRoles = snapshot.resolvedDiverRoles();
      final targetBuddyRoles = <String, List<String>>{
        for (final entry in capturedBuddyRoles.entries)
          if (entry.key.$1 == targetDiveId) entry.key.$2: entry.value,
      };
      var targetDiverRoles = capturedDiverRoles[targetDiveId] ?? const [];
      final copyMatcher = ConsolidationCopyMatcher(
        targetDiveId: targetDiveId,
        targetComputerId: targetRow.computerId,
        eventRows: snapshot.eventRows,
        gasSwitchRows: snapshot.gasSwitchRows,
        targetTankSeries: targetTankSeries ?? const [],
      );

      // Each folded source row's copy on the target, by the folded row's
      // id, so the folded dives' removed-cylinder records name the copies.
      final foldedSourceIds = <String, String>{};
      for (final secondary in plan.secondaries) {
        final secRow = snapshot.diveRows.firstWhere(
          (r) => r.id == secondary.id,
        );
        final offset = plan.offsetsSeconds[secondary.id] ?? 0;

        // Data sources: re-point existing rows; synthesize when none.
        final secSources = snapshot.dataSourceRows
            .where((r) => r.diveId == secondary.id)
            .toList();
        // Owning-source ids for the copied profile rows (issue #1149).
        // Maps the secondary's source id to the freshly minted row on the
        // target; `null` keys the synthesized case, where the secondary had
        // no source row for its profiles to point at.
        final sourceIdMap = <String?, String>{};
        // A plan or a draft folded in (issue #637) holds guesses and taps,
        // not readings: it gets no source of its own, and its sketched
        // profile is not copied as a second computer's.
        final noReadings =
            secSources.isEmpty && (secRow.isPlanned || secRow.isDraft);
        final isDuplicate = plan.duplicateIds.contains(secondary.id);

        if (noReadings) {
          // Nothing to attribute: its tanks keep no source.
        } else if (isDuplicate && secSources.isEmpty) {
          // A copy with no source row has no raw bytes to keep, and a source
          // built from its dives row would only repeat the target's computer.
        } else if (secSources.isEmpty) {
          // Synthesize from the dives row -- same companion mergeDives
          // builds today (dive_repository_impl.dart:4616-4652), attributed
          // to the secondary's own computer.
          final synthesizedId = _uuid.v4();
          sourceIdMap[null] = synthesizedId;
          await _db
              .into(_db.diveDataSources)
              .insert(
                DiveDataSourcesCompanion(
                  id: Value(synthesizedId),
                  diveId: Value(targetDiveId),
                  computerId: Value(secRow.computerId),
                  isPrimary: const Value(false),
                  computerModel: Value(secRow.diveComputerModel),
                  computerSerial: Value(secRow.diveComputerSerial),
                  maxDepth: Value(secRow.maxDepth),
                  avgDepth: Value(secRow.avgDepth),
                  // The runtime, never the derived bottom time (#2421).
                  duration: Value(secRow.runtime),
                  waterTemp: Value(secRow.waterTemp),
                  entryTime: Value(
                    secRow.entryTime != null
                        ? DateTime.fromMillisecondsSinceEpoch(
                            secRow.entryTime!,
                            isUtc: true,
                          )
                        : null,
                  ),
                  exitTime: Value(
                    secRow.exitTime != null
                        ? DateTime.fromMillisecondsSinceEpoch(
                            secRow.exitTime!,
                            isUtc: true,
                          )
                        : null,
                  ),
                  surfaceInterval: Value(secRow.surfaceIntervalSeconds),
                  cns: Value(secRow.cnsEnd),
                  // As backfillPrimaryDataSource writes it for the target:
                  // this row is the only copy of the dose once the
                  // secondary's dives row is deleted.
                  otu: Value(secRow.otu),
                  decoAlgorithm: Value(secRow.decoAlgorithm),
                  gradientFactorLow: Value(secRow.gradientFactorLow),
                  gradientFactorHigh: Value(secRow.gradientFactorHigh),
                  importedAt: Value(nowDt),
                  createdAt: Value(nowDt),
                  timeOffsetSeconds: Value(offset),
                ),
              );
        } else {
          final slotBase = nextMergeSlot;
          var highestSecSlot = -1;
          for (final row in secSources) {
            final copiedId = _uuid.v4();
            sourceIdMap[row.id] = copiedId;
            final slot = row.mergeSourceSlot;
            if (slot != null && slot > highestSecSlot) highestSecSlot = slot;
            await _db
                .into(_db.diveDataSources)
                .insert(
                  row
                      .toCompanion(false)
                      .copyWith(
                        id: Value(copiedId),
                        diveId: Value(targetDiveId),
                        isPrimary: const Value(false),
                        // Record the shift the profile rows below are
                        // re-based by, so a re-parse can reapply it (#1177);
                        // the raw bytes carry no trace of it. Composes when
                        // the secondary was itself consolidated once
                        // already: its own offset is relative to its
                        // timeline, which this pass moves again.
                        timeOffsetSeconds: Value(
                          (row.timeOffsetSeconds ?? 0) + offset,
                        ),
                        mergeSourceSlot: Value(
                          slot == null ? null : slot + slotBase,
                        ),
                      ),
                );
          }
          nextMergeSlot = slotBase + highestSecSlot + 1;
          // A profile row whose sourceId names none of the copied rows (an
          // old row that never got attributed) still needs an owner on the
          // target, so fall back to the secondary's primary source.
          final fallback = secSources.firstWhere(
            (r) => r.isPrimary,
            orElse: () => secSources.first,
          );
          sourceIdMap[null] = sourceIdMap[fallback.id]!;
          for (final row in secSources) {
            foldedSourceIds[row.id] = sourceIdMap[row.id]!;
          }
        }

        // Tanks: merged ones map, kept ones copy with attribution: their
        // computer, and their source re-pointed at the target's copy of it
        // (issue #2716); a tank whose source is not known is the
        // secondary's primary source's, as `null` is above.
        final secTankSources = await resolveTankSources(_db, secondary.id);
        final secTanks =
            snapshot.tankRows.where((r) => r.diveId == secondary.id).toList()
              ..sort((a, b) => a.tankOrder.compareTo(b.tankOrder));
        for (final tank in secTanks) {
          if (starterIds.contains(tank.id)) continue;
          if (leftOutIds.contains(tank.id)) {
            // An entry naming no computer would hide the target's own
            // cylinder of that index, and no re-parse can add one back from
            // a dive with no computer ([combinedRemovedCylinders]).
            final computerId = tank.computerId ?? secRow.computerId;
            if (computerId != null) {
              leftOut.add(
                RemovedCylinder.fromRow(
                  tank.copyWith(computerId: Value(computerId)),
                ),
              );
            }
            continue;
          }
          final mergeInto = plan.tankMerges[tank.id];
          if (mergeInto != null) {
            tankIdMap[tank.id] = mergeInto;
            // One row now stands for a cylinder both computers logged:
            // record the secondary on it, or its analysis loses the gas.
            await _recordSharedTank(
              mergeInto,
              secRow.computerId,
              sharedByTargetTank,
              now: now,
            );
            await fillMergedTankSerial(
              _db,
              _sync,
              merged: tank,
              targetTankId: mergeInto,
              tankRows: keptTankRows,
              now: now,
            );
            await foldFillCardInto(
              _db,
              _sync,
              merged: tank,
              targetTankId: mergeInto,
              now: now,
            );
          } else {
            final freshId = _uuid.v4();
            tankIdMap[tank.id] = freshId;
            await _db
                .into(_db.diveTanks)
                .insert(
                  tank
                      .toCompanion(false)
                      .copyWith(
                        id: Value(freshId),
                        diveId: Value(targetDiveId),
                        computerId: Value(secRow.computerId),
                        sourceId: Value(
                          sourceIdMap[secTankSources[tank.id]] ??
                              sourceIdMap[null],
                        ),
                        tankOrder: Value(nextTankOrder++),
                      ),
                );
            await _sync.markRecordPending(
              entityType: 'diveTanks',
              recordId: freshId,
              localUpdatedAt: now,
            );
          }
        }

        // Profiles: copy every series, re-based, attributed, never primary.
        // Re-points at the target's copy of the owning source (issue
        // #1149): without this the copied samples would reference a source
        // row on the now-deleted secondary, and two file-imported sources
        // (both null computerId) would be indistinguishable on the
        // merged dive. Read before the delete below removes the secondary
        // dive (and, with it, ownership of these rows).
        // An exact copy of a stretch of the target adds no profile: the
        // target's own trace already holds those samples, and its raw bytes
        // travel on the source row copied above.
        for (final s in await _profileSeries.getSeriesForDive(secondary.id)) {
          if (s.samples.isEmpty || noReadings || isDuplicate) continue;
          await _profileSeries.insertSeries(
            diveId: targetDiveId,
            computerId: s.computerId ?? secRow.computerId,
            sourceId: sourceIdMap[s.sourceId] ?? sourceIdMap[null],
            isPrimary: false,
            activatedAt: Value(s.activatedAt),
            isEdit: s.isEdit,
            samples: [for (final p in s.samples) p.shiftedBy(offset)],
            now: now,
          );
        }
        // Tank pressures: re-based, remapped, attributed.
        for (final s in await _tankSeries.getSeriesForDive(secondary.id)) {
          final mappedTank = tankIdMap[s.tankId];
          if (mappedTank == null || s.samples.isEmpty) continue;
          final shifted = [for (final p in s.samples) p.shiftedBy(offset)];
          // An exact copy repeats the pressures the cylinder already has on
          // the target; only the readings the target's series lack are kept.
          final samples = isDuplicate
              ? copyMatcher.uncoveredPressures(
                  shifted,
                  mappedTank,
                  secRow.computerId,
                )
              : shifted;
          if (samples.isEmpty) continue;
          // A source that is none of the secondary's own tells no more than
          // no source at all, so such a series follows the unattributed rule.
          final copiedSourceId = s.sourceId == null
              ? null
              : sourceIdMap[s.sourceId];
          await _tankSeries.insertSeries(
            diveId: targetDiveId,
            tankId: mappedTank,
            computerId: secRow.computerId,
            // The owning source, re-pointed like the profile rows above
            // (issue #2440): two file-imported sources both carry a null
            // computer, and without it their series of one cylinder merge
            // into one. An unattributed series of a secondary holding
            // several sources stays unattributed, as in the merge and the
            // v241 backfill: handing it to one of them would group it with
            // another source's recording.
            sourceId:
                copiedSourceId ??
                (secSources.length > 1 ? null : sourceIdMap[null]),
            samples: samples,
            now: now,
          );
        }

        // Existing profile events, re-based, tank text-refs remapped, PLUS
        // computerId attribution (DiveMergeService.apply step 5 has no
        // computerId column to carry). A cylinder the fold removed (#5798)
        // leaves its events naming none, as its removal does on the target.
        String? eventTank(String? id) =>
            id == null || starterIds.contains(id) || leftOutIds.contains(id)
            ? null
            : tankIdMap[id] ?? id;
        for (final row in snapshot.eventRows.where(
          (r) => r.diveId == secondary.id,
        )) {
          if (isDuplicate) {
            final already = copyMatcher.matchEvent(
              row,
              secRow.computerId,
              eventTank(row.tankId),
              offset,
            );
            if (already != null) {
              // Notes that link this event now link the target's own.
              foldedEventIds[row.id] = already.id;
              continue;
            }
          }
          final eventId = _uuid.v4();
          foldedEventIds[row.id] = eventId;
          await _db
              .into(_db.diveProfileEvents)
              .insert(
                row
                    .toCompanion(false)
                    .copyWith(
                      id: Value(eventId),
                      diveId: Value(targetDiveId),
                      timestamp: Value(row.timestamp + offset),
                      tankId: Value(eventTank(row.tankId)),
                      // The diver's own stay nobody's, as on the target.
                      computerId: Value(
                        row.source == EventSource.user.name
                            ? row.computerId
                            : secRow.computerId,
                      ),
                    ),
              );
          await _sync.markRecordPending(
            entityType: 'diveProfileEvents',
            recordId: eventId,
            localUpdatedAt: now,
          );
        }

        // Gas switches, re-based + tank FK remapped (drop unmappable). Each
        // keeps its own computerId (#2582): a download or the v258 backfill
        // stamped the imported ones it could place, and a null one is the
        // diver's or could be either computer's, which a Replace Source must
        // not be able to delete.
        for (final row in snapshot.gasSwitchRows.where(
          (r) => r.diveId == secondary.id,
        )) {
          final newTankId = tankIdMap[row.tankId];
          if (newTankId == null) continue;
          if (isDuplicate &&
              copyMatcher.repeatsGasSwitch(
                row,
                secRow.computerId,
                newTankId,
                offset,
              )) {
            continue;
          }
          final switchId = _uuid.v4();
          await _db
              .into(_db.gasSwitches)
              .insert(
                row
                    .toCompanion(false)
                    .copyWith(
                      id: Value(switchId),
                      diveId: Value(targetDiveId),
                      tankId: Value(newTankId),
                      timestamp: Value(row.timestamp + offset),
                    ),
              );
          await _sync.markRecordPending(
            entityType: 'gasSwitches',
            recordId: switchId,
            localUpdatedAt: now,
          );
        }

        // Documents follow the media to the target (issue #2613).
        await DocumentRepository().reassignOwner(DocumentOwnerKind.dive, [
          secondary.id,
        ], targetDiveId);

        // Media re-pointed to the target BEFORE the secondary is deleted
        // (FK is setNull).
        await moveMediaDiveLinks(_db, _sync, {
          for (final e in snapshot.mediaDiveIds.entries)
            if (e.value.contains(secondary.id)) e.key: {secondary.id},
        }, targetDiveId);

        // Tags: union by tagId, target wins.
        for (final row in snapshot.tagRows.where(
          (r) => r.diveId == secondary.id,
        )) {
          if (!targetTagIds.add(row.tagId)) continue;
          final rowId = _uuid.v4();
          await _db
              .into(_db.diveTags)
              .insert(
                row
                    .toCompanion(false)
                    .copyWith(
                      id: Value(rowId),
                      diveId: Value(targetDiveId),
                      createdAt: Value(now),
                    ),
              );
          await _sync.markRecordPending(
            entityType: 'diveTags',
            recordId: rowId,
            localUpdatedAt: now,
          );
        }

        // Buddies: union by buddyId, target wins.
        for (final row in snapshot.buddyRows.where(
          (r) => r.diveId == secondary.id,
        )) {
          if (!targetBuddyIds.add(row.buddyId)) continue;
          final rowId = _uuid.v4();
          await _db
              .into(_db.diveBuddies)
              .insert(
                row
                    .toCompanion(false)
                    .copyWith(
                      id: Value(rowId),
                      diveId: Value(targetDiveId),
                      createdAt: Value(now),
                    ),
              );
          await _sync.markRecordPending(
            entityType: 'diveBuddies',
            recordId: rowId,
            localUpdatedAt: now,
          );
        }

        // Roles (issue #1221): each person on both dives, and the diver,
        // ends up holding every role they held on either, including what an
        // earlier secondary already folded into the target.
        for (final row in snapshot.buddyRows.where(
          (r) => r.diveId == secondary.id,
        )) {
          final union = DiveRoleSet.union([
            ?targetBuddyRoles[row.buddyId],
            ?capturedBuddyRoles[(secondary.id, row.buddyId)],
          ]);
          await _roleLinks.writeBuddyRoles(
            targetDiveId,
            row.buddyId,
            union,
            now: now,
          );
          targetBuddyRoles[row.buddyId] = union;
        }
        targetDiverRoles = DiveRoleSet.union([
          targetDiverRoles,
          ?capturedDiverRoles[secondary.id],
        ]);
        await _roleLinks.writeDiverRoles(
          targetDiveId,
          targetDiverRoles,
          now: now,
        );

        // Equipment: union by equipmentId. Composite-key junction (no
        // surrogate id) -- diveId+equipmentId is the identity, and
        // '$diveId|$equipmentId' is the recordId convention used elsewhere
        // for this table (see dive_repository_impl.dart bulkAddEquipment).
        for (final row in snapshot.equipmentRows.where(
          (r) => r.diveId == secondary.id,
        )) {
          if (!targetEquipmentIds.add(row.equipmentId)) continue;
          // Copy the row rather than rebuild a bare pair, so the assembly
          // and set provenance travel with it (issue #1487).
          await _db
              .into(_db.diveEquipment)
              .insert(
                row.toCompanion(false).copyWith(diveId: Value(targetDiveId)),
              );
          await _sync.markRecordPending(
            entityType: 'diveEquipment',
            recordId: '$targetDiveId|${row.equipmentId}',
            localUpdatedAt: now,
          );
        }

        // Dive types: union by diveTypeId, target wins.
        for (final row in snapshot.diveTypeRows.where(
          (r) => r.diveId == secondary.id,
        )) {
          if (!targetDiveTypeIds.add(row.diveTypeId)) continue;
          final rowId = _uuid.v4();
          await _db
              .into(_db.diveDiveTypes)
              .insert(
                row
                    .toCompanion(false)
                    .copyWith(
                      id: Value(rowId),
                      diveId: Value(targetDiveId),
                      createdAt: Value(now),
                    ),
              );
          await _sync.markRecordPending(
            entityType: 'diveDiveTypes',
            recordId: rowId,
            localUpdatedAt: now,
          );
        }

        // Courses: union onto the target, which keeps its representative
        // unless a secondary course starts earlier (#2515).
        await DiveCourseLinks(_db, _sync).addCourses(
          [targetDiveId],
          [
            for (final r in snapshot.diveCourseRows)
              if (r.diveId == secondary.id) r.courseId,
          ],
          now: now,
        );

        // Sightings: union by speciesId -- the same species seen by both
        // computers is one sighting; keep the target's row, add
        // secondary-only species.
        for (final row in snapshot.sightingRows.where(
          (r) => r.diveId == secondary.id,
        )) {
          // A time moves onto the target's timeline with the secondary's
          // samples, never before the start (issue #5092).
          final seenAt = shiftedSightingTime(row.seenAtSeconds, offset);
          if (!targetSpeciesIds.add(row.speciesId)) {
            // Same species on both: a time from the secondary fills the
            // target's sighting when it has none.
            if (seenAt != null) {
              await fillSightingTime(
                _db,
                _sync,
                targetDiveId: targetDiveId,
                speciesId: row.speciesId,
                seconds: seenAt,
                now: now,
              );
            }
            continue;
          }
          final rowId = _uuid.v4();
          await _db
              .into(_db.sightings)
              .insert(
                row
                    .toCompanion(false)
                    .copyWith(
                      id: Value(rowId),
                      diveId: Value(targetDiveId),
                      seenAtSeconds: Value(seenAt),
                    ),
              );
          await _sync.markRecordPending(
            entityType: 'sightings',
            recordId: rowId,
            localUpdatedAt: now,
          );
        }

        // Weights: copy the secondary's ONLY if the target has none yet
        // (#449's avoid-double-counting-lead rule -- otherwise two
        // computers on the same diver would double the reported weight).
        if (!targetHasWeights) {
          for (final row in snapshot.weightRows.where(
            (r) => r.diveId == secondary.id,
          )) {
            final rowId = _uuid.v4();
            await _db
                .into(_db.diveWeights)
                .insert(
                  row
                      .toCompanion(false)
                      .copyWith(
                        id: Value(rowId),
                        diveId: Value(targetDiveId),
                        createdAt: Value(now),
                      ),
                );
            await _sync.markRecordPending(
              entityType: 'diveWeights',
              recordId: rowId,
              localUpdatedAt: now,
            );
            targetHasWeights = true;
          }
        }

        // Custom fields: union by key, target wins.
        for (final row in snapshot.customFieldRows.where(
          (r) => r.diveId == secondary.id,
        )) {
          if (!targetCustomFieldKeys.add(row.fieldKey)) continue;
          final rowId = _uuid.v4();
          await _db
              .into(_db.diveCustomFields)
              .insert(
                row
                    .toCompanion(false)
                    .copyWith(id: Value(rowId), diveId: Value(targetDiveId)),
              );
          await _sync.markRecordPending(
            entityType: 'diveCustomFields',
            recordId: rowId,
            localUpdatedAt: now,
          );
        }
      }

      // A cylinder's hand-set marks follow its values (issue #5057): a
      // secondary cylinder folded into a target one marks it only where the
      // two agree, and a copied one keeps what it copied.
      final cylinderSources = <String, List<DiveTank>>{};
      for (final row in snapshot.tankRows) {
        final onTarget = row.diveId == targetDiveId
            ? row.id
            : tankIdMap[row.id];
        if (onTarget != null) (cylinderSources[onTarget] ??= []).add(row);
      }
      await carryCylinderHandSetMarks(
        _db,
        cylinderSources,
        issueRowClock: _sync.issueRowClock,
      );

      // Scalar columns on the dives row are not re-parented like the child
      // rows above, so whatever only a secondary recorded is lost when it is
      // tombstoned below. The target adopts each value it lacks; target
      // wins, the same "fill the gap" rule applied to weights above. This
      // keeps a GPS fix from a secondary computer (#542), and repairs a dive
      // an earlier file import logged without its site or runtime when the
      // file is re-imported and consolidated (#1809). The column rules live
      // in dive_consolidation_field_fill.dart (#2932).
      final fieldFill = consolidationFieldFill(
        targetRow,
        [
          for (final secondary in plan.secondaries)
            snapshot.diveRows.firstWhere((r) => r.id == secondary.id),
        ],
        targetHasProfile: plan.primary.profile.isNotEmpty,
        diveIdsWithMedia: {
          for (final dives in snapshot.mediaDiveIds.values) ...dives,
        },
      );
      // The events above came across under fresh ids, so annotation links in
      // Notes a secondary fills in follow them (#4109).
      if (fieldFill['notes'] case final Variable<String> notes) {
        fieldFill['notes'] = Variable<String>(
          renameAnnotationLinks(notes.value ?? '', foldedEventIds),
        );
      }

      // Every target cylinder nobody shares is marked as recorded, so the
      // open-time inference (backfillTankSharedComputers) never guesses for
      // a dive a fold has handled.
      final unrecordedTanks =
          await (_db.select(_db.diveTanks)..where(
                (t) =>
                    t.diveId.equals(targetDiveId) &
                    t.sharedComputerIds.isNull(),
              ))
              .get();
      for (final row in unrecordedTanks) {
        await (_db.update(
          _db.diveTanks,
        )..where((t) => t.id.equals(row.id))).write(
          const DiveTanksCompanion(
            sharedComputerIds: Value(noSharedComputersRecorded),
          ),
        );
        await _sync.markRecordPending(
          entityType: 'diveTanks',
          recordId: row.id,
          localUpdatedAt: now,
        );
      }

      // The cylinders the diver removed from each folded dive (issue #5520)
      // join the target's record, as Combine unions its segments': deleted
      // with the folded dive, a re-parse of its computer's source here
      // added a removed cylinder back. A folded entry naming no computer
      // takes its dive's ([combinedRemovedCylinders]); the target's own
      // record is kept as it stands.
      final foldedRows = [
        for (final secondary in plan.secondaries)
          snapshot.diveRows.firstWhere((r) => r.id == secondary.id),
      ];
      final foldedRemoved = combinedRemovedCylinders([
        for (final r in foldedRows)
          (record: r.removedCylinders, computerId: r.computerId),
      ], foldedSourceIds);
      final storedRemoved =
          await (_db.selectOnly(_db.dives)
                ..addColumns([_db.dives.removedCylinders])
                ..where(_db.dives.id.equals(targetDiveId)))
              .map((r) => r.read(_db.dives.removedCylinders))
              .getSingleOrNull();
      // So do the ones this merge left out (issue #6410).
      final removedCylinders = RemovedCylinders.union(
        RemovedCylinders.union(storedRemoved, foldedRemoved),
        leftOut.isEmpty ? null : RemovedCylinders(removed: leftOut).encode(),
      );

      // Touch the target so sync carries the consolidation.
      await (_db.update(
        _db.dives,
      )..where((t) => t.id.equals(targetDiveId))).write(
        RawValuesInsertable<Dive>({
          ...fieldFill,
          if (removedCylinders != null && removedCylinders != storedRemoved)
            _db.dives.removedCylinders.name: Variable<String>(removedCylinders),
          _db.dives.updatedAt.name: Variable<int>(now),
        }),
      );
      // The target's hand-set marks follow its values (issue #5057): its
      // own stay, and a value a secondary's diver set by hand that filled a
      // gap brings its mark, as a merge carries them (issue #4909).
      await carryHandSetMarks(_db, targetDiveId, [
        targetRow,
        for (final secondary in plan.secondaries)
          snapshot.diveRows.firstWhere((r) => r.id == secondary.id),
      ]);
      await _sync.markRecordPending(
        entityType: 'dives',
        recordId: targetDiveId,
        localUpdatedAt: now,
      );

      // Measured routes follow the secondaries' other data (issue #3918),
      // after the fill above so a route with no position of its own inherits
      // the site the fold settled on. So does whatever else points at them.
      await _navTracks.moveLinks(
        fromDiveIds: secondaryDiveIds,
        toDiveId: targetDiveId,
      );
      await _foldLinks.move(
        fromDiveIds: secondaryDiveIds,
        toDiveId: targetDiveId,
        now: now,
      );
      // Course requirement credits and plan links, which the delete would
      // cascade or clear; the target's own credit for a course stands.
      await DiveFoldCredits(
        _db,
        _sync,
      ).move(fromDiveIds: secondaryDiveIds, toDiveId: targetDiveId, now: now);
      // The target's own trip cost line, else that of the first secondary on
      // one, a line that counts the target going first (issue #5959).
      await DiveFoldTripCosts(
        _db,
        _sync,
      ).move(fromDiveIds: secondaryDiveIds, toDiveId: targetDiveId, now: now);
      // Photo species tags on a secondary's sightings follow them to the
      // target's sighting of the species, before the delete clears them.
      await relinkSightingTags(
        _db,
        _sync,
        fromSightingIds: [
          for (final r in snapshot.sightingRows)
            if (r.diveId != targetDiveId) r.id,
        ],
        toDiveId: targetDiveId,
        now: now,
      );
      // Dive Lab scenarios, which the delete below would cascade away, by
      // each secondary's offset as its sightings are.
      await _scenarios.move(
        offsets: {
          for (final id in secondaryDiveIds) id: plan.offsetsSeconds[id] ?? 0,
        },
        toDiveId: targetDiveId,
        now: now,
      );

      // Apple Health readings (issue #637) move to the target when it has
      // none, so a watch dive joining a download keeps its heart rate.
      await _moveHealthRecord(secondaryDiveIds, targetDiveId, now);
      // Keep the original provenance and timestamps. For duplicate keys
      // (including manual overrides) the target wins. Export receipts belong
      // to their original workouts and must never follow the candidates.
      // An estimate stays behind: one is made again when the dive is saved to
      // Apple Health, and deleting it then must not stop an undo of this.
      for (final source in secondaryDiveIds) {
        await _db.customUpdate(
          '''UPDATE dive_energy_records SET dive_id = ?
             WHERE dive_id = ? AND provenance <> 'estimated'
             AND candidate_key NOT IN (
               SELECT candidate_key FROM dive_energy_records WHERE dive_id = ?
             )''',
          variables: [
            Variable(targetDiveId),
            Variable(source),
            Variable(targetDiveId),
          ],
          updates: {_db.diveEnergyRecords},
        );
      }
      await _moveTideRecord(secondaryDiveIds, targetDiveId, now);

      // Delete secondaries through the tombstone-logging path (this is the
      // fix for mergeDives' raw delete, which never logged deletions and
      // let sync resurrect the folded dive).
      await _diveRepo.bulkDeleteDives(secondaryDiveIds.toList());
      await leaveUnlinkedDivesToNextOpen(_db, [targetDiveId]);
    });

    // A serial the fold just gave a cylinder may be one the diver has set
    // up: fill that setup in, as a download would have (issue #4388). After
    // the commit, but filed under the combine's entry so its revert takes
    // this back too.
    await _inEntry(
      ChangeLogLabels.merge,
      () => applyTransmitterSetupToDives([targetDiveId]),
      reopenId: operationId,
    );

    SyncEventBus.notifyLocalChange();
    return DiveConsolidationOutcome(
      targetDiveId: targetDiveId,
      snapshot: snapshot,
    );
  }

  /// The cylinders of [diveId] that came with its reading, as against ones
  /// the diver added by hand.
  ///
  /// A download writes the parsed tank index on every cylinder it writes
  /// (v200, issue #1314), and the transmitter serial when the computer
  /// logged one; a row from before v200 carries no index and is the
  /// computer's only when it has a pressure series, as re-parse reads it
  /// ([effectiveSourceTankIndex]). An import and a download name the
  /// reading the cylinder came from (v251, issue #2716), and a cylinder
  /// already naming a computer is that computer's. A cylinder added by hand
  /// carries none of these, nor does the row a series reassignment left
  /// behind, which takes no parsed tank. The source is read before this
  /// combine attributes any, but a hand-added cylinder an earlier
  /// attribution reached (the v251 backfill, a re-download, an earlier
  /// combine of a dive with one source) still reads as the reading's. A
  /// reading's cylinder this misses keeps no computer, which costs only
  /// that Split and Remove source leave it on the dive; claiming one of the
  /// diver's would delete it with the source.
  Future<Set<String>> _readingTankIds(String diveId) async {
    final tanks = await (_db.select(
      _db.diveTanks,
    )..where((t) => t.diveId.equals(diveId))).get();
    if (tanks.isEmpty) return const {};
    final withSeries = {
      for (final row
          in await (_db.selectOnly(_db.tankPressureSeries)
                ..addColumns([_db.tankPressureSeries.tankId])
                ..where(_db.tankPressureSeries.diveId.equals(diveId)))
              .get())
        row.read(_db.tankPressureSeries.tankId),
    };
    return {
      for (final t in tanks)
        if (t.computerId != null ||
            t.sourceId != null ||
            t.transmitterSerial != null ||
            effectiveSourceTankIndex(
                  sourceTankIndex: t.sourceTankIndex,
                  tankOrder: t.tankOrder,
                  hasSeries: withSeries.contains(t.id),
                ) !=
                kNoSourceTankIndex)
          t.id,
    };
  }

  /// Adds [computerId] to the computers sharing target tank [tankId], unless
  /// it owns the tank or is already listed. [shared] tracks the lists across
  /// the whole fold so a second secondary builds on the first's write.
  Future<void> _recordSharedTank(
    String tankId,
    String? computerId,
    Map<String, List<String>> shared, {
    required int now,
  }) async {
    if (computerId == null) return;
    final current = shared[tankId] ?? const <String>[];
    if (current.contains(computerId)) return;
    final owner = await (_db.select(
      _db.diveTanks,
    )..where((t) => t.id.equals(tankId))).getSingleOrNull();
    if (owner == null || owner.computerId == computerId) return;
    final next = [...current, computerId];
    shared[tankId] = next;
    await (_db.update(_db.diveTanks)..where((t) => t.id.equals(tankId))).write(
      DiveTanksCompanion(
        sharedComputerIds: Value(encodeSharedComputerIds(next)),
      ),
    );
    await _sync.markRecordPending(
      entityType: 'diveTanks',
      recordId: tankId,
      localUpdatedAt: now,
    );
  }

  /// Moves the newest Apple Health record among [secondaryDiveIds] to
  /// [targetDiveId] when the target has none (issue #637). The rest go with
  /// their dives.
  Future<void> _moveHealthRecord(
    List<String> secondaryDiveIds,
    String targetDiveId,
    int now,
  ) async {
    final held = await (_db.select(
      _db.diveHealthRecords,
    )..where((t) => t.diveId.equals(targetDiveId))).get();
    if (held.isNotEmpty) return;
    final moving =
        await (_db.select(_db.diveHealthRecords)
              ..where((t) => t.diveId.isIn(secondaryDiveIds))
              ..orderBy([(t) => OrderingTerm.desc(t.fetchedAt)])
              ..limit(1))
            .getSingleOrNull();
    if (moving == null) return;
    await (_db.update(
      _db.diveHealthRecords,
    )..where((t) => t.id.equals(moving.id))).write(
      DiveHealthRecordsCompanion(
        diveId: Value(targetDiveId),
        updatedAt: Value(now),
      ),
    );
    await _sync.markRecordPending(
      entityType: 'diveHealthRecords',
      recordId: moving.id,
      localUpdatedAt: now,
    );
  }

  /// Moves the newest tide record among [secondaryDiveIds] to
  /// [targetDiveId] when the target has none, as [_moveHealthRecord] does:
  /// a draft's tide, recorded from where the diver went in, survives its
  /// fill (issue #637).
  Future<void> _moveTideRecord(
    List<String> secondaryDiveIds,
    String targetDiveId,
    int now,
  ) async {
    final held = await (_db.select(
      _db.tideRecords,
    )..where((t) => t.diveId.equals(targetDiveId))).get();
    if (held.isNotEmpty) return;
    final moving =
        await (_db.select(_db.tideRecords)
              ..where((t) => t.diveId.isIn(secondaryDiveIds))
              ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
              ..limit(1))
            .getSingleOrNull();
    if (moving == null) return;
    await (_db.update(_db.tideRecords)..where((t) => t.id.equals(moving.id)))
        .write(TideRecordsCompanion(diveId: Value(targetDiveId)));
    await _sync.markRecordPending(
      entityType: 'tideRecords',
      recordId: moving.id,
      localUpdatedAt: now,
    );
  }

  /// Restores the pre-consolidation state byte-for-byte: the target dive's
  /// original rows plus the secondaries, exactly as captured by [snapshot].
  ///
  /// Identical to DiveMergeService.undo except the target dive is never
  /// deleted -- it was modified in place, not created, so its original row
  /// is restored by the verbatim insertOrReplace re-inserts below rather
  /// than by re-creating it.
  Future<void> undo(DiveMergeSnapshot snapshot) => _undoInner(snapshot);

  Future<void> _undoInner(DiveMergeSnapshot snapshot) async {
    final now = DateTime.now().millisecondsSinceEpoch;

    await _inEntry(ChangeLogLabels.undoMerge, () async {
      // Remove the target dive's current children explicitly (the mix of
      // its own stamped-in-place rows and the freshly re-parented secondary
      // rows), then re-insert the pre-consolidation snapshot verbatim below.
      // Child tables declare ON DELETE CASCADE, but that only fires when the
      // connection has `PRAGMA foreign_keys = ON`; deleting explicitly keeps
      // undo correct even where it is off, and avoids leaving orphaned
      // consolidation-output rows for the verbatim re-inserts below to
      // collide with.
      final mergedId = snapshot.mergedDiveId;

      // The dive REPLACE below fires every SET NULL link to the target, so
      // what was linked since the fold is read now to survive it alongside
      // what the snapshot captured (issue #3918).
      final capturedRouteIds = {for (final r in snapshot.navTrackRows) r.id};
      final routesLinkedSince = [
        for (final r in await _navTracks.linkedRowsForDives([mergedId]))
          if (!capturedRouteIds.contains(r.id)) r,
      ];
      final capturedLinkIds = {for (final r in snapshot.linkedRows) r.id};
      final linkedSince = [
        for (final r in await _foldLinks.read([mergedId]))
          if (!capturedLinkIds.contains(r.id)) r,
      ];
      // The target's scenarios, its own and those the fold moved, as they
      // stand now: the REPLACE cascades them away too.
      final scenariosNow = await _scenarios.read([mergedId]);
      // Its credits and the captured species tags as they stand too, so
      // what the diver changed since the fold is told from what the fold
      // left, and kept.
      final creditsNow = await DiveFoldCredits(
        _db,
        _sync,
      ).readCredits([mergedId]);
      final costLinksNow = await DiveFoldTripCosts(
        _db,
        _sync,
      ).readLinks([mergedId]);
      final tagsNow = await readSightingTagsBeforeUndo(
        _db,
        snapshot.speciesTagRows,
        keptDiveId: mergedId,
      );
      // Its findings too, whose dismissals the diver may have changed.
      final findingsNow = await DiveFoldFindings.read(_db, [mergedId]);

      // Tombstone the consolidation-created child rows (ids NOT in the
      // snapshot) before deleting them. The target dive survives the undo,
      // so peers that already pulled the consolidation will never cascade
      // these rows away -- child-table sync merges are upserts, and without
      // explicit tombstones a peer keeps the consolidation-output copies
      // forever (caught by consolidation_sync_roundtrip_test.dart). Rows
      // that ARE in the snapshot are re-inserted verbatim below and need no
      // tombstone -- their upsert on the peer carries the restored state.
      final snapshotIds = <String, Set<String>>{
        'diveTanks': {for (final r in snapshot.tankRows) r.id},
        'diveProfileEvents': {for (final r in snapshot.eventRows) r.id},
        'gasSwitches': {for (final r in snapshot.gasSwitchRows) r.id},
        'diveProfileSeries': {for (final r in snapshot.profileSeriesRows) r.id},
        'tankPressureSeries': {for (final r in snapshot.tankSeriesRows) r.id},
        'diveDataSources': {for (final r in snapshot.dataSourceRows) r.id},
        'diveTags': {for (final r in snapshot.tagRows) r.id},
        'diveBuddies': {for (final r in snapshot.buddyRows) r.id},
        'diveEquipment': {
          for (final r in snapshot.equipmentRows)
            '${r.diveId}|${r.equipmentId}',
        },
        'diveDiveTypes': {for (final r in snapshot.diveTypeRows) r.id},
        'diveCourses': {for (final r in snapshot.diveCourseRows) r.id},
        'sightings': {for (final r in snapshot.sightingRows) r.id},
        'diveWeights': {for (final r in snapshot.weightRows) r.id},
        'diveCustomFields': {for (final r in snapshot.customFieldRows) r.id},
        // The role junctions (#1221): restoreRows below re-inserts the
        // captured rows, but runs after the dive REPLACE, whose cascade has
        // already emptied the target, so it cannot see these to tombstone.
        'diveDiverRoles': {for (final r in snapshot.diverRoleRows) r.id},
        'diveBuddyRoles': {for (final r in snapshot.buddyRoleRows) r.id},
        // Findings a rescan of the consolidated target wrote: the REPLACE
        // cascades them away here, and the captured ones come back below.
        'diveSafetyFindings': {
          for (final r in snapshot.findings.safetyFindings) r.id,
        },
        'diveSafetyReviews': {
          for (final r in snapshot.findings.safetyReviews) r.diveId,
        },
        'qualityFindings': {
          for (final r in snapshot.findings.qualityFindings) r.id,
        },
      };
      final currentChildIds = <String, List<String>>{
        'diveTanks': [
          for (final r in await (_db.select(
            _db.diveTanks,
          )..where((t) => t.diveId.equals(mergedId))).get())
            r.id,
        ],
        'diveProfileEvents': [
          for (final r in await (_db.select(
            _db.diveProfileEvents,
          )..where((t) => t.diveId.equals(mergedId))).get())
            r.id,
        ],
        'gasSwitches': [
          for (final r in await (_db.select(
            _db.gasSwitches,
          )..where((t) => t.diveId.equals(mergedId))).get())
            r.id,
        ],
        'diveProfileSeries': [
          for (final r in await _profileSeries.getRowsForDives([mergedId]))
            r.id,
        ],
        'tankPressureSeries': [
          for (final r in await _tankSeries.getRowsForDives([mergedId])) r.id,
        ],
        'diveDataSources': [
          for (final r in await (_db.select(
            _db.diveDataSources,
          )..where((t) => t.diveId.equals(mergedId))).get())
            r.id,
        ],
        'diveTags': [
          for (final r in await (_db.select(
            _db.diveTags,
          )..where((t) => t.diveId.equals(mergedId))).get())
            r.id,
        ],
        'diveBuddies': [
          for (final r in await (_db.select(
            _db.diveBuddies,
          )..where((t) => t.diveId.equals(mergedId))).get())
            r.id,
        ],
        'diveEquipment': [
          for (final r in await (_db.select(
            _db.diveEquipment,
          )..where((t) => t.diveId.equals(mergedId))).get())
            '${r.diveId}|${r.equipmentId}',
        ],
        'diveDiveTypes': [
          for (final r in await (_db.select(
            _db.diveDiveTypes,
          )..where((t) => t.diveId.equals(mergedId))).get())
            r.id,
        ],
        'diveCourses': [
          for (final r in await (_db.select(
            _db.diveCourses,
          )..where((t) => t.diveId.equals(mergedId))).get())
            r.id,
        ],
        'sightings': [
          for (final r in await (_db.select(
            _db.sightings,
          )..where((t) => t.diveId.equals(mergedId))).get())
            r.id,
        ],
        'diveWeights': [
          for (final r in await (_db.select(
            _db.diveWeights,
          )..where((t) => t.diveId.equals(mergedId))).get())
            r.id,
        ],
        'diveCustomFields': [
          for (final r in await (_db.select(
            _db.diveCustomFields,
          )..where((t) => t.diveId.equals(mergedId))).get())
            r.id,
        ],
        'diveDiverRoles': [
          for (final r in await (_db.select(
            _db.diveDiverRoles,
          )..where((t) => t.diveId.equals(mergedId))).get())
            r.id,
        ],
        'diveBuddyRoles': [
          for (final r in await (_db.select(
            _db.diveBuddyRoles,
          )..where((t) => t.diveId.equals(mergedId))).get())
            r.id,
        ],
        'diveSafetyFindings': [
          for (final r in await (_db.select(
            _db.diveSafetyFindings,
          )..where((t) => t.diveId.equals(mergedId))).get())
            r.id,
        ],
        'diveSafetyReviews': [
          for (final r in await (_db.select(
            _db.diveSafetyReviews,
          )..where((t) => t.diveId.equals(mergedId))).get())
            r.diveId,
        ],
        'qualityFindings': [
          for (final r in await (_db.select(
            _db.qualityFindings,
          )..where((t) => t.diveId.equals(mergedId))).get())
            r.id,
        ],
      };
      for (final entry in currentChildIds.entries) {
        final keep = snapshotIds[entry.key] ?? const <String>{};
        for (final id in entry.value) {
          if (keep.contains(id)) continue;
          await _sync.logDeletion(entityType: entry.key, recordId: id);
        }
      }

      await _db.batch((batch) {
        batch.deleteWhere(_db.diveTanks, (t) => t.diveId.equals(mergedId));
        batch.deleteWhere(_db.diveWeights, (t) => t.diveId.equals(mergedId));
        batch.deleteWhere(
          _db.diveCustomFields,
          (t) => t.diveId.equals(mergedId),
        );
        batch.deleteWhere(_db.diveEquipment, (t) => t.diveId.equals(mergedId));
        batch.deleteWhere(_db.diveDiveTypes, (t) => t.diveId.equals(mergedId));
        batch.deleteWhere(_db.diveCourses, (t) => t.diveId.equals(mergedId));
        batch.deleteWhere(_db.diveTags, (t) => t.diveId.equals(mergedId));
        batch.deleteWhere(_db.diveBuddies, (t) => t.diveId.equals(mergedId));
        batch.deleteWhere(_db.sightings, (t) => t.diveId.equals(mergedId));
        batch.deleteWhere(
          _db.diveProfileEvents,
          (t) => t.diveId.equals(mergedId),
        );
        batch.deleteWhere(_db.gasSwitches, (t) => t.diveId.equals(mergedId));
        // Raw deletes on purpose: the tombstone loop above already logged
        // the difference between the current (post-consolidation) rows and
        // the snapshot, and restoreSeriesRow below removes the tombstone of
        // any row it puts back.
        batch.deleteWhere(
          _db.diveProfileSeries,
          (t) => t.diveId.equals(mergedId),
        );
        batch.deleteWhere(
          _db.tankPressureSeries,
          (t) => t.diveId.equals(mergedId),
        );
        batch.deleteWhere(
          _db.diveDataSources,
          (t) => t.diveId.equals(mergedId),
        );
        batch.deleteWhere(_db.tideRecords, (t) => t.diveId.equals(mergedId));
        batch.deleteWhere(
          _db.diveHealthRecords,
          (t) => t.diveId.equals(mergedId),
        );
        batch.deleteWhere(
          _db.diveEnergyRecords,
          (t) => t.diveId.equals(mergedId),
        );
      });

      // Re-insert dives with ORIGINAL ids; newer HLC beats the tombstones.
      //
      // insertOrReplace (not a plain insert) throughout this method: child
      // tables use ON DELETE CASCADE, which only fires when the DB
      // connection has `PRAGMA foreign_keys = ON` (always true in the
      // running app; some test harnesses disable it). Falling back to plain
      // insert would then collide with rows the cascade never actually
      // removed.
      for (final row in snapshot.diveRows) {
        await _db
            .into(_db.dives)
            .insert(
              row.toCompanion(false).copyWith(updatedAt: Value(now)),
              mode: InsertMode.insertOrReplace,
            );
        await _sync.markRecordPending(
          entityType: 'dives',
          recordId: row.id,
          localUpdatedAt: now,
        );
      }

      // Data sources BEFORE the tanks: diveTanks.sourceId is an FK into
      // diveDataSources (v251, issue #2716), enforced immediately like the
      // tank FKs below. Sources reference no tank, so they can come first.
      await _db.batch((batch) {
        for (final r in snapshot.dataSourceRows) {
          batch.insert(
            _db.diveDataSources,
            r.toCompanion(false),
            mode: InsertMode.insertOrReplace,
          );
        }
      });

      // Tanks BEFORE the batch below: tankPressureProfiles.tankId (and
      // gasSwitches.tankId further down) are FKs into diveTanks, and FK
      // enforcement is immediate under `PRAGMA foreign_keys = ON`, so the
      // parent tank rows must exist before any row that references them.
      for (final r in await withLiveFillCards(_db, snapshot.tankRows)) {
        await _db
            .into(_db.diveTanks)
            .insert(r.toCompanion(false), mode: InsertMode.insertOrReplace);
        // A cylinder the operation deleted, such as an untouched default
        // cylinder (#5798), logged a tombstone; left in place it would ride
        // the next changeset beside the restored row and delete it on peers.
        await _sync.removeDeletion(entityType: 'diveTanks', recordId: r.id);
        await _sync.markRecordPending(
          entityType: 'diveTanks',
          recordId: r.id,
          localUpdatedAt: now,
        );
      }

      // Child rows verbatim (original ids never collide with consolidation
      // output: consolidated children all had fresh ids).
      await _db.batch((batch) {
        for (final r in snapshot.tideRows) {
          batch.insert(
            _db.tideRecords,
            r.toCompanion(false),
            mode: InsertMode.insertOrReplace,
          );
        }
        for (final r in snapshot.healthRows) {
          batch.insert(
            _db.diveHealthRecords,
            r.toCompanion(false),
            mode: InsertMode.insertOrReplace,
          );
        }
        for (final r in snapshot.energyRows) {
          batch.insert(
            _db.diveEnergyRecords,
            r.toCompanion(false),
            mode: InsertMode.insertOrReplace,
          );
        }
        for (final r in snapshot.equipmentRows) {
          batch.insert(
            _db.diveEquipment,
            r.toCompanion(false),
            mode: InsertMode.insertOrReplace,
          );
        }
      });
      // Marked pending like every other restored child, for a fresh clock:
      // the verbatim rows carry their pre-operation clocks, which a peer
      // holding a newer copy refuses as stale (#2670).
      for (final (entityType, recordId) in snapshot.batchRestoredChildKeys) {
        await _sync.markRecordPending(
          entityType: entityType,
          recordId: recordId,
          localUpdatedAt: now,
        );
      }
      // Series restored after the batch above: dataSourceRows and diveTanks
      // (both inserted before it) are the series' FK parents and must be
      // back first.
      for (final r in snapshot.profileSeriesRows) {
        await _profileSeries.restoreSeriesRow(r, now: now);
      }
      for (final r in snapshot.tankSeriesRows) {
        await _tankSeries.restoreSeriesRow(r, now: now);
      }
      await _profileSeries.restoreRevisions(snapshot.profileRevisions);
      for (final r in snapshot.weightRows) {
        await _db
            .into(_db.diveWeights)
            .insert(r.toCompanion(false), mode: InsertMode.insertOrReplace);
        await _sync.markRecordPending(
          entityType: 'diveWeights',
          recordId: r.id,
          localUpdatedAt: now,
        );
      }
      for (final r in snapshot.customFieldRows) {
        await _db
            .into(_db.diveCustomFields)
            .insert(r.toCompanion(false), mode: InsertMode.insertOrReplace);
        await _sync.markRecordPending(
          entityType: 'diveCustomFields',
          recordId: r.id,
          localUpdatedAt: now,
        );
      }
      for (final r in snapshot.diveTypeRows) {
        await _db
            .into(_db.diveDiveTypes)
            .insert(r.toCompanion(false), mode: InsertMode.insertOrReplace);
        await _sync.markRecordPending(
          entityType: 'diveDiveTypes',
          recordId: r.id,
          localUpdatedAt: now,
        );
      }
      for (final r in snapshot.diveCourseRows) {
        await _db
            .into(_db.diveCourses)
            .insert(r.toCompanion(false), mode: InsertMode.insertOrReplace);
        await _sync.markRecordPending(
          entityType: 'diveCourses',
          recordId: r.id,
          localUpdatedAt: now,
        );
      }
      for (final r in snapshot.tagRows) {
        await _db
            .into(_db.diveTags)
            .insert(r.toCompanion(false), mode: InsertMode.insertOrReplace);
        await _sync.markRecordPending(
          entityType: 'diveTags',
          recordId: r.id,
          localUpdatedAt: now,
        );
      }
      for (final r in snapshot.buddyRows) {
        await _db
            .into(_db.diveBuddies)
            .insert(r.toCompanion(false), mode: InsertMode.insertOrReplace);
        await _sync.markRecordPending(
          entityType: 'diveBuddies',
          recordId: r.id,
          localUpdatedAt: now,
        );
      }
      // The role junctions (#1221): back to the captured rows on every
      // captured dive, the consolidation's own rows tombstoned.
      await _roleLinks.restoreRows(
        diveIds: [for (final d in snapshot.diveRows) d.id],
        diverRows: snapshot.diverRoleRows,
        buddyRows: snapshot.buddyRoleRows,
      );
      for (final r in snapshot.sightingRows) {
        await _db
            .into(_db.sightings)
            .insert(r.toCompanion(false), mode: InsertMode.insertOrReplace);
        await _sync.markRecordPending(
          entityType: 'sightings',
          recordId: r.id,
          localUpdatedAt: now,
        );
      }
      for (final r in snapshot.eventRows) {
        await _db
            .into(_db.diveProfileEvents)
            .insert(r.toCompanion(false), mode: InsertMode.insertOrReplace);
        await _sync.markRecordPending(
          entityType: 'diveProfileEvents',
          recordId: r.id,
          localUpdatedAt: now,
        );
      }
      for (final r in snapshot.gasSwitchRows) {
        await _db
            .into(_db.gasSwitches)
            .insert(r.toCompanion(false), mode: InsertMode.insertOrReplace);
        await _sync.markRecordPending(
          entityType: 'gasSwitches',
          recordId: r.id,
          localUpdatedAt: now,
        );
      }

      // File the documents under their restored dives again (#2613).
      await DocumentRepository().restoreOwners(
        DocumentOwnerKind.dive,
        snapshot.documentDiveIds,
        movedTo: snapshot.mergedDiveId,
      );

      // Restore media links.
      await restoreMediaDiveLinks(_db, _sync, snapshot.mediaDiveIds, mergedId);

      // Routes and the other records back on their dives (issue #3918).
      await _navTracks.restoreLinks([
        ...snapshot.navTrackRows,
        ...routesLinkedSince,
      ], survivingDiveId: mergedId);
      await _foldLinks.restore([
        ...snapshot.linkedRows,
        ...linkedSince,
      ], now: now);
      // Dive Lab scenarios back on their dives and branch points; one saved
      // on the target since stays on it.
      await _scenarios.restore(
        captured: snapshot.scenarioRows,
        current: scenariosNow,
        survivingDiveId: mergedId,
        offsets: snapshot.foldedDives,
        now: now,
      );
      // Credits, plan links, photo tags' sightings and finding dismissals,
      // the target's own included: its REPLACE above cascades those too.
      await DiveFoldCredits(_db, _sync).restore(
        credits: snapshot.courseCreditRows,
        creditCourses: snapshot.creditCourses,
        planLinks: snapshot.planLinks,
        keptDiveId: mergedId,
        foldOrder: [...snapshot.foldedDives.keys],
        keptCreditsBefore: creditsNow,
        keptDiveSurvives: true,
        now: now,
      );
      await DiveFoldTripCosts(_db, _sync).restore(
        links: snapshot.tripCostLinks,
        keptDiveId: mergedId,
        keptLinksBefore: costLinksNow,
        keptDiveSurvives: true,
        now: now,
      );
      await restoreSightingTags(
        _db,
        _sync,
        snapshot.speciesTagRows,
        keptDiveId: mergedId,
        before: tagsNow,
        now: now,
      );
      await snapshot.findings.restore(_db, _sync, now: now, since: findingsNow);
    });

    SyncEventBus.notifyLocalChange();
  }
}
