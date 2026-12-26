import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/changed_columns.dart';
import 'package:submersion/features/dive_log/data/services/hose_row_values.dart';
import 'package:submersion/features/dive_log/data/services/user_event_preservation.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/starting_gas_switch_repair.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_import/data/services/imported_profile_readers.dart';
import 'package:submersion/features/dive_import/data/services/missing_computer_attacher.dart';
import 'package:submersion/features/dive_import/data/services/parsed_profile_event_mapper.dart';
import 'package:submersion/features/dive_import/data/services/restored_source_attribution.dart';
import 'package:submersion/features/dive_import/data/services/resynced_dive_start.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/safety_findings_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_source_links.dart';
import 'package:submersion/features/dive_log/data/services/cylinder_hand_set_fields.dart';
import 'package:submersion/features/dive_log/data/services/hand_set_fields.dart';
import 'package:submersion/features/dive_log/data/services/hand_set_snapshot.dart';
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample_point.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;
import 'package:submersion/features/dive_log/domain/entities/computer_tissue_snapshot.dart';
import 'package:submersion/features/dive_log/domain/services/bottom_time_calculator.dart';
import 'package:submersion/features/dive_log/domain/services/hydrotank_role_upgrade.dart';
import 'package:submersion/features/dive_import/domain/dive_resync_failure.dart';
import 'package:submersion/features/dive_log/domain/services/profile_depth_summary.dart';
import 'package:submersion/features/dive_log/domain/services/source_ownership.dart';
import 'package:submersion/features/dive_log/domain/services/supply_role_upgrade.dart';
import 'package:submersion/features/dive_log/data/repositories/stored_tank_serial_fill.dart';
import 'package:submersion/features/dive_log/domain/services/transmitter_serial.dart';
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';
import 'package:submersion/features/transmitters/data/services/transmitter_auto_registrar.dart';
import 'package:submersion/features/universal_import/data/services/import_tank_defaults.dart';
import 'package:submersion/features/universal_import/data/services/imported_tank_pressure_clean_up.dart';
import 'package:submersion/features/universal_import/data/services/shearwater_transmitter_serials.dart'
    show readingsMovedOffKey;
import 'package:submersion/features/dive_import/data/services/resync_tank_identity.dart';
import 'package:submersion/features/dive_import/data/services/stored_source_dive_finder.dart';
import 'package:submersion/features/trips/data/repositories/trip_date_stretch.dart';

/// Outcome of one [DiveReimportService.applyReimport] call.
class DiveReimportResult {
  final bool updated;
  final DiveResyncFailure? skippedReason;

  /// True when the write went ahead but the dive's profile, gas switches and
  /// tank pressures were deliberately left alone because this source does not
  /// own them. The same signal `ReparseService` reports as `profilesPreserved`
  /// (#1164): callers must not tell the diver the dive was rewritten.
  final bool profilePreserved;

  /// Further computers the fresh parse carried and the dive did not, added
  /// as sources of their own (issue #2672). A dive imported before the
  /// importer kept every computer gains them on its first resync.
  final int computersAdded;

  /// True when nothing was written because the dive's start or primary
  /// source changed after the file was matched to it: the lookup is stale,
  /// and a fresh one may succeed.
  final bool stale;

  const DiveReimportResult.updated({
    this.profilePreserved = false,
    this.computersAdded = 0,
  }) : updated = true,
       skippedReason = null,
       stale = false;

  const DiveReimportResult.skipped(this.skippedReason)
    : updated = false,
      profilePreserved = false,
      computersAdded = 0,
      stale = false;

  const DiveReimportResult.stale()
    : updated = false,
      skippedReason = DiveResyncFailure.diveChanged,
      profilePreserved = false,
      computersAdded = 0,
      stale = true;
}

/// Thrown inside a resync's write when its lookup's [ResyncBasis] no longer
/// holds, to roll the write back.
class _StaleLookup implements Exception {
  const _StaleLookup();
}

/// Writes a freshly re-parsed file-import payload back onto an EXISTING
/// dive, touching only the data this source actually owns.
///
/// The boundary is the one `ReparseService` draws for a dive-computer
/// re-parse, and this path draws it identically on purpose. Diver-authored
/// fields are never read from the parse, let alone written: notes, buddy,
/// site, rating, tags, trip, course, equipment, weights, sightings, dive
/// types and the dive's name.
///
/// Everything the computer reported is rewritten from the fresh parse,
/// unconditionally -- summary depths, the clock, runtime, bottom time, dive
/// mode, O2 exposure, deco model and gradient factors, and the profile,
/// events, gas switches and tank pressures this source owns. A value the
/// fixed parse no longer reports is CLEARED rather than left to contradict
/// the rest of the dive. That is what a re-parse does, and replaying the
/// file is the same operation: the fix is the point, and a summary half
/// from the old parser is not a state the diver asked for. The exception is
/// a value the diver set by hand (issue #4909): it stays, as a re-parse
/// keeps it, unless the diver chose the file's value for it.
///
/// `gas_switches`/`tank_pressure_series` both `ON DELETE CASCADE` off
/// `dive_tanks.id` (#276) -- tank ids must be preserved by `tankOrder`,
/// never delete+recreate.
/// The tank defaults a file import fills its cylinders from when the diver
/// opted in ("Also apply to imported dives"): the default tank preset, null
/// when none is set, and the default start pressure.
typedef ResyncTankDefaults = ({TankPresetEntity? preset, double startPressure});

class DiveReimportService {
  final AppDatabase db;
  final _uuid = const Uuid();
  static const _log = LoggerService('DiveReimportService');

  DiveReimportService({
    required this.db,
    this.trimTankPressureAtSurfacing = true,
    Future<ResyncTankDefaults?> Function()? tankDefaultsLoader,
    SyncRepository? syncRepository,
    ProfileSeriesRepository? profileSeries,
    TankPressureRepository? tankPressureRepository,
    MissingComputerAttacher? missingComputers,
  }) : _tankDefaultsLoader = tankDefaultsLoader,
       _syncRepository = syncRepository ?? SyncRepository(database: db),
       _profileSeries = profileSeries ?? ProfileSeriesRepository(database: db),
       _tankPressureRepository =
           tankPressureRepository ?? TankPressureRepository(database: db),
       _missingComputers = missingComputers ?? MissingComputerAttacher(db: db);

  /// The diver's preference for reading cylinder end pressure at the moment
  /// of surfacing rather than at the end of the recording (issue #1092). The
  /// import applies it, so a resync applies it too (issue #5519), as a
  /// dive-computer re-parse does.
  final bool trimTankPressureAtSurfacing;

  /// The import's tank defaults, null when the diver has not opted in. A
  /// cylinder the resync adds takes them, as the import's cylinders did.
  final Future<ResyncTankDefaults?> Function()? _tankDefaultsLoader;

  final SyncRepository _syncRepository;
  final ProfileSeriesRepository _profileSeries;
  final TankPressureRepository _tankPressureRepository;
  final MissingComputerAttacher _missingComputers;

  /// Values the diver set by hand stay, the dive's (issue #4909) and its
  /// cylinders' (issue #5057), unless named in [replaceHandSet], the values
  /// the diver chose the file's value for after [previewHandSetChanges].
  ///
  /// With [startSetByHand] the dive's start counts as set by hand though no
  /// mark says so: the diver moved it before marks were stored, and this
  /// write stores the mark (issue #5523).
  ///
  /// With [basis], what the lookup that found [diveData] was made from, the
  /// write goes ahead only while it still holds; otherwise it writes nothing
  /// and returns [DiveReimportResult.stale], since the file was matched to a
  /// start or a source that has changed since.
  Future<DiveReimportResult> applyReimport({
    required String diveId,
    required Map<String, dynamic> diveData,
    required DateTime now,
    Iterable<HandSetReviewChange> replaceHandSet = const [],
    bool startSetByHand = false,
    ResyncBasis? basis,
  }) async {
    final diveRow = await (db.select(
      db.dives,
    )..where((t) => t.id.equals(diveId))).getSingleOrNull();
    if (diveRow == null) {
      return const DiveReimportResult.skipped(DiveResyncFailure.diveMissing);
    }
    final fileData = _withImportPressureCleanUp(diveData);

    var profilePreserved = false;
    DiveDataSourcesData? primarySource;
    // The stored cylinder each file cylinder was paired with, for the
    // computers added after the commit (null when this resync paired none).
    List<String?>? fileTankIds;
    Future<void> rewrite() async {
      if (basis != null &&
          await StoredSourceDiveFinder.basisNow(db, diveId) != basis) {
        throw const _StaleLookup();
      }
      final sourceRows = await (db.select(
        db.diveDataSources,
      )..where((t) => t.diveId.equals(diveId))).get();
      DiveDataSourcesData? primary;
      for (final row in sourceRows) {
        if (row.isPrimary) {
          primary = row;
          break;
        }
      }

      final ownsEverything = _ownsEverything(sourceRows);
      profilePreserved = !ownsEverything;
      primarySource = primary;

      // Outside the ownership gate, inside a primary-source one: the dive's
      // summary belongs to whichever source is primary, which on a resync is
      // the row that names the stored file, save the depths of a live edit
      // (see [_updateDiveRow]). `ReparseService` writes the dive row on
      // exactly this rule. A dive with no primary row has nobody claiming to
      // have authored the summary, so nothing overwrites it.
      if (primary != null || sourceRows.isEmpty) {
        // Read again inside the transaction: the marks a write landing
        // since the read above made are the ones to keep (issue #4909).
        final rowBefore = await (db.select(
          db.dives,
        )..where((t) => t.id.equals(diveId))).getSingle();
        await _updateDiveRow(
          diveRow: rowBefore,
          diveData: fileData,
          now: now,
          replaceHandSet: replaceHandSet.whereType<HandSetChange>(),
          source: primary,
          startSetByHand: startSetByHand,
          startFollowsEntry: startFollowsEntry(rowBefore, sourceRows),
        );
        // A dive still holding a fill's planned start beside the computer's
        // entry starts at the entry, as the import and every peer's sync
        // apply leave it (issue #5702).
        await repairResyncedDiveStart(
          db,
          _syncRepository,
          diveId: diveId,
          now: now,
        );
        // A file whose start puts the dive on another day takes its trip
        // along, as the dive editor's Save does.
        await stretchTripForMovedDive(
          db,
          _syncRepository,
          before: rowBefore,
          now: now.millisecondsSinceEpoch,
        );
      }

      if (ownsEverything) {
        final tanks = await _carryOverTanks(
          diveId: diveId,
          sourceId: primary?.id,
          diveData: fileData,
          rawDiveData: diveData,
          now: now,
          replaceCylinders: replaceHandSet.whereType<CylinderHandSetChange>(),
        );
        fileTankIds = tanks.idsByIndex;

        final insertedSwitchIds = await _replaceGasSwitches(
          diveId: diveId,
          diveData: fileData,
          tanks: tanks,
          now: now,
        );

        await _replaceTankPressures(
          diveId: diveId,
          diveData: fileData,
          tanks: tanks,
          sourceId: primary?.id,
        );

        await _replaceProfile(
          diveId: diveId,
          diveData: fileData,
          source: primary,
          now: now,
        );

        // After the profile, whose first sample opens the start window.
        await _settleGasSwitches(
          diveId: diveId,
          insertedIds: insertedSwitchIds,
          now: now,
        );

        await _replaceProfileEvents(
          diveId: diveId,
          diveData: fileData,
          source: sourceRows.firstOrNull,
          now: now,
        );

        // A tank the file gained is new, with no source yet (v251, issue
        // #2716); the dive's sources are already in place. Only a cylinder
        // this resync wrote: one the diver added and the file left alone
        // keeps its clock (issue #5529).
        await attributeTankSources(
          db,
          _syncRepository,
          diveId,
          now: now.millisecondsSinceEpoch,
          only: tanks.written,
        );
      }

      await _updateDataSourceSnapshot(
        primary: primary,
        diveData: fileData,
        now: now,
      );

      // Drop the stored safety review when this resync rewrote what it
      // graded, the dive row or the profile and what hangs off it, so it
      // recomputes on next view, as a re-parse's does (#1641). A dive left
      // wholly alone keeps a review that is still valid.
      if (primary != null || sourceRows.isEmpty || ownsEverything) {
        await SafetyFindingsRepository.clearReviewForDive(
          db,
          _syncRepository,
          diveId,
        );
      }
    }

    // Filed under a resync entry of its own, so the History entry keeps the
    // profile and pressure series this replaces and notes the ones it
    // writes, and a revert swaps them back (issue #5518), as a re-parse's
    // does (issue #4848). The change log's context is database-wide, so it
    // is installed and restored inside the write transaction: no other
    // writer can join the entry.
    final String? operationId;
    try {
      operationId = await db.transaction(
        () => ChangeLogScope.bulk(
          db,
          label: ChangeLogLabels.resync,
          body: () async {
            await rewrite();
            return ChangeLogScope.currentOperationId;
          },
        ),
      );
    } on _StaleLookup {
      return const DiveReimportResult.stale();
    }

    final computersAdded = await _inResyncEntry(
      diveId: diveId,
      operationId: operationId,
      body: () async {
        // A serial the resync just gave a cylinder gets its Transmitter
        // item, as an import's does (#3676), and may be one the diver has
        // set up (issue #4388). Best-effort, after the commit, like the
        // computers.
        await settleTransmittersForDives([diveId]);
        return _addMissingComputers(
          diveId: diveId,
          diveData: fileData,
          primary: primarySource,
          fileTankIds: fileTankIds,
          now: now,
        );
      },
    );
    // Once, after every write the resync files, so sync picks the dive up
    // whole.
    SyncEventBus.notifyLocalChange();
    return DiveReimportResult.updated(
      profilePreserved: profilePreserved,
      computersAdded: computersAdded,
    );
  }

  /// Runs [body], the best-effort work after a resync's commit, under the
  /// resync's entry [operationId], so a revert from History takes back the
  /// computers and transmitters it added with the rest (issue #5518). Its
  /// own transaction keeps another writer out of that entry. The resync has
  /// committed, so a failure here is logged and costs only what [body]
  /// would have added.
  Future<int> _inResyncEntry({
    required String diveId,
    required String? operationId,
    required Future<int> Function() body,
  }) async {
    try {
      return await db.transaction(
        () => ChangeLogScope.bulk(
          db,
          label: ChangeLogLabels.resync,
          reopenId: operationId,
          body: body,
        ),
      );
    } catch (e, stackTrace) {
      _log.error(
        'Resync of dive $diveId could not finish its follow-up writes',
        error: e,
        stackTrace: stackTrace,
      );
      return 0;
    }
  }

  /// Adds the computers the fresh parse carries and the dive lacks, after
  /// the primary's own data is rewritten: a dive holding one source still
  /// owns its strand then, so its samples are refreshed first (issue #2672).
  ///
  /// Best-effort: the resync above has already committed, so a failure here
  /// costs the added computers, never the resync itself.
  Future<int> _addMissingComputers({
    required String diveId,
    required Map<String, dynamic> diveData,
    required DiveDataSourcesData? primary,
    required List<String?>? fileTankIds,
    required DateTime now,
  }) async {
    if (primary == null) return 0;
    try {
      return await _missingComputers.attach(
        diveId: diveId,
        // Without the file's start: the attacher re-bases a computer by how
        // far another file's clock puts the dive, but this file is the
        // dive's own recording, so a start the diver kept is a correction,
        // not a later reading (issue #5523).
        diveData: {...diveData}..remove('dateTime'),
        sourceFileName: primary.sourceFileName,
        sourceFileFormat: primary.sourceFileFormat ?? 'uddf',
        tankIdsByFileIndex: fileTankIds,
        now: now,
      );
    } catch (e, stackTrace) {
      _log.error(
        'Resync of dive $diveId could not add its further computers',
        error: e,
        stackTrace: stackTrace,
      );
      return 0;
    }
  }

  static double? _asDouble(Object? v) => v is num ? v.toDouble() : null;

  /// Every parser that emits `entryTime` (only `uddf_full_import_service.dart`
  /// does) hands over a real [DateTime]; no parser emits `exitTime` at all,
  /// but it shares the same shape when present.
  static DateTime? _asDateTime(Object? v) => v is DateTime ? v : null;

  static int? _asInt(Object? v) => v is int ? v : null;

  static String? _asString(Object? v) => v is String ? v : null;

  /// [v] as a size or pressure, null unless it is positive: a file's 0 is
  /// "not given", as the import's tank defaults read it.
  static double? _positive(Object? v) {
    final value = _asDouble(v);
    return value != null && value > 0 ? value : null;
  }

  /// A cylinder material as stored: a parser gives a [TankMaterial] or its
  /// name.
  static String? _materialName(Object? v) => switch (v) {
    final TankMaterial material => material.name,
    final String name => TankMaterial.values.asNameMap()[name]?.name,
    _ => null,
  };

  /// The import's tank defaults, or none when the diver has not opted in or
  /// they cannot be read: a resync never fails over a cylinder default.
  Future<ResyncTankDefaults?> _loadTankDefaults() async {
    final loader = _tankDefaultsLoader;
    if (loader == null) return null;
    try {
      return await loader();
    } catch (e, st) {
      _log.warning(
        'Import tank defaults unavailable; adding cylinders without them',
        error: e,
        stackTrace: st,
      );
      return null;
    }
  }

  /// The file's surface and rebreather values a resync writes onto a dive
  /// whose column is empty: the import wrote them, and a parser fix or a
  /// format that learned to read one should reach the dive. A value the dive
  /// holds stays, since no mark tells the diver's from the import's.
  static DivesCompanion _filledFromFile(
    Dive row,
    Map<String, dynamic> diveData,
  ) {
    Value<double> fill(double? stored, String key) {
      final value = _asDouble(diveData[key]);
      return stored == null && value != null
          ? Value(value)
          : const Value.absent();
    }

    return DivesCompanion(
      airTemp: fill(row.airTemp, 'airTemp'),
      surfacePressure: fill(row.surfacePressure, 'surfacePressure'),
      setpointLow: fill(row.setpointLow, 'setpointLow'),
      setpointHigh: fill(row.setpointHigh, 'setpointHigh'),
      setpointDeco: fill(row.setpointDeco, 'setpointDeco'),
      scrInjectionRate: fill(row.scrInjectionRate, 'scrInjectionRate'),
      scrAdditionRatio: fill(row.scrAdditionRatio, 'scrAdditionRatio'),
      assumedVo2: fill(row.assumedVo2, 'assumedVo2'),
      loopO2Min: fill(row.loopO2Min, 'loopO2Min'),
      loopO2Max: fill(row.loopO2Max, 'loopO2Max'),
      loopO2Avg: fill(row.loopO2Avg, 'loopO2Avg'),
      loopVolume: fill(row.loopVolume, 'loopVolume'),
    );
  }

  /// Total dive time exactly as `UddfEntityImporter` reads it: `runtime`, else
  /// the `duration` the parsers that fill only that one emit.
  static Duration? _parsedRuntime(Map<String, dynamic> diveData) {
    final runtime = diveData['runtime'];
    if (runtime is Duration) return runtime;
    final duration = diveData['duration'];
    return duration is Duration ? duration : null;
  }

  /// Dive mode when the parse states one, else null. UDDF, FIT and MacDive
  /// state none, and defaulting those to open circuit would push a CCR dive
  /// back to OC on every resync.
  static DiveMode? _parsedDiveModeOrNull(Object? v) {
    if (v is DiveMode) return v;
    if (v is String) {
      final lower = v.toLowerCase();
      for (final mode in DiveMode.values) {
        if (mode.name.toLowerCase() == lower) return mode;
      }
    }
    return null;
  }

  static List<Map<String, dynamic>>? _profileOf(Map<String, dynamic> diveData) {
    final raw = diveData['profile'];
    return raw is List ? raw.cast<Map<String, dynamic>>() : null;
  }

  /// Bottom time exactly as `UddfEntityImporter` derives it on first import:
  /// the [statedBottomTime] both share, otherwise measure the fresh profile,
  /// otherwise fall back to `duration`. Without this a resync that replaces
  /// the profile leaves the summary duration describing the profile it just
  /// deleted.
  static int? _deriveBottomTimeSeconds(Map<String, dynamic> diveData) {
    if (statedBottomTime(diveData) case final stated?) {
      return stated.inSeconds;
    }
    final duration = diveData['duration'];
    final durationValue = duration is Duration ? duration : null;
    final profile = _profileOf(diveData);
    if (profile != null) {
      // Bounded by the runtime, as Dive.calculateBottomTimeFromProfile bounds
      // it on import, so a recording that outlasts the dive cannot report a
      // bottom time longer than the dive itself (issue #1642).
      final fromProfile = BottomTimeCalculator.secondsFromSamples([
        for (final p in profile)
          (
            timestamp: p['timestamp'] as int? ?? 0,
            depth: _asDouble(p['depth']) ?? 0.0,
          ),
      ], totalDurationSeconds: _parsedRuntime(diveData)?.inSeconds);
      if (fromProfile != null) return fromProfile;
    }
    return durationValue?.inSeconds;
  }

  /// Rewrites the computer-reported summary from the fresh parse, column for
  /// column with `ReparseService._updateDiveRow`: the values below belong to
  /// the parse, so one that no longer reports a value clears it rather than
  /// leaving the dive contradicting its own profile. Water temp and GPS are
  /// the two exceptions a re-parse makes, because another source or the diver
  /// may have stamped them and the source snapshot still records what this
  /// parse had to say. The third is the depth summary under a live manual
  /// edit, which keeps describing the edit (issue #3931).
  ///
  /// `diveDateTime` is the one column that cannot be cleared: it is NOT NULL,
  /// and a candidate without a clock never reaches here from the orchestrator.
  ///
  /// A value the diver set by hand stays unless its field is in
  /// [replaceHandSet] (issue #4909), and so does a start [startSetByHand]
  /// names, whose mark is stored from here on (issue #5523), and one
  /// [source], the primary as read before this resync rewrites its snapshot,
  /// shows was corrected before marks existed (issue #5528).
  ///
  /// A file that changes no value writes nothing and stages nothing, so the
  /// row keeps its clock (issue #5529).
  Future<void> _updateDiveRow({
    required Dive diveRow,
    required Map<String, dynamic> diveData,
    required DateTime now,
    required Iterable<HandSetChange> replaceHandSet,
    required DiveDataSourcesData? source,
    required bool startSetByHand,
    required bool startFollowsEntry,
  }) async {
    final diveId = diveRow.id;
    final marked = startSetByHand
        ? withHandSetMark(diveRow, HandSetField.entryTime)
        : diveRow;
    final editDepths = await _profileSeries.liveEditDepthSummary(diveId);
    final guarded = keepHandSetFields(
      await _diveRowCompanion(
        diveId: diveId,
        diveData: diveData,
        now: now,
        editDepths: editDepths,
        startFollowsEntry: startFollowsEntry,
      ),
      marked,
      replace: replaceHandSet,
      source: source,
      depthsFromEdit: editDepths != null,
    );
    // A replaced field already wrote the marks left; otherwise the start's
    // mark is new and nothing else would write it.
    final withMarks =
        identical(marked, diveRow) || guarded.companion.handSetFields.present
        ? guarded.companion
        : guarded.companion.copyWith(
            handSetFields: Value(marked.handSetFields),
          );
    final fills = _filledFromFile(diveRow, diveData);
    final companion = withMarks.copyWith(
      airTemp: fills.airTemp,
      surfacePressure: fills.surfacePressure,
      setpointLow: fills.setpointLow,
      setpointHigh: fills.setpointHigh,
      setpointDeco: fills.setpointDeco,
      scrInjectionRate: fills.scrInjectionRate,
      scrAdditionRatio: fills.scrAdditionRatio,
      assumedVo2: fills.assumedVo2,
      loopO2Min: fills.loopO2Min,
      loopO2Max: fills.loopO2Max,
      loopO2Avg: fills.loopO2Avg,
      loopVolume: fills.loopVolume,
    );
    // A file that changes nothing leaves the row and its clock alone: a
    // fresh stamp would let this device's copy beat a newer edit made on
    // another device (issue #5529). A start mark added above is a change.
    if (changedColumns(
      companion,
      diveRow,
      ignore: const {'updated_at'},
    ).isEmpty) {
      return;
    }
    await (db.update(
      db.dives,
    )..where((t) => t.id.equals(diveId))).write(companion);
    await _syncRepository.markRecordPending(
      entityType: 'dives',
      recordId: diveId,
      localUpdatedAt: now.millisecondsSinceEpoch,
    );
  }

  /// The values the diver set by hand on [diveId] that applying [diveData]
  /// would replace, each with the file's value: the dive's in [HandSetField]
  /// order (issue #4909), then its cylinders' in the file's order (issue
  /// #5057). Writes nothing.
  ///
  /// Reads as [applyReimport] writes: the dive's values are written only
  /// for a dive with a primary source or none at all, its cylinders' only
  /// for a dive this source owns whole. [startSetByHand] as for
  /// [applyReimport].
  Future<List<HandSetReviewChange>> previewHandSetChanges({
    required String diveId,
    required Map<String, dynamic> diveData,
    bool startSetByHand = false,
  }) async {
    final storedRow = await (db.select(
      db.dives,
    )..where((t) => t.id.equals(diveId))).getSingleOrNull();
    if (storedRow == null) return const [];
    final diveRow = startSetByHand
        ? withHandSetMark(storedRow, HandSetField.entryTime)
        : storedRow;
    final sourceRows = await (db.select(
      db.diveDataSources,
    )..where((t) => t.diveId.equals(diveId))).get();
    final writesDive = sourceRows.isEmpty || sourceRows.any((r) => r.isPrimary);
    final primary = sourceRows.where((r) => r.isPrimary).firstOrNull;
    final editDepths = writesDive
        ? await _profileSeries.liveEditDepthSummary(diveId)
        : null;
    final depthsFromEdit = editDepths != null;
    return [
      if (writesDive &&
          (HandSetMarks.decode(diveRow.handSetFields).isNotEmpty ||
              correctedBeforeMarks(
                diveRow,
                primary,
                depthsFromEdit: depthsFromEdit,
              ).isNotEmpty))
        ...keepHandSetFields(
          await _diveRowCompanion(
            diveId: diveId,
            diveData: diveData,
            now: DateTime.now(),
            editDepths: editDepths,
            startFollowsEntry: startFollowsEntry(storedRow, sourceRows),
          ),
          diveRow,
          source: primary,
          depthsFromEdit: depthsFromEdit,
        ).kept,
      if (_ownsEverything(sourceRows))
        ...await _previewCylinderChanges(diveId: diveId, diveData: diveData),
    ];
  }

  /// [diveData] with its cylinder pressures as an import writes them, so a
  /// resync never puts back a reading the import replaced (issues #4665 and
  /// #5519).
  Map<String, dynamic> _withImportPressureCleanUp(
    Map<String, dynamic> diveData,
  ) => importedDiveTankPressures(
    diveData,
    trimAtSurfacing: trimTankPressureAtSurfacing,
  );

  /// The cylinder values the diver set by hand that [_carryOverTanks] would
  /// replace with [diveData]'s, pairing the cylinders as it does.
  Future<List<CylinderHandSetChange>> _previewCylinderChanges({
    required String diveId,
    required Map<String, dynamic> diveData,
  }) async {
    if (!await hasCylinderHandSetMarks(db, diveId)) return const [];
    final fileData = _withImportPressureCleanUp(diveData);
    final tanksData = _tanksDataOf(fileData);
    final reportedTanks = _tanksDataOf(diveData);
    // With the cylinders the diver removed, as [_carryOverTanks] pairs: they
    // decide whether gas tells the cylinders apart.
    final pairing = await pairResyncTanks(
      db,
      diveId: diveId,
      tanksData: tanksData,
      rawDiveData: diveData,
      removed: _removedRows(await RemovedCylinders.read(db, diveId), diveId),
    );
    return [
      for (var i = 0; i < tanksData.length; i++)
        if (pairing.matched[i] case final row?)
          ...keepCylinderHandSetFields(
            _fileCylinderValues(
              tanksData[i],
              row: row,
              reported: reportedTanks[i],
            ),
            row,
            cylinderNumber: pairing.cylinderNumberOf(row),
          ).kept,
    ];
  }

  /// The cylinders [record] says the diver removed, as rows the pairing can
  /// weigh beside the stored ones.
  static List<DiveTank> _removedRows(RemovedCylinders record, String diveId) =>
      [
        for (var k = 0; k < record.removed.length; k++)
          record.removed[k].asRow(id: 'removed:$k', diveId: diveId),
      ];

  /// Whether the file's source owns the whole dive: its profile, events,
  /// gas switches and cylinders. Same ownership rule as `ReparseService`
  /// (#1164/#1177), and the same multi-source gate it puts on events,
  /// switches and pressure, extended here to the profile too. A file import
  /// writes its samples with no source_id and no computer_id, so unlike a
  /// computer re-parse there is no identity to scope the delete by: on a
  /// dive with a second source the only safe move is to leave the strand
  /// alone. A dive with no provenance rows at all has nothing to protect.
  bool _ownsEverything(List<DiveDataSourcesData> sourceRows) {
    if (sourceRows.isEmpty) return true;
    if (sourceRows.length > 1) return false;
    final only = sourceRows.single;
    return only.isPrimary && sourceOwnsProfileStrand(only, sourceRows);
  }

  /// The dive row values [diveData] gives [diveId] (see [_updateDiveRow]).
  /// [editDepths] are a live profile edit's, which the dive keeps showing.
  /// With [startFollowsEntry] the start is the one the v443 repair leaves
  /// (see [resyncedDiveStart]).
  Future<DivesCompanion> _diveRowCompanion({
    required String diveId,
    required Map<String, dynamic> diveData,
    required DateTime now,
    required ProfileDepthSummary? editDepths,
    required bool startFollowsEntry,
  }) async {
    final dateTime = _asDateTime(diveData['dateTime']);
    final runtime = _parsedRuntime(diveData);
    final entryTime = _asDateTime(diveData['entryTime']) ?? dateTime;
    // The runtime runs from the entry, which a filled dive's backup holds
    // apart from its planned start (issue #5702), as the import reads it.
    final exitTime = dateTime != null && runtime != null
        ? (entryTime ?? dateTime).add(runtime)
        : null;
    final avgDepth = _asDouble(diveData['avgDepth']);
    final waterTemp = _asDouble(diveData['waterTemp']);
    // No runtime fallback: the import has none, and the runtime counts the
    // ascent and stops, which bottom time leaves out (issue #5184).
    final bottomTime = _deriveBottomTimeSeconds(diveData);
    final entryLatitude = _asDouble(diveData['latitude']);
    final entryLongitude = _asDouble(diveData['longitude']);
    final exitLatitude = _asDouble(diveData['exitLatitude']);
    final exitLongitude = _asDouble(diveData['exitLongitude']);

    final maxDepth = _asDouble(diveData['maxDepth']);
    final diveMode = _parsedDiveModeOrNull(diveData['diveMode']);
    final decoAlgorithm = _asString(diveData['decoAlgorithm']);
    final decoConservatism = _asInt(diveData['decoConservatism']);
    final gfLow = _asInt(diveData['gradientFactorLow']);
    final gfHigh = _asInt(diveData['gradientFactorHigh']);
    // The diluent the file reports, as the import builds it; a file with
    // none leaves the stored one, and a diluent the diver set by hand is
    // kept by its mark (HandSetField.diluent).
    final diluentO2 = _asDouble(diveData['diluentO2']);
    final diluentHe = _asDouble(diveData['diluentHe']);
    final reportsDiluent = diluentO2 != null || diluentHe != null;
    // The deco settings go as one set, as a computer re-parse writes them,
    // and only when the file reports one: a file silent on them says nothing
    // about the configuration, so the stored one (the diver's, a plan's or a
    // computer's) stays rather than being blanked.
    final reportsDecoSettings =
        decoAlgorithm != null || gfLow != null || gfHigh != null;
    Value<T?> decoSetting<T>(T? value) =>
        reportsDecoSettings ? Value(value) : const Value.absent();
    // The dive-level tissue state the computer reported. A file that
    // reports none says nothing about it, so the stored one stays, as a
    // re-parse keeps it (issue #5527); the source row records the file's
    // own answer.
    final computerTissue = ComputerTissueSnapshot.from(
      diveData['computerTissue'],
    );

    return DivesCompanion(
      maxDepth: Value(editDepths?.maxDepth ?? maxDepth),
      avgDepth: Value(
        editDepths?.avgDepth ?? (avgDepth == 0.0 ? null : avgDepth),
      ),
      runtime: Value(runtime?.inSeconds),
      diveDateTime: dateTime != null
          ? Value(
              resyncedDiveStart(
                dateTime,
                entryTime,
                followsEntry: startFollowsEntry,
              ),
            )
          : const Value.absent(),
      entryTime: Value(entryTime?.millisecondsSinceEpoch),
      exitTime: Value(exitTime?.millisecondsSinceEpoch),
      bottomTime: Value(bottomTime),
      waterTemp: waterTemp != null ? Value(waterTemp) : const Value.absent(),
      diveMode: diveMode != null ? Value(diveMode.code) : const Value.absent(),
      // Only a file that reports a start CNS writes one: the stored value
      // came from a download, a cloud sync or the first import, and a file
      // silent on it is no reason to drop it to 0 (issue #5528).
      cnsStart: Value.absentIfNull(_asDouble(diveData['cnsStart'])),
      // The end CNS, OTU and tissue snapshot follow the same rule, as a
      // computer re-parse does (#5527): the stored ones may come from a
      // download, a promoted source or a repair. The source row below still
      // records the file's own answer.
      cnsEnd: Value.absentIfNull(_asDouble(diveData['cnsEnd'])),
      otu: Value.absentIfNull(_asDouble(diveData['otu'])),
      diluentO2: reportsDiluent
          ? Value(diluentO2 ?? 21.0)
          : const Value.absent(),
      diluentHe: reportsDiluent
          ? Value(diluentHe ?? 0.0)
          : const Value.absent(),
      decoAlgorithm: decoSetting(decoAlgorithm),
      // Outside the set: no file format a resync reads carries it, so only
      // a file that does could replace the stored value.
      decoConservatism: Value.absentIfNull(decoConservatism),
      computerTissueJson: Value.absentIfNull(computerTissue?.encode()),
      gradientFactorLow: decoSetting(gfLow),
      gradientFactorHigh: decoSetting(gfHigh),
      entryLatitude: entryLatitude != null
          ? Value(entryLatitude)
          : const Value.absent(),
      entryLongitude: entryLongitude != null
          ? Value(entryLongitude)
          : const Value.absent(),
      exitLatitude: exitLatitude != null
          ? Value(exitLatitude)
          : const Value.absent(),
      exitLongitude: exitLongitude != null
          ? Value(exitLongitude)
          : const Value.absent(),
      updatedAt: Value(now.millisecondsSinceEpoch),
    );
  }

  /// Matches the fresh parse's tanks onto the existing `dive_tanks` rows and
  /// inserts the ones nothing matches, then hands back the identity the
  /// gas-switch and tank-pressure rebuilds below resolve against (see class
  /// doc re #276).
  ///
  /// Matching runs in two passes because `order` is not an identity every
  /// parser supplies: an explicit `order` claims the row with that
  /// `tank_order` first, and whatever is left is paired by what tells the
  /// cylinders apart, transmitter serial or start pressure, never by
  /// position alone (see [pairUnorderedTanks], issue #4665). A file tank
  /// that names no stored cylinder while one is left unplaced is skipped,
  /// writing nothing and adding nothing: the cylinder may be one the diver
  /// edited, and a copy of it would be a duplicate. One with no stored
  /// cylinder left is added, as a tank the file gained, unless it is one the
  /// diver removed (issue #5520, see [RemovedCylinders]): a removed
  /// cylinder the file names, or one a removed cylinder left unnamed may
  /// be, adds nothing. On a dive not yet checked against [sourceId], every
  /// file tank nothing pairs with is taken for one the diver removed and
  /// recorded, unless the dive has no cylinder at all or older imports
  /// dropped that one ([droppedByOlderImportsKey]); the dive counts as
  /// checked only once no file tank is left that an unplaced cylinder may
  /// be.
  ///
  /// An existing tank the fresh parse no longer reports is KEPT. `dive_tanks`
  /// carries no provenance, so a stage cylinder the diver added by hand is
  /// indistinguishable from one the old parse invented, and the #276 cascade
  /// makes a wrong delete take its pressures and gas switches with it. A
  /// stale extra tank is visible and the diver can remove it; a deleted real
  /// one is silent and gone.
  ///
  /// A cylinder value the diver set by hand stays, unless named in
  /// [replaceCylinders] (issue #5057).
  Future<_ParsedTanks> _carryOverTanks({
    required String diveId,
    required String? sourceId,
    required Map<String, dynamic> diveData,
    required Map<String, dynamic> rawDiveData,
    required DateTime now,
    required Iterable<CylinderHandSetChange> replaceCylinders,
  }) async {
    final tanksData = _tanksDataOf(diveData);
    final reportedTanks = _tanksDataOf(rawDiveData);
    final record = await RemovedCylinders.read(db, diveId);
    final accounted = record.isReconciled(sourceId);
    final pairing = await pairResyncTanks(
      db,
      diveId: diveId,
      tanksData: tanksData,
      rawDiveData: rawDiveData,
      removed: _removedRows(record, diveId),
    );
    final newlyRemoved = <RemovedCylinder>[];
    // A cylinder the file adds sits at the file's order, unless a stored
    // cylinder already holds it (one the diver reordered or added): then it
    // goes after every stored cylinder and file order, as a re-parse places
    // one, so no two cylinders share a number.
    final storedOrders = {
      for (final row in await (db.select(
        db.diveTanks,
      )..where((t) => t.diveId.equals(diveId))).get())
        row.tankOrder,
    };
    var lastOrder = [
      ...storedOrders,
      for (var i = 0; i < tanksData.length; i++)
        tanksData[i]['order'] as int? ?? i,
    ].fold(-1, math.max);
    int orderFor(int order) =>
        storedOrders.contains(order) ? ++lastOrder : order;
    // The import's tank defaults, read once and only if a cylinder is added.
    Future<ResyncTankDefaults?>? tankDefaults;
    // A file cylinder left unplaced because a stored or removed cylinder
    // may be it: the dive cannot be accounted for until that is settled.
    var undecided = false;
    final matched = pairing.matched;
    final serials = pairing.serials;
    final starts = pairing.starts;

    final idsByIndex = <String?>[];
    final written = <String>{};
    for (var i = 0; i < tanksData.length; i++) {
      final t = tanksData[i];
      final startPressure = _asDouble(t['startPressure']);
      final endPressure = _asDouble(t['endPressure']);
      final gasMix = t['gasMix'];
      final o2Percent = gasMix is GasMix ? gasMix.o2 : null;
      final hePercent = gasMix is GasMix ? gasMix.he : null;
      // How long the file says the tank was breathed (issue #1496). A dive
      // imported before v259 has none stored, so this is how it gets one.
      final usageSeconds = (t['usageDuration'] as Duration?)?.inSeconds;
      // The file's transmitter serial fills a cylinder that has none, so a
      // dive imported before the parser read serials picks them up (issue
      // #4388); a serial the cylinder has is never replaced, and a cylinder
      // paired only by position must agree on its start pressure.
      final serial = normalizeTransmitterSerial(
        t['transmitterSerial'] as String?,
      );
      // The file's role, as a parser writes it (an enum or its name); a name
      // this build does not know is none.
      final fileRole = parsedTankRoleName(t['role']);
      // Where the parser says that role came from, such as a transmitter's
      // name (#2595); a source this build does not know is none.
      final fileRoleSource = TankRoleSource.fromName(
        t['roleSource'] as String?,
      )?.name;

      final row = matched[i];
      if (row != null) {
        idsByIndex.add(row.id);
        // A rebreather supply cylinder the file now reads by its name, stored
        // as back gas before that role (issue #5933), under the same guards
        // as the Hydrotank below.
        final supplyRole =
            !roleSetByHand(row) &&
            identifiesStoredCylinder(row, serials[i], starts[i]) &&
            upgradesToSupplyRole(
              storedRole: row.tankRole,
              storedRoleSource: row.roleSource,
              parsedRole: fileRole,
              parsedRoleSource: fileRoleSource,
            );
        final guarded = keepCylinderHandSetFields(
          _fileCylinderValues(t, row: row, reported: reportedTanks[i]),
          row,
          cylinderNumber: pairing.cylinderNumberOf(row),
          replace: replaceCylinders,
        );
        final write = guarded.companion.copyWith(
          usageDuration: usageSeconds != null
              ? Value(usageSeconds)
              : const Value.absent(),
          transmitterSerial: switch (serialToFill(
            row,
            readingSerial: serial,
            readingStartPressure: startPressure,
          )) {
            final fill? => Value(fill),
            null => const Value.absent(),
          },
          // The role stays the diver's, save an Avelo Hydrotank stored as
          // back gas before the Hydrotank role, the case a Shearwater Cloud
          // import has no re-parse for (issue #4665). Written before the
          // transmitter setup below, which fills only a back gas. Pairing
          // in order is no evidence the row is the Hydrotank, so the role
          // waits for a serial or start pressure that says so.
          // A role the diver marked as set by hand stays (issue #5801).
          tankRole:
              !roleSetByHand(row) &&
                  identifiesStoredCylinder(row, serials[i], starts[i]) &&
                  upgradesToHydrotank(
                    storedRole: row.tankRole,
                    storedRoleSource: row.roleSource,
                    parsedRole: fileRole,
                  )
              ? Value(TankRole.hydrotank.name)
              : supplyRole
              ? Value(fileRole!)
              : const Value.absent(),
          roleSource: supplyRole ? Value(fileRoleSource) : const Value.absent(),
        );
        // A hose row stores no cylinder data, whatever the file says of it
        // (issue #5753).
        final values = withHoseRowRule(write, storedRole: row.tankRole);
        // A cylinder the file leaves as it is keeps its clock (issue #5529).
        if (changedColumns(values, row).isEmpty) continue;
        written.add(row.id);
        await (db.update(
          db.diveTanks,
        )..where((tank) => tank.id.equals(row.id))).write(values);
        // Stamps the row's clock too, so a peer's older copy cannot put
        // back a mark this write took away.
        await _syncRepository.markRecordPending(
          entityType: 'diveTanks',
          recordId: row.id,
          localUpdatedAt: now.millisecondsSinceEpoch,
        );
      } else if (pairing.storedLeftUnplaced) {
        // No stored cylinder is known to be this tank, and one is left that
        // might be: write nothing to either, and add no copy.
        idsByIndex.add(null);
        undecided = true;
      } else if (pairing.removedIndexes.contains(i)) {
        // The diver removed this cylinder.
        idsByIndex.add(null);
      } else if (pairing.removedLeftUnplaced) {
        // A cylinder the diver removed is left that may be this one.
        idsByIndex.add(null);
        undecided = true;
      } else if (!accounted &&
          pairing.hasStored &&
          t[droppedByOlderImportsKey] != true) {
        // Nothing records what the diver removed before the record arrived,
        // so the gap is the only sign: take it for a removal, and keep it.
        // A cylinder older imports dropped was never there to remove, so it
        // is added below (issue #6188).
        idsByIndex.add(null);
        newlyRemoved.add(
          RemovedCylinder(
            tankOrder: t['order'] as int? ?? i,
            transmitterSerial: serial,
            startPressure: startPressure,
            o2Percent: o2Percent ?? 21.0,
            hePercent: hePercent ?? 0.0,
          ),
        );
      } else {
        final newId = _uuid.v4();
        idsByIndex.add(newId);
        written.add(newId);
        // The file's own cylinder spec, filled from the import's tank
        // defaults where it has none, as the import built its cylinders.
        final defaults = await (tankDefaults ??= _loadTankDefaults());
        final spec = defaults == null
            ? t
            : applyTankDefaults(
                t,
                defaultPreset: defaults.preset,
                defaultStartPressure: defaults.startPressure,
              );
        final filledStart = startPressure != null && startPressure > 0
            ? startPressure
            : _asDouble(spec['startPressure']);
        await db
            .into(db.diveTanks)
            .insert(
              // A hose the file brings stores no cylinder data (#5753).
              withHoseRowRule(
                DiveTanksCompanion.insert(
                  id: newId,
                  diveId: diveId,
                  tankOrder: Value(orderFor(t['order'] as int? ?? i)),
                  tankName: Value.absentIfNull(_asString(spec['name'])),
                  presetName: Value.absentIfNull(_asString(spec['presetName'])),
                  volume: Value.absentIfNull(_positive(spec['volume'])),
                  workingPressure: Value.absentIfNull(
                    _positive(spec['workingPressure']),
                  ),
                  tankMaterial: Value.absentIfNull(
                    _materialName(spec['material']),
                  ),
                  startPressure: Value(filledStart),
                  endPressure: Value(endPressure),
                  o2Percent: Value(o2Percent ?? 21.0),
                  hePercent: Value(hePercent ?? 0.0),
                  usageDuration: Value(usageSeconds),
                  transmitterSerial: Value(serial),
                  tankRole: fileRole != null
                      ? Value(fileRole)
                      : const Value.absent(),
                  roleSource: fileRole != null
                      ? Value(fileRoleSource)
                      : const Value.absent(),
                ),
              ),
            );
        await _syncRepository.markRecordPending(
          entityType: 'diveTanks',
          recordId: newId,
          localUpdatedAt: now.millisecondsSinceEpoch,
        );
      }
    }

    if (!accounted && !undecided) {
      await record
          .reconciledFor(sourceId)
          .withRemoved(newlyRemoved)
          .write(
            db,
            _syncRepository,
            diveId: diveId,
            now: now.millisecondsSinceEpoch,
          );
    }

    return _ParsedTanks.from(
      tanksData: tanksData,
      idsByIndex: idsByIndex,
      written: written,
    );
  }

  /// The file's cylinders in [diveData], as a parser writes them.
  static List<Map<String, dynamic>> _tanksDataOf(
    Map<String, dynamic> diveData,
  ) =>
      (diveData['tanks'] as List?)?.cast<Map<String, dynamic>>() ??
      const <Map<String, dynamic>>[];

  /// The values stored cylinder [row] takes from [tank], the file's: its
  /// pressures and gas mix, each left as stored where the file has none.
  ///
  /// [reported] is the same tank as parsed. A pressure it lacks was read from
  /// the cylinder's readings (issue #6188), so it fills an empty one and
  /// never replaces one the diver may have typed.
  static DiveTanksCompanion _fileCylinderValues(
    Map<String, dynamic> tank, {
    required DiveTank row,
    required Map<String, dynamic> reported,
  }) {
    double? pressure(String key, double? stored) =>
        reported[key] == null && stored != null ? null : _asDouble(tank[key]);
    final startPressure = pressure('startPressure', row.startPressure);
    final endPressure = pressure('endPressure', row.endPressure);
    final gasMix = tank['gasMix'];
    return DiveTanksCompanion(
      startPressure: Value.absentIfNull(startPressure),
      endPressure: Value.absentIfNull(endPressure),
      // A size only the file reports: most files carry none, and a size the
      // diver set by hand is kept by its mark (CylinderHandSetField.volume).
      volume: Value.absentIfNull(_positive(tank['volume'])),
      o2Percent: gasMix is GasMix ? Value(gasMix.o2) : const Value.absent(),
      hePercent: gasMix is GasMix ? Value(gasMix.he) : const Value.absent(),
    );
  }

  /// Full replace when `gasSwitches` is present (no stable key to match
  /// individual switches against); absent means untouched, same rule as
  /// [_replaceTankPressures]/[_replaceProfile].
  ///
  /// Returns the ids of the rows it inserted, which [_settleGasSwitches]
  /// marks for sync once the profile is in place.
  Future<List<String>> _replaceGasSwitches({
    required String diveId,
    required Map<String, dynamic> diveData,
    required _ParsedTanks tanks,
    required DateTime now,
  }) async {
    final switchesRaw = diveData['gasSwitches'];
    if (switchesRaw is! List) return const [];
    // A switch list the diver edited is theirs (issue #32): the resync
    // leaves every switch row alone, as re-parse does.
    final dive = await (db.select(
      db.dives,
    )..where((t) => t.id.equals(diveId))).getSingleOrNull();
    if (dive?.gasSwitchesEdited ?? false) return const [];
    final switchesData = switchesRaw.cast<Map<String, dynamic>>();

    // Only the cylinders this resync placed take the file's switches: a
    // stored cylinder it left as it was (issue #4665) keeps its own.
    final placedIds = {for (final id in tanks.idsByIndex) ?id};
    final existing = await (db.select(
      db.gasSwitches,
    )..where((t) => t.diveId.equals(diveId) & t.tankId.isIn(placedIds))).get();
    await (db.delete(
      db.gasSwitches,
    )..where((t) => t.diveId.equals(diveId) & t.tankId.isIn(placedIds))).go();
    for (final row in existing) {
      await _syncRepository.logDeletion(
        entityType: 'gasSwitches',
        recordId: row.id,
      );
    }

    final inserted = <String>[];
    for (final gs in switchesData) {
      final timestamp = gs['timestamp'] as int?;
      if (timestamp == null) continue;
      final tankId = tanks.idForSwitch(gs);
      if (tankId == null) continue;
      final id = _uuid.v4();
      await db
          .into(db.gasSwitches)
          .insert(
            GasSwitchesCompanion.insert(
              id: id,
              diveId: diveId,
              tankId: tankId,
              timestamp: timestamp,
              depth: Value(_asDouble(gs['depth'])),
              createdAt: now.millisecondsSinceEpoch,
            ),
          );
      inserted.add(id);
    }
    return inserted;
  }

  /// Drops the switches of [insertedIds] that only declare the gas the dive
  /// starts on, as the first import does (issue #5582), and marks the rest
  /// for sync. Never published, so a dropped row needs no tombstone.
  Future<void> _settleGasSwitches({
    required String diveId,
    required List<String> insertedIds,
    required DateTime now,
  }) async {
    if (insertedIds.isEmpty) return;
    final declarations = await redundantStartingGasSwitchIds(
      db,
      diveIds: [diveId],
    );
    final dropped = [
      for (final id in insertedIds)
        if (declarations.contains(id)) id,
    ];
    if (dropped.isNotEmpty) {
      await (db.delete(db.gasSwitches)..where((t) => t.id.isIn(dropped))).go();
    }
    for (final id in insertedIds) {
      if (declarations.contains(id)) continue;
      await _syncRepository.markRecordPending(
        entityType: 'gasSwitches',
        recordId: id,
        localUpdatedAt: now.millisecondsSinceEpoch,
      );
    }
  }

  /// Rebuilds per-tank pressure series from a backup's exact series when the
  /// parse has them, as the import did, else from `diveData['profile']`'s
  /// `allTankPressures` entries, which hold readings only on the depth clock
  /// (issue #3917). Skipped entirely when the fresh parse carries no pressure
  /// sample at all, so neither a metadata-only reparse nor a profile without
  /// air integration can blank out existing history.
  ///
  /// Scoped to the tanks the fresh samples actually cover, not every tank the
  /// parse reports: [_carryOverTanks] keeps a tank the parse no longer
  /// mentions, and a parsed tank can have no pressure sample of its own (only
  /// one cylinder carried a transmitter), so a wider delete scope takes a
  /// history nothing replaces. The one exception is this source's own older
  /// readings on a cylinder the file marks as having had them moved off
  /// ([readingsMovedOffKey]): a parser fix put them on the cylinder that
  /// logged them (issue #5931), so the old copy goes, and every other
  /// source's series stays. A reading the parser now drops as uncertain is
  /// no such mark, so the cylinder it sat on keeps it.
  Future<void> _replaceTankPressures({
    required String diveId,
    required Map<String, dynamic> diveData,
    required _ParsedTanks tanks,
    required String? sourceId,
  }) async {
    final series = restoredTankPressureSeries(diveData, tanks.idsByIndex);
    final fresh = series.isNotEmpty
        ? [for (final s in series) (s.tankId, s.samples)]
        : [
            for (final entry in _waypointPressures(diveData, tanks).entries)
              (entry.key, entry.value),
          ];
    if (fresh.isEmpty) return;

    // The dive row is stamped only when a value on it changed (#5529).
    await _tankPressureRepository.replaceTankSeriesForTanks(
      diveId,
      [
        for (final (tankId, samples) in fresh)
          (
            tankId: tankId,
            sourceId: sourceId,
            computerId: null,
            samples: samples,
          ),
      ],
      touchDive: false,
      retired: sourceId == null
          ? null
          : (sourceId: sourceId, tankIds: _readingsMovedOff(diveData, tanks)),
    );
  }

  /// The stored cylinders the file's tanks marked with [readingsMovedOffKey]
  /// stand for.
  static Set<String> _readingsMovedOff(
    Map<String, dynamic> diveData,
    _ParsedTanks tanks,
  ) {
    final tanksData = _tanksDataOf(diveData);
    return {
      for (var i = 0; i < tanksData.length; i++)
        if (tanksData[i][readingsMovedOffKey] == true) ?tanks.idAt(i),
    };
  }

  /// The per-tank readings in `diveData['profile']`'s `allTankPressures`
  /// entries.
  Map<String, List<({int timestamp, double pressure})>> _waypointPressures(
    Map<String, dynamic> diveData,
    _ParsedTanks tanks,
  ) {
    final pressuresByTank =
        <String, List<({int timestamp, double pressure})>>{};
    for (final p in _profileOf(diveData) ?? const <Map<String, dynamic>>[]) {
      final timestamp = p['timestamp'] as int? ?? 0;
      final allTankPressures = (p['allTankPressures'] as List?)
          ?.cast<Map<String, dynamic>>();
      if (allTankPressures == null) continue;
      for (final tp in allTankPressures) {
        final pressure = _asDouble(tp['pressure']);
        final tankId = tanks.idAt(tp['tankIndex'] as int? ?? 0);
        if (tankId == null || pressure == null) continue;
        pressuresByTank.putIfAbsent(tankId, () => []).add((
          timestamp: timestamp,
          pressure: pressure,
        ));
      }
    }
    return pressuresByTank;
  }

  /// Rebuilds `dive_profile_series` from `diveData['profile']`, attributed to
  /// the source the samples came from. Same skip-if-absent rule as
  /// [_replaceTankPressures].
  ///
  /// `source_id` only, never `computer_id`: that is the identity a fresh
  /// import of the same file writes, and a file source routinely carries a
  /// physical computer's id (`matchImportedComputer` matches on serial), and
  /// a series stamped with it would sit on that computer's strand.
  ///
  /// The delete is the file-side twin of the strand replace a re-parse runs:
  /// the null-computer strands, which is what a file parse writes, minus the
  /// diver's manual edit. `saveEditedProfile`
  /// leaves that edit as the primary null-computer series over the demoted
  /// generation it corrects -- the shape `relinkComputer` already spares --
  /// so where one exists the fresh parse lands demoted beneath it and
  /// `restoreOriginalProfile` promotes it if the diver drops the edit. An
  /// edit stays demoted too, where re-activating the original in the
  /// revision picker leaves it: its synced `is_edit` mark names it there,
  /// where the shape no longer can (issue #4386).
  Future<void> _replaceProfile({
    required String diveId,
    required Map<String, dynamic> diveData,
    required DiveDataSourcesData? source,
    required DateTime now,
  }) async {
    final profileData = _profileOf(diveData);
    if (profileData == null) return;

    final identities = await _profileSeries.getIdentitiesForDive(diveId);
    final liveEditIds = ProfileSeriesRepository.liveEditIdsOf(identities);
    final editIds = {
      ...liveEditIds,
      for (final s in identities)
        if (s.isEdit == true) s.id,
    };
    // No samples to land beneath the edit, so the generation there stays: it
    // is what the edit undoes to, and what tells the next resync it is one.
    if (profileData.isEmpty && editIds.isNotEmpty) return;

    // A series that names this source is its own whatever computer it
    // carries, as a re-parse reads it: a consolidation stamps a file
    // source's series with its computer, and a split or Remove source can
    // leave that source the dive's only one. One with no source is the
    // file's only on the null-computer strand; another computer's sourceless
    // recording (from before #2002) stays.
    bool owned(ProfileSeriesIdentity s) =>
        s.sourceId != null ? s.sourceId == source?.id : s.computerId == null;
    final replaced = {
      for (final s in identities)
        if (owned(s) && !editIds.contains(s.id)) s.id,
    };
    await _profileSeries.deleteByIds(replaced.toList());
    if (profileData.isEmpty) return;

    // A live series left standing is the diver's choice (an edit, or another
    // computer's recording), so the fresh parse lands beneath it rather than
    // giving the dive two live profiles.
    final otherLive = identities.any(
      (s) => s.isPrimary && !replaced.contains(s.id),
    );
    await _profileSeries.insertSeries(
      diveId: diveId,
      sourceId: source?.id,
      isPrimary: !otherLive,
      isEdit: false,
      // Through the readers the first import converts with, so every
      // channel it stores (setpoint, ppO2, cell readings and millivolts, RBT,
      // deco state) survives a resync, and a channel added there later
      // reaches here too.
      samples: [
        for (final p in profileData)
          profileSampleFromPoint(profilePointFromImport(p)),
      ],
      now: now.millisecondsSinceEpoch,
    );
  }

  /// Full replace when `events` is present: the file-side twin of the event
  /// delete-and-re-insert a computer re-parse runs inside the same ownership
  /// gate, converted through the very function the first import converts with.
  /// Absent means untouched, the rule [_replaceProfile] and
  /// [_replaceGasSwitches] follow -- a parse that says nothing about events is
  /// not a parse reporting there are none, and several formats carry their
  /// events under a key the import path does not read.
  ///
  /// [source] is the dive's one source, whose file this is. A full backup
  /// names the computer that logged an event by the ordinal of a `<source>`
  /// (`computerOrdinal`), which the restore resolved; on the one-source dive
  /// a resync rewrites that is [source], so the event keeps its computer.
  Future<void> _replaceProfileEvents({
    required String diveId,
    required Map<String, dynamic> diveData,
    required DiveDataSourcesData? source,
    required DateTime now,
  }) async {
    // Both keys, as the importer reads them: SSRF and DL7 fill `events`, the
    // UDDF path fills `profileEvents`. Reading only the first would leave a
    // UDDF resync -- the commonest one -- never replacing an event at all.
    final eventsRaw = diveData['events'] ?? diveData['profileEvents'];
    if (eventsRaw is! List) return;

    // The diver's own events (annotations, hand-added bookmarks) are not
    // the file's to replace (#4109), and keep their clocks. The deleted
    // events of [source]'s computer (a restored backup's) go under one scope
    // for that computer and every other one under its own tombstone, never a
    // dive-wide scope, which also took, on a peer, the events of a computer
    // another device combined into this dive before the two synced. Logged
    // before the fresh events are staged below, so their clocks are newer.
    await deleteReplacedEvents(
      db: db,
      sync: _syncRepository,
      diveId: diveId,
      computerId: source?.computerId,
    );
    final kept = await (db.select(
      db.diveProfileEvents,
    )..where((t) => t.diveId.equals(diveId))).get();
    final keptIds = {for (final row in kept) row.id};
    // The diver's own events this dive keeps, by what they say. A backup
    // restored beside the dive it came from had each of them re-ided on
    // import with no record of the original id, which the file still
    // carries: matched by id alone, each resync would add one more copy.
    final keptUserEvents = {
      for (final row in kept)
        if (row.source == EventSource.user.name)
          (row.eventType, row.timestamp, row.description),
    };

    final parsed = profileEventsFromParsed(
      diveId: diveId,
      eventMaps: [
        for (final map in eventsRaw.cast<Map<String, dynamic>>())
          if (map['computerOrdinal'] != null && source?.computerId != null)
            {...map, 'computerId': source!.computerId}
          else
            map,
      ],
      now: now,
      onSkipped: _log.warning,
    );
    // A file that carries this log's own event ids (a UDDF backup): an id
    // kept on this dive is the same row, skipped; an id a row of another
    // dive holds (the backup restored twice) gets a fresh one, or the insert
    // would abort the resync. Nothing here links another dive's annotation,
    // so a copy of one could only ever be a hidden row.
    final takenElsewhere = await takenProfileEventIds(db, [
      for (final e in parsed) e.id,
    ], exceptDiveId: diveId);
    final events = [
      for (final e in parsed)
        if (!keptIds.contains(e.id) &&
            !(e.source == EventSource.user &&
                keptUserEvents.contains((
                  e.eventType.name,
                  e.timestamp,
                  e.description,
                ))))
          if (!takenElsewhere.contains(e.id))
            e
          else if (!e.isAnnotation)
            e.copyWith(id: _uuid.v4()),
    ];
    for (final event in events) {
      await db
          .into(db.diveProfileEvents)
          .insert(
            DiveProfileEventsCompanion.insert(
              id: event.id,
              diveId: diveId,
              timestamp: event.timestamp,
              eventType: event.eventType.name,
              severity: Value(event.severity.name),
              description: Value(event.description),
              depth: Value(event.depth),
              value: Value(event.value),
              tankId: Value(event.tankId),
              computerId: Value(event.computerId),
              source: Value(event.source.name),
              createdAt: event.createdAt.millisecondsSinceEpoch,
            ),
          );
      await _syncRepository.markRecordPending(
        entityType: 'diveProfileEvents',
        recordId: event.id,
        localUpdatedAt: now.millisecondsSinceEpoch,
      );
    }
  }

  /// Refreshes the primary `dive_data_sources` row's computer-authored
  /// snapshot so the Sources panel doesn't show pre-resync numbers. No-op
  /// if there is no primary source row.
  ///
  /// Every column is written, as `ReparseService._updateSourceRow` writes
  /// them: these columns record what this parse reported, so a value it
  /// stops reporting has to go. A parse that changes none of them leaves the
  /// row and its clock alone (issue #5529). The window and the duration are
  /// derived the way the first import derived them for the row it
  /// synthesised: `duration` holds the runtime the parse reports, never the
  /// bottom time (issue #2421).
  Future<void> _updateDataSourceSnapshot({
    required DiveDataSourcesData? primary,
    required Map<String, dynamic> diveData,
    required DateTime now,
  }) async {
    if (primary == null) return;
    final values = _snapshotValues(diveData);
    // Unchanged, the row keeps its clock (issue #5529).
    if (changedColumns(values, primary).isEmpty) return;

    await (db.update(
      db.diveDataSources,
    )..where((t) => t.id.equals(primary.id))).write(values);
    await _syncRepository.markRecordPending(
      entityType: 'diveDataSources',
      recordId: primary.id,
      localUpdatedAt: now.millisecondsSinceEpoch,
    );
  }

  /// The source snapshot columns [diveData] gives the primary row.
  static DiveDataSourcesCompanion _snapshotValues(
    Map<String, dynamic> diveData,
  ) {
    final dateTime = _asDateTime(diveData['dateTime']);
    final runtime = _parsedRuntime(diveData);
    final avgDepth = _asDouble(diveData['avgDepth']);
    final entryTime = _asDateTime(diveData['entryTime']) ?? dateTime;
    // From the entry, as the dive row's (see [_diveRowCompanion]).
    final exitTime = dateTime != null && runtime != null
        ? (entryTime ?? dateTime).add(runtime)
        : _asDateTime(diveData['exitTime']);

    return DiveDataSourcesCompanion(
      maxDepth: Value(_asDouble(diveData['maxDepth'])),
      avgDepth: Value(avgDepth == 0.0 ? null : avgDepth),
      // The runtime the parse reports, never the bottom time derived from
      // it (issue #2421).
      duration: Value(runtime?.inSeconds),
      waterTemp: Value(_asDouble(diveData['waterTemp'])),
      entryTime: Value(entryTime),
      exitTime: Value(exitTime),
      decoAlgorithm: Value(_asString(diveData['decoAlgorithm'])),
      gradientFactorLow: Value(_asInt(diveData['gradientFactorLow'])),
      gradientFactorHigh: Value(_asInt(diveData['gradientFactorHigh'])),
      cns: Value(_asDouble(diveData['cnsEnd'])),
      otu: Value(_asDouble(diveData['otu'])),
    );
  }
}

/// The tank identity of one fresh parse: the persisted `dive_tanks.id` behind
/// every entry of `diveData['tanks']`, indexed and keyed exactly as
/// `UddfEntityImporter` indexes and keys the rows it writes on first import.
/// Resolving a resync any other way makes it lossier than the import it
/// replays -- UDDF, Subsurface and DAN DL7 gas switches name a tank by
/// `tankRef`/`gasMixRef` and never by `tankIndex`.
class _ParsedTanks {
  const _ParsedTanks._({
    required this.idsByIndex,
    required this.idByTankRef,
    required this.idByGasMixRef,
    required this.written,
  });

  factory _ParsedTanks.from({
    required List<Map<String, dynamic>> tanksData,
    required List<String?> idsByIndex,
    Set<String> written = const {},
  }) {
    // A file tank resync could place on no stored cylinder has no id, but it
    // stays in both maps as null: a switch that names it, or whose mix it
    // carries first, belongs to it and must not move to a placed sibling
    // (issue #5522).
    final idByTankRef = <String, String?>{};
    final idByGasMixRef = <String, String?>{};
    for (var i = 0; i < idsByIndex.length && i < tanksData.length; i++) {
      final id = idsByIndex[i];
      final ref = (tanksData[i]['uddfTankId'] as String?)?.trim();
      if (ref != null && ref.isNotEmpty) idByTankRef[ref] = id;
      // First tank on a given gas wins, matching the import path: several
      // tanks routinely share one mix.
      final mixRef = (tanksData[i]['uddfGasMixRef'] as String?)?.trim();
      if (mixRef != null &&
          mixRef.isNotEmpty &&
          !idByGasMixRef.containsKey(mixRef)) {
        idByGasMixRef[mixRef] = id;
      }
    }
    return _ParsedTanks._(
      idsByIndex: idsByIndex,
      idByTankRef: idByTankRef,
      idByGasMixRef: idByGasMixRef,
      written: Set.unmodifiable(written),
    );
  }

  final List<String?> idsByIndex;

  /// The cylinders this resync added or changed a value on: the only ones
  /// it attributes to a source (issue #5529).
  final Set<String> written;

  /// A null value is a file tank this resync left unplaced.
  final Map<String, String?> idByTankRef;

  /// A null value is a mix whose first file tank this resync left unplaced.
  final Map<String, String?> idByGasMixRef;

  /// `tankIndex` is a position in `diveData['tanks']`, never a `tank_order`.
  String? idAt(int? index) =>
      index != null && index >= 0 && index < idsByIndex.length
      ? idsByIndex[index]
      : null;

  /// Resolves a switch the way the import did: `tankRef`, then the first tank
  /// on `gasMixRef`, then `tankIndex`. A key that names a file tank decides
  /// the switch even when that tank was left unplaced: the switch is then
  /// skipped rather than written onto another cylinder (issue #5522).
  String? idForSwitch(Map<String, dynamic> gasSwitch) {
    final tankRef = (gasSwitch['tankRef'] as String?)?.trim();
    if (tankRef != null &&
        tankRef.isNotEmpty &&
        idByTankRef.containsKey(tankRef)) {
      return idByTankRef[tankRef];
    }
    final gasMixRef = (gasSwitch['gasMixRef'] as String?)?.trim();
    if (gasMixRef != null &&
        gasMixRef.isNotEmpty &&
        idByGasMixRef.containsKey(gasMixRef)) {
      return idByGasMixRef[gasMixRef];
    }
    return idAt(gasSwitch['tankIndex'] as int?);
  }
}
