import 'package:drift/drift.dart';
import 'package:submersion/core/domain/visibility/effective_visibility_scale.dart';
import 'package:submersion/core/domain/visibility/visibility_range.dart';
import 'package:submersion/features/marine_life/domain/entities/sighting_abundance.dart';
import 'package:submersion/core/constants/enums.dart' as en;
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_child_row_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_water_types.dart';
import 'package:submersion/features/dive_log/data/services/bulk_tank_undo_writer.dart';
import 'package:submersion/features/dive_log/data/services/cylinder_hand_set_fields.dart';
import 'package:submersion/features/dive_log/data/services/hand_set_fields.dart';
import 'package:submersion/features/dive_roles/data/repositories/dive_role_link_repository.dart';
import 'package:submersion/features/dive_log/domain/bulk_edit/bulk_sky_weather_code.dart';
import 'package:submersion/features/dive_log/domain/entities/bulk_edit_request.dart';
import 'package:submersion/features/dive_log/domain/services/tank_regulator_gear.dart';
import 'package:submersion/features/dive_log/domain/entities/bulk_edit_snapshot.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_weight.dart'
    as dw;
import 'package:submersion/features/equipment/domain/entities/gear_provenance.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart'
    as se;
import 'package:submersion/features/trips/data/repositories/trip_date_stretch.dart';
import 'package:submersion/features/trips/domain/services/trip_date_stretch.dart';
import 'package:submersion/features/equipment/data/services/dive_set_bundle_applier.dart';

/// Orchestrates a bulk edit across repositories in a single transaction.
///
/// `DiveTank`, `DiveWeight`, `Sighting` referenced unprefixed here are the Drift
/// row classes (from database.dart); the `dw`/`en`/`se` prefixes are the domain
/// entities/enums.
class BulkDiveEditService {
  BulkDiveEditService(this._diveRepo, this._buddyRepo, this._speciesRepo);

  final DiveRepository _diveRepo;
  final BuddyRepository _buddyRepo;
  final SpeciesRepository _speciesRepo;
  final _sync = SyncRepository();
  final _roleLinks = DiveRoleLinkRepository();
  final _tankUndo = BulkTankUndoWriter();

  /// What a set carries besides gear (issue #4525).
  final _bundles = DiveSetBundleApplier();
  final _childRows = DiveChildRowRepository();

  AppDatabase get _db => DatabaseService.instance.database;

  /// Cylinder rows per [markCylinderHandSetChanges] call, well under
  /// SQLite's bound-variable ceiling.
  static const _markChunk = 900;

  /// Marks the cylinder values this edit changed on [before], the rows as
  /// they were (issue #5057). A chunk at a time: each call binds one
  /// variable per cylinder, and a whole large log's cylinders pass SQLite's
  /// 32,766 ceiling.
  Future<void> _markCylinderChanges(List<DiveTank> before) async {
    for (var i = 0; i < before.length; i += _markChunk) {
      final end = i + _markChunk < before.length
          ? i + _markChunk
          : before.length;
      await markCylinderHandSetChanges(
        _db,
        before.sublist(i, end),
        issueRowClock: _sync.issueRowClock,
      );
    }
  }

  /// Writes [pick]'s band to each of [ids] as the range it covers on that
  /// dive's own scale (issue #5212), its trip's when it has one (#5543), one write per distinct range so a
  /// selection of one water type is a single update, as a range picked
  /// before this split was.
  Future<void> _applyVisibilityBand(
    List<String> ids,
    VisibilityBandPick pick,
  ) async {
    final waterTypes = await readDiveWaterTypes(_db, ids);
    // Read after the scalars are written, so a trip set in this edit counts
    // (issue #5543).
    final tripScales = await readDiveTripVisibilityScales(_db, ids);
    final byRange = <VisibilityRange, List<String>>{};
    for (final id in ids) {
      final range = effectiveVisibilityScale(
        diverScales: pick.scales,
        waterType: waterTypes[id]?.effective,
        tripScale: tripScales[id],
      ).rangeFor(pick.band);
      (byRange[range] ??= []).add(id);
    }
    for (final MapEntry(key: range, value: group) in byRange.entries) {
      await _diveRepo.bulkUpdateFields(
        group,
        DivesCompanion(
          visibilityMeters: const Value(null),
          visibilityMinMeters: Value(range.minM),
          visibilityMaxMeters: Value(range.maxM),
          // A legacy bucket would sit beside the range otherwise.
          visibility: const Value(null),
        ),
      );
    }
  }

  /// The sets an edit puts on its dives, in the order the ops name them: a
  /// whole set, or gear added through one, as the bulk form sends it.
  static List<String> _setsAdded(BulkEditRequest req) {
    final seen = <String>{};
    return [
      for (final op in req.ops)
        ...switch (op) {
          EquipmentSetsOp(mode: BulkCollectionMode.add, :final setIds) =>
            setIds,
          EquipmentOp(mode: BulkCollectionMode.add, :final viaSetId?) => [
            viaSetId,
          ],
          _ => const <String>[],
        },
    ].where(seen.add).toList();
  }

  /// Apply [req] to every dive in [req.diveIds] inside one transaction,
  /// capturing the prior state first. Fires a single local-change notification.
  Future<BulkEditSnapshot> apply(BulkEditRequest req) => ChangeLogScope.bulk(
    DatabaseService.instance.databaseOrNull,
    label: ChangeLogLabels.bulkEdit,
    body: () => _applyInner(req),
  );

  Future<BulkEditSnapshot> _applyInner(BulkEditRequest req) async {
    final ids = req.diveIds;
    if (ids.isEmpty) {
      return const BulkEditSnapshot(priorDiveRows: []);
    }

    // Capture prior state before mutating (reads outside the transaction).
    final priorDiveRows = await (_db.select(
      _db.dives,
    )..where((t) => t.id.isIn(ids))).get();

    Map<String, List<String>>? priorTagIds;
    Map<String, List<String>>? priorDiveTypeIds;
    Map<String, List<String>>? priorCourseIds;
    Map<String, List<GearProvenance>>? priorGear;
    Map<String, List<BuddyWithRole>>? priorBuddies;
    Map<String, List<String>>? priorDiverRoleIds;
    BulkTankUndo? tankUndo;
    List<DiveTank>? priorTankSpecRows;
    Map<String, List<DiveWeight>>? priorWeights;
    Map<String, List<Sighting>>? priorSightings;

    // Nothing is written until this loop ends, so a second op of a kind (the
    // form sends an add and a remove) would read the same rows again.
    for (final op in req.ops) {
      switch (op) {
        case TagsOp():
          if (priorTagIds != null) continue;
          final rows = await (_db.select(
            _db.diveTags,
          )..where((t) => t.diveId.isIn(ids))).get();
          priorTagIds = {for (final id in ids) id: <String>[]};
          for (final r in rows) {
            priorTagIds[r.diveId]!.add(r.tagId);
          }
        case DiveTypesOp():
          priorDiveTypeIds ??= await _priorDiveTypeIds(ids, priorDiveRows);
        // A site adds the dive types its site types stand for, so undo needs
        // them too. Unlinking adds none.
        case SiteOp(:final siteId):
          if (siteId != null) {
            priorDiveTypeIds ??= await _priorDiveTypeIds(ids, priorDiveRows);
          }
        case DiveCoursesOp():
          final current = await _diveRepo.courseIdsForDives(ids);
          priorCourseIds = {
            for (final id in ids) id: current[id] ?? const <String>[],
          };
        case EquipmentOp() || EquipmentSetsOp():
          priorGear ??= await _priorGearOf(ids);
        // Undo needs only who was on each dive and their roles, so the lean
        // reader is enough.
        case BuddiesOp():
          priorBuddies ??= await _buddyRepo.getBuddiesForDivesInChunks(ids);
        case DiverRolesOp():
          priorDiverRoleIds = await _roleLinks.diverRoleIdsForDives(ids);
        // The tanks are captured inside the transaction, below. Their
        // regulators join the gear (issue #5508), so undo needs it too.
        case TanksOp(:final tanks):
          if (regulatorsNewlyOnTanks(const [], tanks).isNotEmpty) {
            priorGear ??= await _priorGearOf(ids);
          }
        case TankSpecsOp():
          // Flat list, not keyed by dive: the restore matches on row id.
          priorTankSpecRows = await (_db.select(
            _db.diveTanks,
          )..where((t) => t.diveId.isIn(ids))).get();
        case WeightsOp() || WeightAmountOp():
          final rows = await (_db.select(
            _db.diveWeights,
          )..where((t) => t.diveId.isIn(ids))).get();
          priorWeights = {for (final id in ids) id: <DiveWeight>[]};
          for (final r in rows) {
            priorWeights[r.diveId]!.add(r);
          }
        case SightingsOp():
          final rows = await (_db.select(
            _db.sightings,
          )..where((t) => t.diveId.isIn(ids))).get();
          priorSightings = {for (final id in ids) id: <Sighting>[]};
          for (final r in rows) {
            priorSightings[r.diveId]!.add(r);
          }
      }
    }

    var tripDateStretches = const <TripDateStretch>[];
    final setsAdded = _setsAdded(req);
    var setFilledWeightIds = const <String>[];
    // A set may fill gaps on tanks a dive already has; these are the rows
    // as they were, kept only for the dives it touches.
    final tankRowsBefore = setsAdded.isEmpty || priorTankSpecRows != null
        ? const <DiveTank>[]
        : await (_db.select(
            _db.diveTanks,
          )..where((t) => t.diveId.isIn(ids))).get();

    await _db.transaction(() async {
      // Inside the transaction, unlike the reads above: a tank a sync merge
      // lands before this point is not the edit's for undo to remove, and one
      // a replace then deletes is one for undo to put back.
      final tankOps = req.ops.whereType<TanksOp>();
      // A set can insert cylinders on a dive that has none, as a TanksOp
      // does.
      final tanksBefore = tankOps.isEmpty && setsAdded.isEmpty
          ? null
          : await _tankUndo.tankIdsOf(ids);
      // Only a replace deletes tanks, and with them what they recorded.
      if (tankOps.any((op) => op.mode == BulkCollectionMode.replace)) {
        tankUndo = await _tankUndo.captureReplaced(ids);
      }
      // The site goes first: its snap fills in water type, entry/exit and
      // dive types, and every row the diver set in this edit then lands on
      // top of it (#3657).
      for (final op in req.ops.whereType<SiteOp>()) {
        await _diveRepo.bulkSetSite(ids, op.siteId);
      }
      final band = req.visibilityBand;
      if (req.hasScalarChanges || band != null) {
        // Read here, after the site's snap, so only what the diver set is
        // compared: the computer-written values this edit changes are theirs
        // from now on, kept by a re-parse or resync (issue #4909).
        final rowsBefore = await (_db.select(
          _db.dives,
        )..where((t) => t.id.isIn(ids))).get();
        if (req.hasScalarChanges) {
          await _diveRepo.bulkUpdateFields(ids, req.scalars);
          // A sky this edit changes drops that dive's forecast code, as the
          // dive editor does (issue #5683); undo restores the whole row.
          final skyChanged = [
            for (final row in rowsBefore)
              if (clearsWeatherCode(req.scalars, row)) row.id,
          ];
          await _diveRepo.bulkUpdateFields(
            skyChanged,
            const DivesCompanion(weatherCode: Value(null)),
          );
        }
        // After the site and the scalars, so a water type either one set
        // decides the scale (issue #5212).
        if (band != null) await _applyVisibilityBand(ids, band);
        await markHandSetChanges(_db, rowsBefore);
      }
      // Only the dives this edit moves: one already on the trip stays where
      // the diver left it, outside the dates or not.
      final trip = req.scalars.tripId;
      if (trip.present && trip.value != null) {
        tripDateStretches = await stretchTripsToCoverDives(_db, _sync, [
          for (final row in priorDiveRows)
            if (row.tripId != trip.value) row.id,
        ], now: DateTime.now().millisecondsSinceEpoch);
      }
      if (req.notesAppend != null && req.notesAppend!.isNotEmpty) {
        await _diveRepo.bulkAppendNotes(ids, req.notesAppend!);
      }
      // Gear the diver takes off in this edit stays off, even when a
      // cylinder it puts on names it as a regulator (issue #5508).
      final gearRemoved = {
        for (final op in req.ops)
          if (op case EquipmentOp(
            mode: BulkCollectionMode.remove,
            :final equipmentIds,
          ))
            ...equipmentIds,
      };
      for (final op in req.ops) {
        await _applyOp(ids, op, gearRemoved: gearRemoved);
      }
      // The weights and cylinders of the sets just put on, once their gear
      // is: only where a dive has none of its own (issue #4525).
      if (setsAdded.isNotEmpty) {
        final filledTankDiveIds = <String>{};
        // Read after the ops above, so only what the sets fill in is
        // compared: a cylinder value a set fills is the diver's, as the dive
        // page's Save marks it (issue #5057).
        final cylindersBeforeFill = await (_db.select(
          _db.diveTanks,
        )..where((t) => t.diveId.isIn(ids))).get();
        final applied = await _bundles.applyToDives(
          diveIds: ids,
          setIds: setsAdded,
          notify: false,
        );
        final filledWeightDiveIds = <String>[];
        for (final MapEntry(key: id, value: wrote) in applied.entries) {
          if (wrote.weights) filledWeightDiveIds.add(id);
          if (wrote.tanks) filledTankDiveIds.add(id);
        }
        // Those dives had no weights, so every row on them now is the
        // set's: undo removes these rows and nothing added later.
        if (filledWeightDiveIds.isNotEmpty) {
          setFilledWeightIds = [
            for (final row in await (_db.select(
              _db.diveWeights,
            )..where((w) => w.diveId.isIn(filledWeightDiveIds))).get())
              row.id,
          ];
        }
        final touched = [
          for (final row in tankRowsBefore)
            if (filledTankDiveIds.contains(row.diveId)) row,
        ];
        if (touched.isNotEmpty) priorTankSpecRows = touched;
        await _markCylinderChanges([
          for (final row in cylindersBeforeFill)
            if (filledTankDiveIds.contains(row.diveId)) row,
        ]);
      }
      if (tanksBefore != null) {
        final tanksAfter = await _tankUndo.tankIdsOf(ids);
        tankUndo = (tankUndo ?? const BulkTankUndo()).copyWith(
          createdTankIds: tanksAfter.difference(tanksBefore).toList(),
        );
      }
    });

    SyncEventBus.notifyLocalChange();

    return BulkEditSnapshot(
      priorDiveRows: priorDiveRows,
      priorTagIds: priorTagIds,
      priorDiveTypeIds: priorDiveTypeIds,
      priorCourseIds: priorCourseIds,
      priorGear: priorGear,
      priorBuddies: priorBuddies,
      priorDiverRoleIds: priorDiverRoleIds,
      tankUndo: tankUndo,
      priorTankSpecRows: priorTankSpecRows,
      priorWeights: priorWeights,
      priorSightings: priorSightings,
      tripDateStretches: tripDateStretches,
      setFilledWeightIds: setFilledWeightIds,
    );
  }

  /// Reverse a prior [apply]: restore each dive's prior scalar columns and the
  /// prior membership of every touched collection. One transaction, one notify.
  Future<void> undo(BulkEditSnapshot snapshot) => ChangeLogScope.bulk(
    DatabaseService.instance.databaseOrNull,
    label: ChangeLogLabels.bulkEdit,
    body: () => _undoInner(snapshot),
  );

  Future<void> _undoInner(BulkEditSnapshot snapshot) async {
    if (snapshot.priorDiveRows.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final ids = snapshot.priorDiveRows.map((r) => r.id).toList();

    await _db.transaction(() async {
      // Restore scalar columns from the full prior row (nullToAbsent: false so
      // prior NULLs are restored), with a fresh updatedAt so the undo wins LWW.
      for (final row in snapshot.priorDiveRows) {
        await (_db.update(_db.dives)..where((t) => t.id.equals(row.id))).write(
          row.toCompanion(false).copyWith(updatedAt: Value(now)),
        );
        await _sync.markRecordPending(
          entityType: 'dives',
          recordId: row.id,
          localUpdatedAt: now,
        );
      }
      await restoreStretchedTripDates(
        _db,
        _sync,
        snapshot.tripDateStretches,
        now: now,
      );

      final diverRoles = snapshot.priorDiverRoleIds;
      if (diverRoles != null) {
        for (final id in ids) {
          await _roleLinks.writeDiverRoles(id, diverRoles[id] ?? const []);
        }
      }
      final tags = snapshot.priorTagIds;
      if (tags != null) {
        for (final id in ids) {
          await _diveRepo.bulkReplaceTags([id], tags[id] ?? const []);
        }
      }
      final diveTypes = snapshot.priorDiveTypeIds;
      if (diveTypes != null) {
        for (final id in ids) {
          await _diveRepo.bulkReplaceDiveTypes([id], diveTypes[id] ?? const []);
        }
      }
      // After the dive rows, whose representative course_id the replace then
      // rewrites from the restored set (#2515).
      final courses = snapshot.priorCourseIds;
      if (courses != null) {
        for (final id in ids) {
          await _diveRepo.bulkReplaceCourses([id], courses[id] ?? const []);
        }
      }
      final gear = snapshot.priorGear;
      if (gear != null) {
        for (final id in ids) {
          await _diveRepo.replaceGearRows(id, gear[id] ?? const []);
        }
      }
      final buddies = snapshot.priorBuddies;
      if (buddies != null) {
        for (final id in ids) {
          await _buddyRepo.bulkReplaceBuddies([id], buddies[id] ?? const []);
        }
      }
      final tankUndo = snapshot.tankUndo;
      if (tankUndo != null) {
        await _tankUndo.undo(tankUndo);
      }
      final tankSpecRows = snapshot.priorTankSpecRows;
      if (tankSpecRows != null) {
        await _diveRepo.bulkRestoreTankRows(tankSpecRows);
      }
      final weights = snapshot.priorWeights;
      if (weights != null) {
        for (final id in ids) {
          await _diveRepo.bulkReplaceWeights([
            id,
          ], _weightsFromRows(weights[id] ?? const []));
        }
      } else {
        // Only the rows a set wrote; the rest of each dive's weights stay.
        for (final id in snapshot.setFilledWeightIds) {
          await _childRows.deleteWeight(id);
        }
      }
      final sightings = snapshot.priorSightings;
      if (sightings != null) {
        for (final id in ids) {
          await _speciesRepo.bulkReplaceSightings([
            id,
          ], _sightingsFromRows(sightings[id] ?? const []));
        }
      }
    });

    SyncEventBus.notifyLocalChange();
  }

  /// Each of [ids]' gear rows with their provenance, for undo to restore.
  Future<Map<String, List<GearProvenance>>> _priorGearOf(
    List<String> ids,
  ) async {
    final rows = await (_db.select(
      _db.diveEquipment,
    )..where((t) => t.diveId.isIn(ids))).get();
    final gear = {for (final id in ids) id: <GearProvenance>[]};
    for (final r in rows) {
      gear[r.diveId]!.add(
        GearProvenance(
          equipmentId: r.equipmentId,
          viaEquipmentId: r.viaEquipmentId,
          viaSetId: r.viaSetId,
        ),
      );
    }
    return gear;
  }

  /// [ids] that still name an equipment row, in order. An extra regulator
  /// is kept as JSON on its cylinder with no foreign key, so one deleted
  /// since the form loaded must not fail the gear row it would write.
  Future<List<String>> _existingEquipmentIds(List<String> ids) async {
    if (ids.isEmpty) return const [];
    final found = {
      for (final row
          in await (_db.selectOnly(_db.equipment)
                ..addColumns([_db.equipment.id])
                ..where(_db.equipment.id.isIn(ids)))
              .get())
        row.read(_db.equipment.id),
    };
    return [
      for (final id in ids)
        if (found.contains(id)) id,
    ];
  }

  /// The dives of [ids] with no cylinder.
  Future<List<String>> _divesWithoutTanks(List<String> ids) async {
    final withTanks = {
      for (final row
          in await (_db.selectOnly(_db.diveTanks, distinct: true)
                ..addColumns([_db.diveTanks.diveId])
                ..where(_db.diveTanks.diveId.isIn(ids)))
              .get())
        row.read(_db.diveTanks.diveId),
    };
    return [
      for (final id in ids)
        if (!withTanks.contains(id)) id,
    ];
  }

  /// [gearRemoved] is the gear an equipment op of the same edit takes off,
  /// which a cylinder's regulators do not put back.
  Future<void> _applyOp(
    List<String> ids,
    BulkCollectionOp op, {
    Set<String> gearRemoved = const {},
  }) async {
    switch (op) {
      case TagsOp(:final mode, :final tagIds):
        switch (mode) {
          case BulkCollectionMode.add:
            await _diveRepo.bulkAddTags(ids, tagIds);
          case BulkCollectionMode.remove:
            await _diveRepo.bulkRemoveTags(ids, tagIds);
          case BulkCollectionMode.replace:
            await _diveRepo.bulkReplaceTags(ids, tagIds);
          case BulkCollectionMode.update:
            throw UnsupportedError('Tags have no in-place update');
        }
      case DiveTypesOp(:final mode, :final diveTypeIds):
        switch (mode) {
          case BulkCollectionMode.add:
            await _diveRepo.bulkAddDiveTypes(ids, diveTypeIds);
          case BulkCollectionMode.remove:
            await _diveRepo.bulkRemoveDiveTypes(ids, diveTypeIds);
          case BulkCollectionMode.replace:
            await _diveRepo.bulkReplaceDiveTypes(ids, diveTypeIds);
          case BulkCollectionMode.update:
            throw UnsupportedError('Dive types have no in-place update');
        }
      case DiveCoursesOp(:final mode, :final courseIds):
        switch (mode) {
          case BulkCollectionMode.add:
            await _diveRepo.bulkAddCourses(ids, courseIds);
          case BulkCollectionMode.remove:
            await _diveRepo.bulkRemoveCourses(ids, courseIds);
          case BulkCollectionMode.replace:
            await _diveRepo.bulkReplaceCourses(ids, courseIds);
          case BulkCollectionMode.update:
            throw UnsupportedError('Courses have no in-place update');
        }
      case EquipmentOp(:final mode, :final equipmentIds, :final viaSetId):
        switch (mode) {
          case BulkCollectionMode.add:
            await _diveRepo.bulkAddEquipment(
              ids,
              equipmentIds,
              viaSetId: viaSetId,
            );
          case BulkCollectionMode.remove:
            await _diveRepo.bulkRemoveEquipment(ids, equipmentIds);
          case BulkCollectionMode.replace:
            await _diveRepo.bulkReplaceEquipment(ids, equipmentIds);
          case BulkCollectionMode.update:
            throw UnsupportedError('Equipment has no in-place update');
        }
      case EquipmentSetsOp(:final mode, :final setIds):
        switch (mode) {
          case BulkCollectionMode.add:
            await _diveRepo.bulkAddEquipmentSets(ids, setIds);
          case BulkCollectionMode.remove:
            await _diveRepo.bulkRemoveEquipmentSets(ids, setIds);
          case BulkCollectionMode.replace || BulkCollectionMode.update:
            throw UnsupportedError('Equipment sets are added or removed only');
        }
      case BuddiesOp(:final mode, :final buddies, :final overwriteRole):
        switch (mode) {
          case BulkCollectionMode.add:
            await _buddyRepo.bulkAddBuddies(
              ids,
              buddies,
              overwriteRole: overwriteRole,
            );
          case BulkCollectionMode.remove:
            await _buddyRepo.bulkRemoveBuddies(
              ids,
              buddies.map((b) => b.buddy.id).toList(),
            );
          case BulkCollectionMode.replace:
            await _buddyRepo.bulkReplaceBuddies(ids, buddies);
          case BulkCollectionMode.update:
            // Role-only: rewrite the links each dive already has and insert
            // nothing, so changing the role of a buddy who is on some of the
            // selection cannot add them to the rest (#1220). A role change
            // that SHOULD travel with membership still rides
            // add + overwriteRole (#893).
            await _buddyRepo.bulkUpdateBuddyRoles(ids, buddies);
        }
      // Applied ahead of the scalars and every other op, in [apply].
      case SiteOp():
        break;
      case DiverRolesOp(:final roleIds):
        final now = DateTime.now().millisecondsSinceEpoch;
        for (final id in ids) {
          await _roleLinks.writeDiverRoles(id, roleIds, now: now);
        }
      // Owned collections never support remove; reject it explicitly so a
      // misconstructed op fails fast instead of silently doing an add. Tanks
      // additionally support an in-place update, carried by TankSpecsOp.
      case TanksOp(:final mode, :final tanks, :final onlyIfEmpty):
        // A regulator chosen on a cylinder joins the gear of each dive that
        // takes the cylinder, as on the dive page (issue #5508). Read before
        // the add: only a dive with no cylinders takes an only-if-empty add.
        final regulatorIds = [
          for (final id in regulatorsNewlyOnTanks(const [], tanks))
            if (!gearRemoved.contains(id)) id,
        ];
        final receiving =
            regulatorIds.isEmpty ||
                mode != BulkCollectionMode.add ||
                !onlyIfEmpty
            ? ids
            : await _divesWithoutTanks(ids);
        switch (mode) {
          case BulkCollectionMode.replace:
            await _diveRepo.bulkReplaceTanks(ids, tanks);
          case BulkCollectionMode.add:
            await _diveRepo.bulkAddTanks(ids, tanks, onlyIfEmpty: onlyIfEmpty);
          case BulkCollectionMode.remove:
            throw UnsupportedError(
              'Tanks support only add/replace, not remove',
            );
          case BulkCollectionMode.update:
            // In-place spec edits arrive as TankSpecsOp, which carries the
            // field mask a plain tank list cannot express.
            throw UnsupportedError('Use TankSpecsOp to update tanks in place');
        }
        await _diveRepo.bulkAddEquipment(
          receiving,
          await _existingEquipmentIds(regulatorIds),
        );
      case TankSpecsOp(:final specs, :final fields, :final slotRoles):
        // Read here, inside the transaction, so only what this edit set is
        // compared: a cylinder value it changes is the diver's from now on,
        // kept by a re-parse or resync, as the dive page's Save marks it
        // (issue #5057). Undo restores the rows, marks included. Cylinders
        // an add or replace inserts are new, so nothing is marked there.
        final rowsBefore = await (_db.select(
          _db.diveTanks,
        )..where((t) => t.diveId.isIn(ids))).get();
        await _diveRepo.bulkUpdateTankSpecs(
          ids,
          specs,
          fields,
          slotRoles: slotRoles,
        );
        await _markCylinderChanges(rowsBefore);
      case WeightsOp(:final mode, :final weights):
        switch (mode) {
          case BulkCollectionMode.replace:
            await _diveRepo.bulkReplaceWeights(ids, weights);
          case BulkCollectionMode.add:
            await _diveRepo.bulkAddWeights(ids, weights);
          case BulkCollectionMode.remove:
            throw UnsupportedError(
              'Weights support only add/replace, not remove',
            );
          case BulkCollectionMode.update:
            throw UnsupportedError('Weights have no in-place update');
        }
      case WeightAmountOp(:final amountKg, :final newRowType):
        for (final id in ids) {
          await _diveRepo.setSingleWeightAmount(
            id,
            amountKg,
            newRowType: newRowType,
          );
        }
      case SightingsOp(:final mode, :final sightings):
        switch (mode) {
          case BulkCollectionMode.replace:
            await _speciesRepo.bulkReplaceSightings(ids, sightings);
          case BulkCollectionMode.add:
            await _speciesRepo.bulkAddSightings(ids, sightings);
          case BulkCollectionMode.remove:
            throw UnsupportedError(
              'Sightings support only add/replace, not remove',
            );
          case BulkCollectionMode.update:
            throw UnsupportedError('Sightings have no in-place update');
        }
    }
  }

  /// Each dive's dive types before the edit, for undo. Ordered by createdAt so
  /// undo restores the original representative (the first type), matching
  /// _diveTypesForDives.
  Future<Map<String, List<String>>> _priorDiveTypeIds(
    List<String> ids,
    List<Dive> priorDiveRows,
  ) async {
    final rows =
        await (_db.select(_db.diveDiveTypes)
              ..where((t) => t.diveId.isIn(ids))
              ..orderBy([(t) => OrderingTerm(expression: t.createdAt)]))
            .get();
    final prior = {for (final id in ids) id: <String>[]};
    for (final r in rows) {
      prior[r.diveId]!.add(r.diveTypeId);
    }
    // Legacy dives with no junction rows: seed from the representative
    // column so undo restores their type instead of recreational.
    for (final row in priorDiveRows) {
      if (prior[row.id]!.isEmpty) {
        prior[row.id]!.add(row.diveType);
      }
    }
    return prior;
  }

  // Map Drift rows back to the domain objects the bulk-replace methods consume.
  List<dw.DiveWeight> _weightsFromRows(List<DiveWeight> rows) => [
    for (final r in rows)
      dw.DiveWeight(
        id: '',
        diveId: '',
        weightType: en.WeightType.values.firstWhere(
          (e) => e.name == r.weightType,
          orElse: () => en.WeightType.values.first,
        ),
        amountKg: r.amountKg,
        notes: r.notes,
        label: r.label,
        side: en.weightSideFromName(r.side),
      ),
  ];

  List<se.Sighting> _sightingsFromRows(List<Sighting> rows) => [
    for (final r in rows)
      se.Sighting(
        id: '',
        diveId: '',
        speciesId: r.speciesId,
        speciesName: '',
        abundance: SightingAbundance.fromStorage(r.abundance),
        count: r.count,
        notes: r.notes,
        // Undo puts back the diver's times too (issue #5092).
        seenAtSeconds: r.seenAtSeconds,
      ),
  ];
}
