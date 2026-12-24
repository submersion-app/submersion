import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;

import 'package:submersion/core/profile/event_depth_at_time.dart';
import 'package:submersion/features/dive_computer/data/services/parsed_dive_mapper.dart'
    show parsedGpsFix;
import 'package:submersion/features/transmitters/data/services/transmitter_auto_registrar.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/surface_pressure_limits.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/changed_columns.dart';
import 'package:submersion/features/dive_log/data/services/cylinder_hand_set_fields.dart';
import 'package:submersion/features/dive_log/data/services/hose_row_values.dart';
import 'package:submersion/features/dive_log/data/services/hand_set_fields.dart';
import 'package:submersion/features/dive_log/data/services/hand_set_snapshot.dart';
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';
import 'package:submersion/features/dive_log/data/services/user_event_preservation.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/dive_water_temp_fill.dart';
import 'package:submersion/core/utils/time_weighted_mean.dart';
import 'package:submersion/features/dive_computer/data/services/downloaded_tank_defaults.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_owner_settings.dart';
import 'package:submersion/core/profile/surfacing_pressure.dart';
import 'package:submersion/core/profile/tank_pressure_glitches.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/rewrite_row_ids.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_computer/data/services/bailout_gas_claim.dart';
import 'package:submersion/features/dive_computer/data/services/libdc_dive_mode.dart';
import 'package:submersion/features/dive_computer/data/services/parsed_dive_start_time.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_batch_service.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_empty_parse.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_file_cylinders.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_file_values.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_tank_pairing.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/safety_findings_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_series_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_source_links.dart';
import 'package:submersion/features/dive_log/domain/codecs/deco_type.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample.dart'
    as codec;
import 'package:submersion/features/dive_log/domain/codecs/tank_pressure_series_codec.dart'
    show TankPressureSample;
import 'package:submersion/features/dive_log/domain/entities/profile_series_revision.dart';
import 'package:submersion/features/dive_log/domain/services/bottom_time_calculator.dart';
import 'package:submersion/features/dive_log/domain/services/hydrotank_role_upgrade.dart';
import 'package:submersion/features/dive_log/domain/services/source_ownership.dart';
import 'package:submersion/features/dive_log/domain/services/series_source_owner.dart';
import 'package:submersion/features/dive_computer/data/services/parsed_tank_resolver.dart';
import 'package:submersion/features/dive_computer/domain/entities/downloaded_dive.dart';
import 'package:submersion/features/dive_computer/data/services/dive_parser.dart';
import 'package:submersion/features/dive_computer/data/services/guessed_tank_role.dart';
import 'package:submersion/features/dive_computer/data/services/sidemount_stand_in_tanks.dart';
import 'package:submersion/features/dive_log/domain/services/sidemount_stand_in.dart';
import 'package:submersion/features/dive_computer/data/services/transmitter_registry_matcher.dart';
import 'package:submersion/features/dive_computer/data/services/unused_oc_gas_cleanup.dart';
import 'package:submersion/features/dive_log/domain/services/tank_pressure_series.dart';
import 'package:submersion/features/dive_computer/data/services/libdc_sample_units.dart';
import 'package:submersion/features/dive_log/data/repositories/cylinder_numbers_query.dart';
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';

part 'reparse_service_cylinders.dart';
part 'reparse_service_dive_fill.dart';
part 'reparse_service_profile_coverage.dart';

/// Service responsible for applying re-parsed dive computer data back to the
/// database while respecting the computer-authored vs user-authored field
/// boundary.
///
/// This is the single point where the allowlist is enforced. Both the
/// `replaceSource` path and the manual re-parse path call through here.
class ReparseService {
  static final _log = LoggerService.forClass(ReparseService);
  final AppDatabase db;

  /// The diver's preference for reading cylinder end pressure at the moment of
  /// surfacing rather than at the end of the recording (issue #1092). Reparse
  /// is how an already-imported dive picks the rule up, so it has to agree
  /// with the live download path.
  final bool trimTankPressureAtSurfacing;

  /// The diver's transmitter registry, read per re-parsed dive so an entry
  /// saved a moment ago applies. Null (or a failing load) means no mapping.
  final TransmitterMatcherLoader? _transmitterMatcherLoader;

  /// The diver's switch for leaving out open-circuit gases no transmitter
  /// read and the diver never breathed (issue #3668). Re-parse is how an
  /// already-imported dive sheds them, so it agrees with the download path.
  final bool omitUnusedOcGases;

  /// The diver's default tank preset, whatever the import opt-in says, so a
  /// cylinder the pre-v1.8.1 importer filled from it is recognised as the
  /// importer's and not the diver's (issue #3668). Null, or a failing load,
  /// means no preset: such a cylinder then counts as edited and is kept.
  final Future<TankPresetEntity?> Function()? _cleanupTankPresetLoader;

  /// The settings of the diver who owns a dive, which replace the four
  /// above for that dive's re-parse. Null applies the four above to every
  /// dive, as a test or a single-diver caller wants.
  final ReparseOwnerSettingsLoader? _ownerSettingsLoader;

  /// The default tank a cylinder this re-parse adds is filled from, as a
  /// download fills one. Set only through [_ownerSettingsLoader].
  final Future<TankPresetEntity?> Function()? _defaultTankPresetLoader;

  /// The libdivecomputer version this build parses with, recorded on each
  /// source a re-parse rewrites, as a download records it. Null keeps the
  /// version the source has.
  final Future<String?> Function()? _libdivecomputerVersionLoader;

  ReparseService({
    required this.db,
    this.trimTankPressureAtSurfacing = true,
    this.omitUnusedOcGases = false,
    Future<TankPresetEntity?> Function()? cleanupTankPresetLoader,
    TransmitterMatcherLoader? transmitterMatcherLoader,
    ReparseOwnerSettingsLoader? ownerSettingsLoader,
    Future<String?> Function()? libdivecomputerVersionLoader,
    ProfileSeriesRepository? profileSeries,
    TankPressureSeriesRepository? tankSeries,
  }) : _transmitterMatcherLoader = transmitterMatcherLoader,
       _libdivecomputerVersionLoader = libdivecomputerVersionLoader,
       _cleanupTankPresetLoader = cleanupTankPresetLoader,
       _ownerSettingsLoader = ownerSettingsLoader,
       _defaultTankPresetLoader = null,
       _sync = SyncRepository(database: db),
       _profileSeries =
           profileSeries ??
           ProfileSeriesRepository(
             database: db,
             syncRepository: SyncRepository(database: db),
           ),
       _tankSeries =
           tankSeries ??
           TankPressureSeriesRepository(
             database: db,
             syncRepository: SyncRepository(database: db),
           );

  /// [base] with [settings] in place of its own, for one dive's re-parse.
  ReparseService._forOwner(ReparseService base, ReparseOwnerSettings settings)
    : db = base.db,
      trimTankPressureAtSurfacing = settings.trimTankPressureAtSurfacing,
      omitUnusedOcGases = settings.omitUnusedOcGases,
      _cleanupTankPresetLoader = settings.cleanupTankPresetLoader,
      _transmitterMatcherLoader = settings.transmitterMatcherLoader,
      _defaultTankPresetLoader = settings.defaultTankPresetLoader,
      _ownerSettingsLoader = null,
      _libdivecomputerVersionLoader = base._libdivecomputerVersionLoader,
      _sync = base._sync,
      _profileSeries = base._profileSeries,
      _tankSeries = base._tankSeries;

  final SyncRepository _sync;
  final ProfileSeriesRepository _profileSeries;
  final TankPressureSeriesRepository _tankSeries;

  /// The libdivecomputer version a re-parse records on each source it
  /// rewrites: this build's, the one that parsed the bytes. Null when no
  /// loader is set or it fails, and the source then keeps its own, so a
  /// source never claims a version that did not parse it.
  Future<String?> currentLibdivecomputerVersion() async {
    final loader = _libdivecomputerVersionLoader;
    if (loader == null) return null;
    try {
      return await loader();
    } catch (e, st) {
      _log.warning(
        'Could not read the libdivecomputer version',
        error: e,
        stackTrace: st,
      );
      return null;
    }
  }

  /// This service as it applies to [diveId]: configured with the settings of
  /// the diver who owns the dive when [_ownerSettingsLoader] is set, as a
  /// download reads the settings of the diver it imports for. A failing load
  /// falls back to the safe defaults a download falls back to (every gas
  /// kept, end pressures at surfacing, no preset, no registry), never to the
  /// active diver's, which would decide another diver's cylinders.
  Future<ReparseService> _forOwnerOf(String diveId) async {
    final loader = _ownerSettingsLoader;
    if (loader == null) return this;
    final diverId =
        await (db.selectOnly(db.dives)
              ..addColumns([db.dives.diverId])
              ..where(db.dives.id.equals(diveId)))
            .map((row) => row.read(db.dives.diverId))
            .getSingleOrNull();
    try {
      return ReparseService._forOwner(this, await loader(diverId));
    } catch (e, st) {
      _log.warning(
        'Settings of the dive\'s diver unavailable; re-parsing with defaults',
        error: e,
        stackTrace: st,
      );
      return ReparseService._forOwner(this, const ReparseOwnerSettings());
    }
  }

  /// The default tank a cylinder this re-parse adds is filled from, or null.
  /// Logged rather than thrown: a re-parse never fails over a preset.
  Future<TankPresetEntity?> _loadDefaultTankPreset() async {
    final loader = _defaultTankPresetLoader;
    if (loader == null) return null;
    try {
      return await loader();
    } catch (e, st) {
      _log.warning(
        'Default tank preset unavailable; adding cylinders without one',
        error: e,
        stackTrace: st,
      );
      return null;
    }
  }

  Future<TransmitterMatcher> _loadMatcher() async {
    final loader = _transmitterMatcherLoader;
    if (loader == null) return const TransmitterMatcher.empty();
    try {
      return await loader();
    } catch (_) {
      return const TransmitterMatcher.empty();
    }
  }

  /// Logged rather than silent: without the preset, every cylinder an earlier
  /// download filled from it is kept, and the diver would see the switch
  /// apparently do nothing.
  Future<TankPresetEntity?> _loadCleanupTankPreset() async {
    final loader = _cleanupTankPresetLoader;
    if (loader == null) return null;
    try {
      return await loader();
    } catch (e, st) {
      _log.warning(
        'Default tank preset unavailable; keeping preset-filled cylinders',
        error: e,
        stackTrace: st,
      );
      return null;
    }
  }

  /// Apply a freshly parsed dive to the database, updating only
  /// computer-authored fields and preserving user-authored fields.
  ///
  /// [rawData] and [rawFingerprint] use `Value.absent()` when null to avoid
  /// overwriting existing blobs during the re-parse path.
  ///
  /// Returns whether the dive's profile strand was left untouched because
  /// this source does not own it -- see [sourceOwnsProfileStrand].
  ///
  /// When several sources share an outer transaction, the caller sets
  /// [registerTransmitters] to false and registers once after commit.
  ///
  /// Throws [EmptyParseException], writing nothing, when [parsed] carries no
  /// dive (see [isEmptyParse], issue #3368).
  ///
  /// A value the diver set by hand stays, unless it is in [replaceHandSet]
  /// (issue #4909); [handSetKept] lists each kept value this parse would
  /// have changed. Only a primary source writes the dive's values, so only
  /// it keeps any. A cylinder's values the diver set by hand stay the same
  /// way, on a dive whose cylinders the parse rewrites (issue #5057).
  ///
  /// Applies the settings of the diver who owns the dive (see [_forOwnerOf]).
  Future<({bool profilePreserved, List<HandSetReviewChange> handSetKept})>
  applyParsedUpdate({
    required String diveId,
    required String sourceRowId,
    required pigeon.ParsedDive parsed,
    required String? descriptorVendor,
    required String? descriptorProduct,
    required int? descriptorModel,
    required String? libdivecomputerVersion,
    Uint8List? rawData,
    Uint8List? rawFingerprint,
    bool registerTransmitters = true,
    Iterable<HandSetReviewChange> replaceHandSet = const [],
  }) async => (await _forOwnerOf(diveId))._applyParsedUpdate(
    diveId: diveId,
    sourceRowId: sourceRowId,
    parsed: parsed,
    descriptorVendor: descriptorVendor,
    descriptorProduct: descriptorProduct,
    descriptorModel: descriptorModel,
    libdivecomputerVersion: libdivecomputerVersion,
    rawData: rawData,
    rawFingerprint: rawFingerprint,
    registerTransmitters: registerTransmitters,
    replaceHandSet: replaceHandSet,
  );

  Future<({bool profilePreserved, List<HandSetReviewChange> handSetKept})>
  _applyParsedUpdate({
    required String diveId,
    required String sourceRowId,
    required pigeon.ParsedDive parsed,
    required String? descriptorVendor,
    required String? descriptorProduct,
    required int? descriptorModel,
    required String? libdivecomputerVersion,
    required Uint8List? rawData,
    required Uint8List? rawFingerprint,
    required bool registerTransmitters,
    required Iterable<HandSetReviewChange> replaceHandSet,
  }) async {
    // Before the transaction, so an empty parse leaves even the source row's
    // lastParsedAt and clock alone and nothing is staged for sync.
    if (isEmptyParse(parsed)) throw const EmptyParseException();

    // The water temperature fill is raw SQL, which Drift's streams do not
    // see, so its change is announced after commit.
    var filledWaterTemp = false;
    final outcome = await db.transaction(() async {
      final now = DateTime.now();
      final originalSource =
          await (db.select(db.diveDataSources)..where(
                (t) => t.id.equals(sourceRowId) & t.diveId.equals(diveId),
              ))
              .getSingle();
      final replayingRaw = originalSource.rawData != null && rawData == null;
      final keepsMacDive = replayingRaw && macDiveValuesWin(originalSource);

      // ------------------------------------------------------------------
      // 1. Update DiveDataSources snapshot fields
      // ------------------------------------------------------------------
      final sourceChanged = await (_updateSourceRow(
        prior: originalSource,
        parsed: parsed,
        descriptorVendor: descriptorVendor,
        descriptorProduct: descriptorProduct,
        descriptorModel: descriptorModel,
        libdivecomputerVersion: libdivecomputerVersion,
        rawData: rawData,
        rawFingerprint: rawFingerprint,
        now: now,
        preserveClock: replayingRaw,
      ));

      // ------------------------------------------------------------------
      // 2. Read the source row: its isPrimary gates the Dives row in step 4
      // ------------------------------------------------------------------
      final sourceRow = originalSource;

      final sourceRows = await (db.select(
        db.diveDataSources,
      )..where((t) => t.diveId.equals(diveId))).get();
      final sources = [
        for (final r in sourceRows) (id: r.id, computerId: r.computerId),
      ];

      // A manual edit stays, and a live one stays the live generation of its
      // source, the fresh parse landing beneath it. The edit names its source
      // and no computer, the shape a file import's own series has, and a
      // computer delete leaves on a download's: the edit's synced mark tells
      // them apart, live or demoted (issue #4386), and for a series written
      // before the mark, liveEditIds, the rule a resync keeps an edit by,
      // reads it off the generation demoted beneath it, and _keptEdits off a
      // recording left live beside it. An edit that lost its source is kept
      // too, whoever re-parses (issue #4529).
      // Read once: nothing below writes a series before the replace.
      final series = await _profileSeries.getIdentitiesForDive(diveId);
      final revisions = await _profileSeries.getRevisionsForDive(diveId);
      final keptEdits = _keptEdits(
        series,
        revisions,
        sourceRow.id,
        sourceRow.computerId,
        sources,
      );
      final beneathEdit = sourceRow.isPrimary && keptEdits.anyLive;
      final computerId = sourceRow.computerId;
      final isMultiSource = _isMultiSource(
        sourceRow,
        sourceRows,
        series,
        keptEdits: keptEdits.ids,
      );
      final ownsStrand = sourceOwnsProfileStrand(sourceRow, sourceRows);

      // A switch list the diver edited is theirs (issue #32): the re-parse
      // rewrites events, cylinders and pressure as before but leaves every
      // switch row alone, the way it keeps an edited profile.
      final diveRow = await (db.select(
        db.dives,
      )..where((t) => t.id.equals(diveId))).getSingle();
      final keepsSwitches = diveRow.gasSwitchesEdited;

      // The surface pressure this re-parse fills, from whichever source it
      // is: only a dive that has none takes it, as a secondary computer's
      // download does (#4208), so a dive downloaded before the field was read
      // can be backfilled. Until then a stored value was typed by the diver,
      // or came from a file import or a weather fetch.
      final filledSurfacePressure = diveRow.surfacePressure == null
          ? plausibleSurfacePressureBar(parsed.surfacePressureBar)
          : null;

      // ------------------------------------------------------------------
      // 3. Replace the series this source wrote on its computerId's strand
      //    (#4367), but only when this source actually authored that strand
      //    in its own parse frame (#1164).
      // ------------------------------------------------------------------
      // A replay is checked wherever it writes depths onto the dive: the
      // strand's owner, and the primary source, which writes the dive's
      // summary even where another archived source on its computer, or a
      // merge, leaves it no strand of its own.
      if (replayingRaw && (ownsStrand || sourceRow.isPrimary)) {
        await _checkProfileCoverage(
          parsed,
          series,
          keptEdits.ids,
          keptEdits.parentRecordings,
          originalSource,
          sources,
        );
      }
      if (ownsStrand) {
        // Parsed times are on this computer's own clock. Multi-computer
        // consolidation re-based the folded-in strand onto the dive's clock
        // and recorded the shift on the source row; the raw bytes carry no
        // trace of it, so re-applying it is the only way the re-parsed strand
        // still lines up with the primary's (#1177). Zero for every
        // unconsolidated source, which is the overwhelming majority.
        //
        // Only this strand needs it. The event/gas-switch/tank-pressure
        // re-inserts below are gated on `!isMultiSource`, and a consolidated
        // dive is always multi-source: apply() backfills a primary source row
        // on the target before folding anything in, so the offset-bearing row
        // never arrives alone. A row that did arrive alone would be
        // non-primary, which sourceOwnsProfileStrand already refuses.
        await _replaceDiveProfiles(
          diveId: diveId,
          computerId: computerId,
          sourceId: sourceRow.id,
          sources: sources,
          series: series,
          keptEdits: keptEdits.ids,
          parentRecordings: keptEdits.parentRecordings,
          liveEditKept: keptEdits.anyLive,
          parsed: parsed,
          isPrimary: sourceRow.isPrimary,
          timeOffset: sourceRow.timeOffsetSeconds ?? 0,
        );
      }

      // ------------------------------------------------------------------
      // 4. Update Dives row (allowlisted columns only). After the profile:
      //    a dive re-parsed before #3189 holds its recording live beside the
      //    edit, and the depths under an edit are read from what stays live.
      // ------------------------------------------------------------------
      var handSetKept = const <HandSetChange>[];
      final bool diveChanged;
      if (sourceRow.isPrimary) {
        final written = await _updateDiveRow(
          diveRow: diveRow,
          parsed: parsed,
          now: now,
          vendor: descriptorVendor,
          beneathEdit: beneathEdit,
          surfacePressure: filledSurfacePressure,
          replaceHandSet: replaceHandSet.whereType<HandSetChange>(),
          preserveStart: replayingRaw && originalSource.entryTime != null,
          keepsMacDive: keepsMacDive,
          source: originalSource,
        );
        handSetKept = written.kept;
        diveChanged = written.changed;
      } else {
        diveChanged = await _fillFromSecondarySource(
          diveRow: diveRow,
          parsed: parsed,
          surfacePressure: filledSurfacePressure,
          now: now,
        );
      }
      // After the source row and the dive's own values are written, as the
      // download fills it after every import.
      final waterTempFilled = await _fillWaterTempFromSources(diveRow);
      if (waterTempFilled) filledWaterTemp = true;

      // ------------------------------------------------------------------
      // 5. Replace DiveProfileEvents, GasSwitches, TankPressureProfiles
      //    Events, switches and tank pressure carry computerId and are
      //    stamped with this source's computer below. Only switches stamped
      //    with this source's computer are replaced: one with no computer is
      //    the diver's (DiverGasSwitchWriter) or one the v258 backfill could
      //    not place, and stays (issue #5525).
      // ------------------------------------------------------------------

      // Only replace events/switches/pressure for single-source dives.
      // Multi-source dives skip this to avoid destroying data from other
      // sources. A combined dive can carry a single source row when only
      // one original had one, so the ownership guard applies here too --
      // otherwise the merge's own surface-gap markers are deleted (#1164).
      final rewritesEvents = !isMultiSource && ownsStrand;

      // The cylinders this parse resolves to. A re-parse reads the exact same
      // raw bytes as the original download, so resolving to none means the
      // parser or resolver produced less than a previous parse of those same
      // bytes did, never a genuine "the diver's tank is gone", which the raw
      // bytes cannot express. With no cylinder the tank/gas-switch/pressure
      // rewrite could only delete: pressure and switches attach to a
      // cylinder, so there would be nothing to put back. Gating the rewrite
      // on it stops such a parse from permanently deleting tank pressure
      // history it has nothing to replace (issue #1853).
      //
      // This checks the resolved cylinders, not the raw parsed fields,
      // because the two can disagree: a gauge dive reporting a gas mix, or
      // sample pressure with no tank record or gas mix, resolves to none.
      final resolvedTanks = rewritesEvents
          ? resolveParsedTanks(
              parsed,
              trimAtSurfacing: trimTankPressureAtSurfacing,
              vendor: descriptorVendor,
            )
          : const <DownloadedTank>[];
      final rewritesTanks = resolvedTanks.isNotEmpty;
      final rewritesSwitches = rewritesTanks && !keepsSwitches;

      // The cylinders of this source's pressure series, each with its first
      // reading, read before the series go: the cylinders this source's
      // pressure already sat on tell which one is the transmitter's (#5151).
      var seriesStarts = const <String, double?>{};
      var insertedEventIds = const <String>[];
      if (rewritesEvents) {
        // Tombstoned: a peer's import only upserts these, so a row removed
        // here without one would linger there beside its re-inserted copy.
        // The diver's own events are not the parse's to replace (#4109).
        // A re-parse replaces the computer's events, switches and pressure
        // series outright, so a parser fix can also remove a false record.
        // The scope names this source's computer, never the whole dive: a
        // peer may hold another computer's events on it that this device
        // has not seen yet, and this parse replaces none of them.
        await deleteReplacedEvents(
          db: db,
          sync: _sync,
          diveId: diveId,
          computerId: computerId,
        );
        if (rewritesSwitches) {
          await _deleteAndTombstone(
            'gasSwitches',
            await _computerSwitchIdsOf(diveId, computerId),
            diveId: diveId,
          );
        }
        // The pressure series themselves go after the carry-over below,
        // which decides the cylinders whose series this parse replaces.
        if (rewritesTanks) {
          seriesStarts = await _seriesStartsOf(
            diveId,
            sourceId: sourceRow.id,
            computerId: computerId,
          );
        }
        insertedEventIds = await _insertEvents(
          diveId: diveId,
          computerId: computerId,
          sourceId: sourceRow.id,
          parsed: parsed,
          now: now,
        );
      }

      // ------------------------------------------------------------------
      // 6. DiveTanks carry-over (primary + single-source only)
      //    Skip for non-primary or multi-source dives to avoid overwriting
      //    tank data owned by other sources, and for a parse resolving to
      //    no cylinder at all (see [resolvedTanks] above).
      // ------------------------------------------------------------------
      var cylindersKept = const <CylinderHandSetChange>[];
      // The cylinders this parse added or changed a value on: only these are
      // stamped and staged, so a cylinder it left as it was (the diver's own
      // stage among them) keeps the clock of its last real edit.
      final cylindersWritten = <String>{};
      var insertedSwitchIds = const <String>[];
      if (rewritesTanks) {
        // Resolved once: the bailout claim reads them, and so does the
        // switch rewrite below.
        final switches = resolveGasSwitches(parsed);
        // The switches still on the dive: every one on a dive whose list the
        // diver edited, otherwise every one not stamped with this source's
        // computer, which the scoped delete above left (the diver's own, one
        // the v258 backfill could not place, or all of a source whose
        // computer was deleted).
        final keptSwitches = await (db.select(
          db.gasSwitches,
        )..where((t) => t.diveId.equals(diveId))).get();
        // The cylinders they name, which carry-over must not remove.
        final switchedTankIds = {for (final row in keptSwitches) row.tankId};
        // The dive's pressure series by cylinder, read before the carry-over
        // removes any cylinder, whose series its delete cascades away.
        final storedSeriesTanks = await _seriesTanksOf(diveId);
        final carried = await _carryOverTanks(
          diveId: diveId,
          source: sourceRow,
          keepsMacDive: keepsMacDive,
          resolvedTanks: resolvedTanks,
          parsed: parsed,
          switches: switches,
          switchedTankIds: switchedTankIds,
          seriesStarts: seriesStarts,
          replaceCylinders: replaceHandSet.whereType<CylinderHandSetChange>(),
          now: now,
        );
        final tankIdsByIndex = carried.tankIdsByIndex;
        cylindersWritten.addAll(carried.written);
        // A cylinder the carry-over kept without pairing it (a value the
        // diver set by hand, a stored gas switch naming it, or no source
        // index) keeps its pressure series: this parse writes none for it,
        // so deleting it would lose that history for good (issue #5524), as
        // resync already avoids (#276). Every other series goes and is
        // tombstoned, so a peer's upsert does not keep it beside the series
        // re-inserted below: the paired cylinders' (a parser fix can drop a
        // false record), and those of the cylinders the carry-over removed.
        final keptUnpaired = {
          ...await _idsOf(db.diveTanks, diveId),
        }.difference(tankIdsByIndex.values.toSet());
        await _deleteAndTombstone(TankPressureSeriesRepository.entityType, [
          for (final MapEntry(key: seriesId, value: tankId)
              in storedSeriesTanks.entries)
            if (!keptUnpaired.contains(tankId)) seriesId,
        ], diveId: diveId);
        final backfill = await _replaceTankPressureProfiles(
          diveId: diveId,
          computerId: computerId,
          sourceId: sourceRow.id,
          parsed: parsed,
          tankIdsByIndex: tankIdsByIndex,
          cylinderNumbers: carried.cylinderNumbers,
          replaceCylinders: replaceHandSet.whereType<CylinderHandSetChange>(),
        );
        cylindersWritten.addAll(backfill.written);
        // A tank this parse gained is new, with no source yet (v251, issue
        // #2716); a single-source dive's one source is it. Only a cylinder
        // this parse wrote, in the carry-over or the pressure backfill: one
        // the diver added and the parse left alone keeps its clock (issue
        // #5529). After the backfill, so its pressure series are in place
        // for the attribution to read.
        await attributeTankSources(
          db,
          _sync,
          diveId,
          now: now.millisecondsSinceEpoch,
          only: Set.of(cylindersWritten),
        );
        cylindersKept = [
          ...carried.kept,
          // Values MacDive recorded stay without a word, as in an import.
          if (!keepsMacDive) ...backfill.kept,
        ];
        if (rewritesSwitches) {
          insertedSwitchIds = await _insertGasSwitches(
            diveId: diveId,
            computerId: computerId,
            switches: switches,
            tankIdsByIndex: tankIdsByIndex,
            // A kept switch with no computer applies to every computer, so
            // the parse's switch at its cylinder and moment is already
            // there, as on a Replace Source download (#2582).
            held: {
              for (final row in keptSwitches)
                if (row.computerId == null) (row.tankId, row.timestamp),
            },
            now: now,
          );
        }
      }

      // ------------------------------------------------------------------
      // 7. Stage what this re-parse wrote. Each rewritten child is staged
      //    itself and travels without the dive
      //    (SyncDataSerializer.parentGatedChildEntities). The dive row, the
      //    source row and each cylinder are staged only when a value on them
      //    changed: they resolve whole-row by clock, so re-stamping one the
      //    parse left as it was would let this device's copy win over a
      //    newer edit to it made on another device, and a bulk re-parse did
      //    that to every dive (issue #5529).
      // ------------------------------------------------------------------
      final stagedAt = now.millisecondsSinceEpoch;
      Future<void> stage(String entityType, Iterable<String> ids) async {
        for (final id in ids) {
          await _sync.markRecordPending(
            entityType: entityType,
            recordId: id,
            localUpdatedAt: stagedAt,
          );
        }
      }

      if (sourceChanged) await stage('diveDataSources', [sourceRowId]);
      // Only the events this parse inserted. Every other row on the dive (the
      // diver's own, or one this parse did not write) is left as it was, and
      // a fresh stamp on it would let this device's copy beat a move, edit or
      // delete of it made on another device.
      await stage('diveProfileEvents', insertedEventIds);
      if (cylindersWritten.isNotEmpty) {
        // A written cylinder a later step merged away is tombstoned instead.
        final remaining = (await _idsOf(db.diveTanks, diveId)).toSet();
        await stage('diveTanks', cylindersWritten.where(remaining.contains));
      }
      // gasSwitches is only touched (deleted + re-inserted) alongside tanks,
      // and never on a dive whose list the diver edited; see the guards
      // above. Only the switches the parse wrote are staged: re-stamping the
      // diver's kept ones would let this copy win over a newer edit to them
      // on another device.
      await stage('gasSwitches', insertedSwitchIds);
      // A filled water temperature is a change too, which the stamp
      // publishes, as the download stages it.
      if (diveChanged || waterTempFilled) await stage('dives', [diveId]);

      // ------------------------------------------------------------------
      // 8. Drop the stored safety review when this re-parse rewrote what it
      //    graded, so it recomputes on next view (#1641): the dive row's
      //    gradient factors and mode (primary only), the surface pressure the
      //    ppO2, CNS and OTU findings read (any source that filled it), or
      //    the profile strand and, under it, the events, tanks and gas
      //    switches (ownsStrand). A re-parse that rewrote none of them leaves
      //    a valid review alone, rather than tombstoning it on every peer.
      //    Both reparseDive and ReparseBatchService.run land here.
      // ------------------------------------------------------------------
      // diveChanged covers both dive-row cases: a primary that changed a
      // value, and any source that filled the surface pressure.
      if (diveChanged || ownsStrand) {
        await SafetyFindingsRepository.clearReviewForDive(db, _sync, diveId);
      }

      return (
        profilePreserved: !ownsStrand,
        handSetKept: <HandSetReviewChange>[...handSetKept, ...cylindersKept],
      );
    });
    if (filledWaterTemp) db.notifyUpdates({TableUpdate.onTable(db.dives)});
    // After commit, so an auto-sync publishes it. A non-primary re-parse
    // writes no series, whose repositories otherwise announce the change.
    SyncEventBus.notifyLocalChange();
    // A serial the re-parse reads for the first time gets its Transmitter
    // item and joins the dive, as a download's does (issue #3676).
    if (registerTransmitters) await registerTransmittersForDives([diveId]);
    return outcome;
  }

  /// The values the diver set by hand on [diveId] that applying [parsed]
  /// from [sourceRowId] would replace, each with the parse's value: the
  /// dive's in [HandSetField] order (issue #4909), then its cylinders' in
  /// cylinder order (issue #5057). Writes nothing.
  ///
  /// Reads as [applyParsedUpdate] writes: only a primary source writes the
  /// dive's values, a live profile edit gives the depths, and only the one
  /// source of a dive whose profile it wrote rewrites the cylinders. A dive
  /// with nothing marked, or an empty parse, has none.
  Future<List<HandSetReviewChange>> previewHandSetChanges({
    required String diveId,
    required String sourceRowId,
    required pigeon.ParsedDive parsed,
    required String? descriptorVendor,
  }) async => (await _forOwnerOf(diveId))._previewHandSetChanges(
    diveId: diveId,
    sourceRowId: sourceRowId,
    parsed: parsed,
    descriptorVendor: descriptorVendor,
  );

  Future<List<HandSetReviewChange>> _previewHandSetChanges({
    required String diveId,
    required String sourceRowId,
    required pigeon.ParsedDive parsed,
    required String? descriptorVendor,
  }) async {
    if (isEmptyParse(parsed)) return const [];
    final diveRow = await (db.select(
      db.dives,
    )..where((t) => t.id.equals(diveId))).getSingle();
    final sourceRows = await (db.select(
      db.diveDataSources,
    )..where((t) => t.diveId.equals(diveId))).get();
    final sourceRow = sourceRows.firstWhere((r) => r.id == sourceRowId);
    if (!sourceRow.isPrimary) return const [];
    final series = await _profileSeries.getIdentitiesForDive(diveId);
    return [
      ...await _previewDiveChanges(
        diveRow,
        sourceRow,
        sourceRows,
        parsed,
        descriptorVendor,
      ),
      if (!_isMultiSource(
            sourceRow,
            sourceRows,
            series,
            // Read as the apply reads them; only a source with no computer
            // asks, so only it reads the history.
            keptEdits: sourceRow.computerId == null
                ? _keptEdits(
                    series,
                    await _profileSeries.getRevisionsForDive(diveId),
                    sourceRow.id,
                    null,
                    [
                      for (final r in sourceRows)
                        (id: r.id, computerId: r.computerId),
                    ],
                  ).ids
                : const {},
          ) &&
          sourceOwnsProfileStrand(sourceRow, sourceRows))
        ...await _previewCylinderChanges(
          diveId,
          sourceRow,
          parsed,
          descriptorVendor,
        ),
    ];
  }

  /// Whether a computer besides [sourceRow]'s recorded the dive. Another
  /// computer's series counts as a source too, as the download counts it:
  /// a profile attached before #2002 left that computer no source row, and
  /// its events and pressures no raw data to rebuild. The apply and its
  /// preview both ask this, so the review offers only what the apply does.
  ///
  /// A source whose computer was deleted has no computer to compare with,
  /// so another recording is told by what it names instead (see
  /// [_isOtherRecording]): without this the re-parse deleted the sourceless
  /// computer's events and pressures. [keptEdits] are the edits the re-parse
  /// keeps, never another recording.
  static bool _isMultiSource(
    DiveDataSourcesData sourceRow,
    List<DiveDataSourcesData> sourceRows,
    List<ProfileSeriesIdentity> series, {
    required Set<String> keptEdits,
  }) {
    final computerId = sourceRow.computerId;
    if (sourceRows.length > 1) return true;
    if (computerId != null) {
      return series.any(
        (s) => s.computerId != null && s.computerId != computerId,
      );
    }
    final namesItself = series.any((s) => s.sourceId == sourceRow.id);
    return series.any(
      (s) => _isOtherRecording(
        s,
        sourceRow.id,
        namesItself: namesItself,
        keptEdits: keptEdits,
      ),
    );
  }

  /// Whether series [s] is another computer's recording on the dive of
  /// [sourceId], a source with no computer: one carrying a computer, one
  /// naming another source, or, beside a series naming [sourceId], one
  /// naming neither that is not an edit. A delete strips the computer from
  /// a source's series and leaves the source, so a series naming [sourceId]
  /// is its own whatever it carries (issue #4529).
  static bool _isOtherRecording(
    ProfileSeriesIdentity s,
    String sourceId, {
    required bool namesItself,
    required Set<String> keptEdits,
  }) {
    if (s.sourceId == sourceId) return false;
    if (s.computerId != null || s.sourceId != null) return true;
    return namesItself && s.isEdit != true && !keptEdits.contains(s.id);
  }

  Future<List<HandSetChange>> _previewDiveChanges(
    Dive diveRow,
    DiveDataSourcesData sourceRow,
    List<DiveDataSourcesData> sourceRows,
    pigeon.ParsedDive parsed,
    String? descriptorVendor,
  ) async {
    final marked = HandSetMarks.decode(diveRow.handSetFields).isNotEmpty;
    // An edit only takes fields away, so with none named before reading the
    // series there is nothing to read them for.
    if (!marked && correctedBeforeMarks(diveRow, sourceRow).isEmpty) {
      return const [];
    }
    final diveId = diveRow.id;
    final keptEdits = _keptEdits(
      await _profileSeries.getIdentitiesForDive(diveId),
      await _profileSeries.getRevisionsForDive(diveId),
      sourceRow.id,
      sourceRow.computerId,
      [for (final r in sourceRows) (id: r.id, computerId: r.computerId)],
    );
    if (!marked &&
        correctedBeforeMarks(
          diveRow,
          sourceRow,
          depthsFromEdit: keptEdits.anyLive,
        ).isEmpty) {
      return const [];
    }
    final companion = await _diveRowCompanion(
      diveRow: diveRow,
      parsed: parsed,
      now: DateTime.now(),
      vendor: descriptorVendor,
      beneathEdit: keptEdits.anyLive,
      surfacePressure: null,
      preserveStart: sourceRow.rawData != null && sourceRow.entryTime != null,
      keepsMacDive: macDiveValuesWin(sourceRow),
    );
    return keepHandSetFields(
      companion,
      diveRow,
      source: sourceRow,
      depthsFromEdit: keptEdits.anyLive,
    ).kept;
  }

  /// The ids of [table]'s rows on [diveId].
  Future<List<String>> _idsOf(TableInfo<Table, dynamic> table, String diveId) {
    return db
        .customSelect(
          'SELECT id FROM ${table.actualTableName} WHERE dive_id = ?',
          variables: [Variable<String>(diveId)],
          readsFrom: {table},
        )
        .map((row) => row.read<String>('id'))
        .get();
  }

  /// The ids of [diveId]'s gas switches stamped with [computerId]: the ones a
  /// re-parse of that computer's source replaces. None when [computerId] is
  /// null (a source whose computer was deleted), since a switch with no
  /// computer cannot be told apart from one the diver entered (#5525).
  Future<List<String>> _computerSwitchIdsOf(
    String diveId,
    String? computerId,
  ) async {
    if (computerId == null) return const [];
    final rows =
        await (db.selectOnly(db.gasSwitches)
              ..addColumns([db.gasSwitches.id])
              ..where(
                db.gasSwitches.diveId.equals(diveId) &
                    db.gasSwitches.computerId.equals(computerId),
              ))
            .get();
    return [for (final row in rows) row.read(db.gasSwitches.id)!];
  }

  /// Deletes the [entityType] rows [ids], every one of them on [diveId], and
  /// tombstones them, one tombstone per row, written in one batch. Events go
  /// through [deleteReplacedEvents] instead.
  Future<void> _deleteAndTombstone(
    String entityType,
    List<String> ids, {
    required String diveId,
  }) async {
    if (ids.isEmpty) return;
    final table = switch (entityType) {
      'gasSwitches' => 'gas_switches',
      TankPressureSeriesRepository.entityType => 'tank_pressure_series',
      _ => throw ArgumentError.value(entityType, 'entityType'),
    };
    // In chunks: a long dive's events can outnumber SQLite's ~999
    // variables in one statement.
    for (var i = 0; i < ids.length; i += 900) {
      final chunk = ids.sublist(i, math.min(i + 900, ids.length));
      await db.customStatement(
        'DELETE FROM $table WHERE id IN (${List.filled(chunk.length, '?').join(', ')})',
        chunk,
      );
    }
    await _sync.logDeletions(entityType: entityType, recordIds: ids);
  }

  /// Count how many sources for a given computer have raw data vs not.
  Future<({int withRawData, int withoutRawData})> getRawDataCounts(
    String computerId,
  ) async {
    // One scan for both counts: this runs on every data source write while
    // the computer's page is open (rawDataCountProvider).
    final row = await db
        .customSelect(
          'SELECT COALESCE(SUM(raw_data IS NOT NULL), 0) AS with_data, '
          'COALESCE(SUM(raw_data IS NULL), 0) AS without_data '
          'FROM dive_data_sources WHERE computer_id = ?',
          variables: [Variable(computerId)],
        )
        .getSingle();

    return (
      withRawData: row.read<int>('with_data'),
      withoutRawData: row.read<int>('without_data'),
    );
  }

  /// Check whether any DiveDataSources row for a dive has raw data.
  Future<bool> hasRawData(String diveId) async {
    final result = await db
        .customSelect(
          'SELECT COUNT(*) AS cnt FROM dive_data_sources '
          'WHERE dive_id = ? AND raw_data IS NOT NULL',
          variables: [Variable(diveId)],
        )
        .getSingle();
    return (result.data['cnt'] as int) > 0;
  }

  /// Get all DiveDataSources rows with raw data for a given dive, the
  /// primary first: a value only a dive without one takes (surface pressure,
  /// #4208) is then the primary's, as when the primary's download created
  /// the dive.
  Future<List<DiveDataSourcesData>> getSourcesForDiveReparse(
    String diveId,
  ) async {
    return (db.select(db.diveDataSources)
          ..where((t) => t.diveId.equals(diveId) & t.rawData.isNotNull())
          ..orderBy([
            (t) => OrderingTerm.desc(t.isPrimary),
            (t) => OrderingTerm.asc(t.createdAt),
          ]))
        .get();
  }

  /// Re-parse all sources with raw data for a single dive.
  ///
  /// [parseFn] is the function that calls the native Pigeon API.
  ///
  /// Runs the same per-dive step as a batch re-parse (issue #224): every
  /// source is parsed before any is written, so a parse failure leaves the
  /// dive untouched, and a source missing its descriptors is an error rather
  /// than a silent no-op.
  ///
  /// Returns the error messages (empty on full success) alongside the number
  /// of sources whose profile strand was deliberately left alone -- see
  /// [sourceOwnsProfileStrand]. Callers surface that count so a re-parse on
  /// a combined dive does not look like an unexplained no-op (#1164).
  ///
  /// Values the diver set by hand stay, unless named in [replaceHandSet]
  /// (issue #4909), after [previewReparse].
  Future<({List<String> errors, int profilesPreserved})> reparseDive(
    String diveId, {
    required RawDiveParseFn parseFn,
    Iterable<HandSetReviewChange> replaceHandSet = const [],
  }) => ReparseBatchService(
    this,
  ).reparseSingleDive(diveId, parseFn: parseFn, replaceHandSet: replaceHandSet);

  /// The values the diver set by hand on [diveId] that [reparseDive] would
  /// replace, each with the parse's value (issue #4909). Writes nothing.
  Future<List<HandSetReviewChange>> previewReparse(
    String diveId, {
    required RawDiveParseFn parseFn,
  }) => ReparseBatchService(this).previewSingleDive(diveId, parseFn: parseFn);

  // ==========================================================================
  // Private helpers
  // ==========================================================================

  /// The dive's start instant as this parse reports it, in the source's own
  /// time frame, or null when the parser reported no date.
  ///
  /// Both the source row's provenance window and the dive row's own clock
  /// derive from this one expression so they cannot drift apart across a
  /// re-parse (#1207). When it is null, each row keeps the start it already
  /// stores rather than taking a rolled-over date such as -0001-11-30
  /// (#1640).
  static DateTime? _parsedEntryTime(pigeon.ParsedDive parsed) =>
      parsedDiveStartTime(parsed);

  /// The source columns a re-parse records about itself rather than about
  /// the dive: a change to only these is not one a peer must take.
  static const _bookkeepingSourceColumns = {'libdivecomputer_version'};

  /// Writes this parse's snapshot over [prior], returning whether any value
  /// changed. A parse that changes nothing leaves the row alone, its clock
  /// and [DiveDataSourcesData.lastParsedAt] included (issue #5529).
  Future<bool> _updateSourceRow({
    required DiveDataSourcesData prior,
    required pigeon.ParsedDive parsed,
    required String? descriptorVendor,
    required String? descriptorProduct,
    required int? descriptorModel,
    required String? libdivecomputerVersion,
    required Uint8List? rawData,
    required Uint8List? rawFingerprint,
    required DateTime now,
    required bool preserveClock,
  }) async {
    // The archive cannot carry subsequent source clock repairs or its
    // original download clock reference.
    final entryTime = preserveClock && prior.entryTime != null
        ? prior.entryTime
        : _parsedEntryTime(parsed) ?? prior.entryTime;
    final entryFix = parsedGpsFix(parsed.entryLatitude, parsed.entryLongitude);
    final exitFix = parsedGpsFix(parsed.exitLatitude, parsed.exitLongitude);
    final values = DiveDataSourcesCompanion(
      maxDepth: Value(parsed.maxDepthMeters),
      avgDepth: Value(_avgDepth(parsed)),
      duration: Value(parsed.durationSeconds),
      waterTemp: Value(_minWaterTemp(parsed)),
      // Derived from the samples, matching how the download path fills this
      // column. Written unconditionally so a parser change that drops CNS
      // clears the old value instead of leaving a stale one behind.
      cns: Value(_extractMaxCns(parsed.samples)),
      decoAlgorithm: _decoSetting(parsed, parsed.decoAlgorithm),
      gradientFactorLow: _decoSetting(parsed, parsed.gfLow),
      gradientFactorHigh: _decoSetting(parsed, parsed.gfHigh),
      // What the computer read, so a parse that no longer reads a fix (or
      // reads one off the globe) clears it here; the dive keeps its own.
      entryLatitude: Value(entryFix?.latitude),
      entryLongitude: Value(entryFix?.longitude),
      exitLatitude: Value(exitFix?.latitude),
      exitLongitude: Value(exitFix?.longitude),
      // The download path stamps this window when it inserts the row, so a
      // re-parse has to refresh it or the source keeps advertising the
      // original download's clock while the dive itself moves (#1207).
      // These are load-bearing: DiveSplitService dates a split-out dive
      // from them and DiveConsolidationService carries them onto the
      // target.
      //
      // Raw parse frame, deliberately unshifted by timeOffsetSeconds. The
      // samples in _replaceDiveProfiles are re-based onto the dive's
      // timeline; this window is not, because consolidation copies a
      // folded-in source's entry/exit across untouched and records the
      // shift in timeOffsetSeconds instead.
      entryTime: entryTime != null ? Value(entryTime) : const Value.absent(),
      exitTime: entryTime != null
          ? Value(entryTime.add(Duration(seconds: parsed.durationSeconds)))
          : const Value.absent(),
      descriptorVendor: Value(descriptorVendor),
      descriptorProduct: Value(descriptorProduct),
      descriptorModel: Value(descriptorModel),
      libdivecomputerVersion: Value(libdivecomputerVersion),
      // Only update rawData/rawFingerprint when caller provides non-null
      // values. Value.absent() tells Drift to leave the column untouched.
      rawData: rawData != null ? Value(rawData) : const Value.absent(),
      rawFingerprint: rawFingerprint != null
          ? Value(rawFingerprint)
          : const Value.absent(),
    );
    final changed = changedColumns(values, prior);
    if (changed.isEmpty) return false;
    if (changed.difference(_bookkeepingSourceColumns).isEmpty) {
      // Only the version of the library that parsed the bytes moved, as it
      // does on every dive after an app update. The row resolves whole-row by
      // clock, so a fresh stamp here would let this device's stale copy undo
      // a primary switch, split or removal made on another device. Nor is it
      // written without one (#2644: a peer's newer copy would clear it, and
      // no peer would ever see it). The version is recorded with the row's
      // next real change instead.
      return false;
    }
    await (db.update(
      db.diveDataSources,
    )..where((t) => t.id.equals(prior.id))).write(
      values.copyWith(
        // The row's own clock, so this write is newer than any peer's copy
        // on its own; the stage() after the rewrite marks it for publishing
        // (#2644).
        hlc: Value(await _sync.issueRowClock()),
        lastParsedAt: Value(now),
      ),
    );
    return true;
  }

  /// Writes [_diveRowCompanion]'s values over [diveRow], keeping each value
  /// the diver set by hand unless its field is in [replaceHandSet] (issue
  /// #4909), and each one [source], the source as read before this parse
  /// rewrote it, shows was corrected before marks existed (issue #5528).
  /// Returns the kept values this parse would have changed, and whether it
  /// changed any value; one that changes none writes nothing, so the row's
  /// `updated_at` stays too (issue #5529).
  Future<({List<HandSetChange> kept, bool changed})> _updateDiveRow({
    required Dive diveRow,
    required pigeon.ParsedDive parsed,
    required DateTime now,
    required String? vendor,
    required bool beneathEdit,
    required double? surfacePressure,
    required Iterable<HandSetChange> replaceHandSet,
    required bool preserveStart,
    required bool keepsMacDive,
    required DiveDataSourcesData source,
  }) async {
    final guarded = keepHandSetFields(
      await _diveRowCompanion(
        diveRow: diveRow,
        parsed: parsed,
        now: now,
        vendor: vendor,
        beneathEdit: beneathEdit,
        surfacePressure: surfacePressure,
        preserveStart: preserveStart,
        keepsMacDive: keepsMacDive,
      ),
      diveRow,
      replace: replaceHandSet,
      source: source,
      depthsFromEdit: beneathEdit,
    );
    final changed = changedColumns(
      guarded.companion,
      diveRow,
      ignore: const {'updated_at'},
    ).isNotEmpty;
    if (changed) {
      await (db.update(
        db.dives,
      )..where((t) => t.id.equals(diveRow.id))).write(guarded.companion);
    }
    return (kept: guarded.kept, changed: changed);
  }

  /// The dive row values [parsed] gives [diveRow], as read before this
  /// re-parse wrote anything to it.
  ///
  /// [surfacePressure] is the value to fill, null to leave the stored one;
  /// the caller decides from the dive row it read (see applyParsedUpdate).
  /// [keepsMacDive] leaves what a MacDive logbook recorded as it is (see
  /// [macDiveValuesWin]).
  Future<DivesCompanion> _diveRowCompanion({
    required Dive diveRow,
    required pigeon.ParsedDive parsed,
    required DateTime now,
    required String? vendor,
    required bool beneathEdit,
    required double? surfacePressure,
    required bool preserveStart,
    required bool keepsMacDive,
  }) async {
    final diveId = diveRow.id;
    // A parse with no date leaves both start columns as stored, and the exit
    // follows the dive's effective start (entry time when set, as
    // Dive.effectiveEntryTime reads it), so the re-parse cannot move the dive
    // (#1640).
    final parsedStartMs = preserveStart
        ? null
        : _parsedEntryTime(parsed)?.millisecondsSinceEpoch;
    final startMs = parsedStartMs ?? diveRow.entryTime ?? diveRow.diveDateTime;
    final exitTimeMs = startMs + (parsed.durationSeconds * 1000);
    final bottomTimeSeconds = _calculateBottomTimeFromSamples(
      parsed.samples,
      totalDurationSeconds: parsed.durationSeconds,
    );
    final waterTemp = _minWaterTemp(parsed);
    // The edit stays live, so its depths stay the dive's; the source row above
    // holds what the recording reports. Read from the edit rather than left
    // as stored, so a dive an earlier re-parse reset comes right again (issue
    // #3931).
    final liveDepths = beneathEdit
        ? await _profileSeries.liveDepthSummary(diveId)
        : null;
    // Diluent gas mix (issue #1879), from the same resolved tank list the
    // tank carry-over below derives roles from, so a re-parse always agrees
    // with whichever cylinder carries the Diluent role. Value.absent() keeps
    // a diluent stamped by hand or by another source when this parse found
    // none, the same convention as waterTemp/GPS above.
    final diluent = resolveDiluentGas(
      resolveParsedTanks(
        parsed,
        trimAtSurfacing: trimTankPressureAtSurfacing,
        vendor: vendor,
      ),
    );

    final entryFix = parsedGpsFix(parsed.entryLatitude, parsed.entryLongitude);
    final exitFix = parsedGpsFix(parsed.exitLatitude, parsed.exitLongitude);
    final companion = DivesCompanion(
      diluentO2: diluent != null ? Value(diluent.o2) : const Value.absent(),
      diluentHe: diluent != null ? Value(diluent.he) : const Value.absent(),
      maxDepth: beneathEdit
          ? Value.absentIfNull(liveDepths?.maxDepth)
          : Value(parsed.maxDepthMeters),
      avgDepth: beneathEdit
          ? Value.absentIfNull(liveDepths?.avgDepth)
          : Value(_avgDepth(parsed)),
      runtime: Value(parsed.durationSeconds),
      diveDateTime: parsedStartMs != null
          ? Value(parsedStartMs)
          : const Value.absent(),
      entryTime: parsedStartMs != null
          ? Value(parsedStartMs)
          : const Value.absent(),
      exitTime: Value(exitTimeMs),
      // Null when the samples give none, as a fresh download leaves it; the
      // duration is the runtime, ascent and stops included (issue #5184).
      bottomTime: Value(bottomTimeSeconds),
      // Only overwrite the dive's water temp when this parse produced one,
      // for the same reason as the GPS fields below: Value.absent() keeps a
      // temperature stamped by hand or by another source, while the
      // dive_data_sources row above still records the computer's own answer.
      // A reading outside the plausible window is a sensor glitch the
      // download keeps off the dive (fillDiveWaterTempsFromSources), so it
      // stays off here too.
      waterTemp: waterTemp != null && isPlausibleWaterTemp(waterTemp)
          ? Value(waterTemp)
          : const Value.absent(),
      diveMode: Value(mapLibdcDiveModeCode(parsed.diveMode)),
      // Only when the samples carry CNS, like the water temp above: a value
      // from a file import, a source promotion or the combined-dive repair
      // stays, while the dive_data_sources row records the computer's own
      // answer, none included (issue #5527).
      cnsEnd: Value.absentIfNull(_extractMaxCns(parsed.samples)),
      otu: const Value.absent(), // OTU is not directly in ParsedDive
      gradientFactorLow: _decoSetting(parsed, parsed.gfLow),
      gradientFactorHigh: _decoSetting(parsed, parsed.gfHigh),
      decoAlgorithm: _decoSetting(parsed, parsed.decoAlgorithm),
      decoConservatism: _decoSetting(parsed, parsed.decoConservatism),
      // Only overwrite dive GPS when the computer actually parsed a fix.
      // Value.absent() preserves positions stamped from other sources
      // (GPS track logs, manual entry); the dive_data_sources row above
      // still records exactly what the computer provided.
      entryLatitude: Value.absentIfNull(entryFix?.latitude),
      entryLongitude: Value.absentIfNull(entryFix?.longitude),
      exitLatitude: Value.absentIfNull(exitFix?.latitude),
      exitLongitude: Value.absentIfNull(exitFix?.longitude),
      surfacePressure: Value.absentIfNull(surfacePressure),
      updatedAt: Value(now.millisecondsSinceEpoch),
    );
    return keepsMacDive ? withMacDiveValues(companion, diveRow) : companion;
  }

  /// [timeOffset] shifts every re-inserted sample onto the dive's timeline;
  /// see the note at the call site (issue #1177).
  ///
  /// Replaces only the series this source owns, read by [_ownsSeries]: those
  /// with its `source_id`, whatever computer a delete left them (issue
  /// #4529), plus a row with no source on its own computer strand when this
  /// is the one source on its non-null computer or on the dive. A series
  /// another source wrote, or one that could be either's, is never touched.
  /// Matching on `computer_id` alone took every other null-computer source's
  /// series with it, a file import's primary among them (issue #4367).
  /// [keptEdits] are the manual edits this source owns and any with no
  /// source or computer, which stay, live or demoted (issue #4386);
  /// [liveEditKept] says one of them is the live series, so the fresh parse
  /// lands beneath it. [series] are the dive's series as read before.
  Future<void> _replaceDiveProfiles({
    required String diveId,
    required List<ProfileSeriesIdentity> series,
    required String? computerId,
    required String sourceId,
    required List<({String id, String? computerId})> sources,
    required Set<String> keptEdits,
    required Set<String> parentRecordings,
    required bool liveEditKept,
    required pigeon.ParsedDive parsed,
    required bool isPrimary,
    required int timeOffset,
  }) async {
    final replaced = [
      for (final s in series)
        if (!keptEdits.contains(s.id) &&
            _ownsSeries(
              s,
              sourceId: sourceId,
              computerId: computerId,
              sources: sources,
            ))
          s,
    ];
    final replacedIds = {for (final s in replaced) s.id};
    final liveParents = {
      for (final s in series)
        if (s.isPrimary && parentRecordings.contains(s.id)) s.id,
    };
    final wasLive = liveParents.isNotEmpty || replaced.any((s) => s.isPrimary);
    // A live series this replace leaves alone is one the diver chose:
    // another source's, or a computer's with no source row. The primary's
    // fresh parse lands beneath it, or the dive would carry two live
    // profiles, as nothing below demotes a series this source does not own.
    final otherLive = series.any(
      (s) =>
          s.isPrimary &&
          !replacedIds.contains(s.id) &&
          !liveParents.contains(s.id),
    );
    final insertLive = (wasLive || (isPrimary && !otherLive)) && !liveEditKept;
    final samples = [
      for (final s in parsed.samples) _sampleFromParsed(s, timeOffset),
    ];
    // Replacement is not a new selection. In particular, a demoted
    // secondary recording can still be its source's most recent choice.
    final activation = await _profileSeries.latestActivation(diveId, {
      ...replacedIds,
      ...liveParents,
    });
    await _profileSeries.deleteByIds(replacedIds.toList());

    // History points at the actual samples. Keep the original intact so undo
    // can return to it. An identical parse is already present, and a changed
    // parse is a separate recording beneath the diver's selection.
    final matchingParents = insertLive ? liveParents : parentRecordings;
    if (await _profileSeries.anySeriesMatches(matchingParents, samples)) return;
    if (insertLive) await _profileSeries.demoteSeries(liveParents);
    await _profileSeries.insertSeries(
      // The same id another device re-parsing this source writes, so the
      // two fresh series merge into one (see RewriteRowIds).
      id: await RewriteRowIds(db).next(
        entityType: ProfileSeriesRepository.entityType,
        table: 'dive_profile_series',
        seed: '$diveId:$sourceId',
      ),
      diveId: diveId,
      computerId: computerId,
      sourceId: sourceId,
      isPrimary: insertLive,
      activatedAt: (activation == null && replacedIds.isEmpty) || liveEditKept
          ? const Value.absent()
          : Value(activation),
      // The computer's own reading, labelled in the history as the download
      // labels it, not as a series the diver created.
      revisionKind: 'computer_import',
      isEdit: false,
      samples: samples,
    );
  }

  /// Whether [sourceId] owns series [s]. A series that names a source is
  /// that source's whatever computer it carries: a computer delete strips
  /// the computer and leaves the source, so a series the relink did not give
  /// its computer back is still this source's, and a fresh parse beside it
  /// would leave the dive two series of one source (issue #4529). A series
  /// with no source belongs, on [computerId]'s strand, to the one source of
  /// that computer by [seriesSourceOwnerAmong], or to the dive's one source,
  /// the only author such a series can have (issue #4367).
  static bool _ownsSeries(
    ProfileSeriesIdentity s, {
    required String sourceId,
    required String? computerId,
    required List<({String id, String? computerId})> sources,
  }) {
    if (s.sourceId != null) return s.sourceId == sourceId;
    return s.computerId == computerId &&
        (seriesSourceOwnerAmong(
                  sourceId: null,
                  computerId: s.computerId,
                  sources: sources,
                ) ==
                sourceId ||
            sources.length == 1);
  }

  /// The manual edits that a re-parse of [sourceId] keeps, and whether one
  /// of them is live: those it owns and those with no source or computer at
  /// all. `clearSource` strips the source of an edit that outlives its row,
  /// a removed primary file import among them; nobody owns that edit, so it
  /// is never deleted, and a fresh parse inserted live beside it would leave
  /// the dive two live profiles, whichever source re-parses (issue #4529).
  /// A series marked as an edit counts, live or demoted (issue #4386). An
  /// unmarked live series counts too when
  /// [ProfileSeriesRepository.liveEditIdsOf] reads it as one by its shape
  /// (issue #3189): an edit of a source with a computer names that source
  /// and no computer, the shape a computer delete leaves on its recording
  /// too, and what tells them apart is the recording itself. Where the
  /// source has a series on its computer's strand, demoted beneath or, on a
  /// dive re-parsed before #3189, live beside, the one with no computer is
  /// the edit. Alone, it is the recording, orphaned. Where a computer
  /// delete took the recording's computer too,
  /// [ProfileSeriesRepository.liveTwinIdsOf] names what is kept: both when
  /// both are unmarked, so alike in every column, and the unmarked one alone
  /// when the recording is marked as a parse.
  ///
  /// One shape stays unreadable: an unmarked orphan live over a duplicate a
  /// re-parse already wrote beneath it is an edit over its generation in
  /// every column, so it is kept, the direction that loses nothing.
  static ({Set<String> ids, Set<String> parentRecordings, bool anyLive})
  _keptEdits(
    List<ProfileSeriesIdentity> series,
    List<ProfileSeriesRevision> revisions,
    String sourceId,
    String? computerId,
    List<({String id, String? computerId})> sources,
  ) {
    bool owns(ProfileSeriesIdentity s) => _ownsSeries(
      s,
      sourceId: sourceId,
      computerId: computerId,
      sources: sources,
    );
    final byShape = {
      ...ProfileSeriesRepository.liveEditIdsOf(series),
      ...ProfileSeriesRepository.liveTwinIdsOf(series),
    };
    final hasRecording =
        computerId != null &&
        series.any((s) => s.computerId == computerId && owns(s));
    bool besideRecording(ProfileSeriesIdentity s) =>
        hasRecording &&
        s.isPrimary &&
        s.isEdit == null &&
        s.computerId == null &&
        s.sourceId == sourceId;
    final historyEdits = {
      for (final revision in revisions)
        if (revision.isManualEdit) revision.seriesId,
    };
    final parents = {
      for (final revision in revisions) ?revision.parentSeriesId,
    };
    final parentRecordings = {
      for (final s in series)
        if (owns(s) &&
            parents.contains(s.id) &&
            s.isEdit != true &&
            !historyEdits.contains(s.id))
          s.id,
    };
    final edits = [
      for (final s in series)
        if ((s.isEdit == true ||
                (s.isEdit == null && historyEdits.contains(s.id)) ||
                parentRecordings.contains(s.id) ||
                byShape.contains(s.id) ||
                besideRecording(s)) &&
            ((s.computerId == null && s.sourceId == null) || owns(s)))
          s,
    ];
    return (
      ids: {for (final s in edits) s.id},
      parentRecordings: parentRecordings,
      anyLive: edits.any(
        (s) => s.isPrimary && !parentRecordings.contains(s.id),
      ),
    );
  }

  codec.ProfileSample _sampleFromParsed(
    pigeon.ProfileSample s,
    int timeOffset,
  ) => codec.ProfileSample(
    timestamp: s.timeSeconds + timeOffset,
    depth: s.depthMeters,
    temperature: s.temperatureCelsius,
    heartRate: s.heartRate,
    heading: s.heading,
    setpoint: s.setpoint,
    ppO2: s.ppo2,
    cns: s.cns,
    ndl: s.decoType == 0 ? s.decoTime : null,
    ceiling: decoStopCeiling(s.decoType, s.decoDepth),
    rbt: libdcRbtToSeconds(s.rbt),
    decoType: s.decoType,
    tts: s.tts,
    o2Sensor1: s.o2Sensor1,
    o2Sensor2: s.o2Sensor2,
    o2Sensor3: s.o2Sensor3,
    o2Sensor4: s.o2Sensor4,
    o2Sensor5: s.o2Sensor5,
    o2Sensor6: s.o2Sensor6,
    o2SensorMv1: s.o2SensorMv1,
    o2SensorMv2: s.o2SensorMv2,
    o2SensorMv3: s.o2SensorMv3,
    o2SensorMv4: s.o2SensorMv4,
    o2SensorMv5: s.o2SensorMv5,
    o2SensorMv6: s.o2SensorMv6,
    aveloBuoyancy: s.aveloBuoyancy,
    aveloGasRemaining: s.aveloGasRemaining,
    computerRmv: s.computerRmv,
    trim: s.trim,
  );

  /// Inserts [parsed]'s events and returns the ids it wrote, for the caller
  /// to stage once the parse's other writes are in.
  Future<List<String>> _insertEvents({
    required String diveId,
    required String? computerId,
    required String sourceId,
    required pigeon.ParsedDive parsed,
    required DateTime now,
  }) async {
    if (parsed.events.isEmpty) return const [];
    final nowMs = now.millisecondsSinceEpoch;
    // Minted before the batch, which takes no awaits: each event the same id
    // another device re-parsing this source writes (see RewriteRowIds). A
    // source with no computer has no scope tombstone, only one per replaced
    // row, so random ids would leave both devices' copies after a sync.
    final rowIds = RewriteRowIds(db);
    final seen = <String, int>{};
    final minted = <(pigeon.DiveEvent, String, String)>[];
    for (final e in parsed.events) {
      final eventType = _mapEventTypeString(
        e.type,
        flags: int.tryParse(e.data?['flags'] ?? ''),
      );
      if (eventType == null) continue;
      // Two events of one type at one moment are told apart by their place
      // among such events in the parse.
      final key = '${e.timeSeconds}:$eventType';
      final nth = seen[key] = (seen[key] ?? -1) + 1;
      minted.add((
        e,
        eventType,
        await rowIds.next(
          entityType: 'diveProfileEvents',
          table: 'dive_profile_events',
          seed: '$diveId:$sourceId:$key:$nth',
        ),
      ));
    }
    await db.batch((batch) {
      for (final (e, eventType, id) in minted) {
        batch.insert(
          db.diveProfileEvents,
          DiveProfileEventsCompanion(
            id: Value(id),
            diveId: Value(diveId),
            computerId: Value(computerId),
            timestamp: Value(e.timeSeconds),
            eventType: Value(eventType),
            severity: Value(_eventSeverity(eventType)),
            source: const Value('imported'), // native DC events are imports
            // Where the profile was at the event, as a download places it.
            depth: Value(
              eventDepthAtTime(
                parsed.samples,
                e.timeSeconds,
                time: (s) => s.timeSeconds,
                depth: (s) => s.depthMeters,
              ),
            ),
            value: Value(double.tryParse(e.data?['value'] ?? '')),
            createdAt: Value(nowMs),
          ),
        );
      }
    });
    return [for (final (_, _, id) in minted) id];
  }

  /// Re-inserts gas switches derived from per-sample gas-mix transitions.
  ///
  /// The gas-usage timeline is driven solely by the `gas_switches` table; the
  /// switches stamped with this source's computer were cleared by the
  /// single-source replace step above, so without this the dive would show the
  /// starting gas for its whole duration even when the diver switched mixes.
  /// Each switch maps its cylinder index (assigned by the shared resolver) to
  /// the freshly carried-over tank id. A switch whose (tank id, seconds) is in
  /// [held] is already on the dive and is skipped: for a source with no
  /// computer nothing was cleared, so [held] is what keeps a re-parse from
  /// doubling its switches. Returns the ids inserted.
  Future<List<String>> _insertGasSwitches({
    required String diveId,
    required String? computerId,
    required List<GasSwitchEvent> switches,
    required Map<int, String> tankIdsByIndex,
    required Set<(String, int)> held,
    required DateTime now,
  }) async {
    if (switches.isEmpty) return const [];

    final nowMs = now.millisecondsSinceEpoch;
    // Minted before the batch, which takes no awaits: each switch the same
    // id another device re-parsing this computer writes (see RewriteRowIds).
    final rowIds = RewriteRowIds(db);
    final minted = <(GasSwitchEvent, String, String)>[];
    for (final sw in switches) {
      final tankId = tankIdsByIndex[sw.toTankIndex];
      if (tankId == null) continue;
      if (held.contains((tankId, sw.timeSeconds))) continue;
      minted.add((
        sw,
        tankId,
        await rowIds.next(
          entityType: 'gasSwitches',
          table: 'gas_switches',
          seed: '$diveId:${computerId ?? ''}:$tankId:${sw.timeSeconds}',
        ),
      ));
    }
    final ids = <String>[];

    await db.batch((batch) {
      for (final (sw, tankId, id) in minted) {
        ids.add(id);
        batch.insert(
          db.gasSwitches,
          GasSwitchesCompanion(
            id: Value(id),
            diveId: Value(diveId),
            timestamp: Value(sw.timeSeconds),
            tankId: Value(tankId),
            depth: Value(sw.depth),
            computerId: Value(computerId),
            createdAt: Value(nowMs),
          ),
        );
      }
    });
    return ids;
  }

  /// The cylinders of [diveId] carrying a pressure series of this source
  /// (written by [sourceId], or, for a series from before sources were
  /// recorded, by [computerId]), each with the first pressure of its
  /// earliest series, or null when that series has no sample.
  Future<Map<String, double?>> _seriesStartsOf(
    String diveId, {
    required String sourceId,
    required String? computerId,
  }) async {
    final series = await _tankSeries.getSeriesForDive(diveId);
    final starts = <String, double?>{};
    for (final s in series) {
      final ours =
          s.sourceId == sourceId ||
          (s.sourceId == null && s.computerId == computerId);
      if (!ours || starts.containsKey(s.tankId)) continue;
      starts[s.tankId] = s.samples.isEmpty ? null : s.samples.first.pressure;
    }
    return starts;
  }

  /// The sidemount stand-in setting of the computer [computerId] (issue
  /// #5484), or null when it is off or the computer is unknown.
  Future<StandInSetting?> _standInSettingOf(String? computerId) async {
    if (computerId == null) return null;
    final row = await (db.select(
      db.diveComputers,
    )..where((t) => t.id.equals(computerId))).getSingleOrNull();
    if (row == null || !row.sidemountStandIn) return null;
    return (realSlot: row.standInRealSlot, leftSlot: row.standInLeftSlot);
  }

  /// Re-creates/updates dive_tanks from the parse's [resolvedTanks] and
  /// returns a map of tank index -> tank row id, used to attach tank pressure
  /// profiles, with each cylinder value the diver set by hand that the parse
  /// would have changed and that stayed: every one not in [replaceCylinders]
  /// (issue #5057).
  ///
  /// A parsed cylinder no stored row matches is added, as one this parse
  /// gained, unless it is one the diver removed (issue #5520, see
  /// [RemovedCylinders]). On a dive not yet checked against [sourceId],
  /// every such cylinder is taken for one the diver removed and recorded
  /// when every stored cylinder matched one of the parse's; until then the
  /// dive does not count as checked.
  ///
  /// [cylinderNumbers] numbers the dive's cylinders as they stood before
  /// this re-parse, as the review numbered them.
  ///
  /// [written] holds the cylinders this added, or changed a value on: a
  /// stored one the parse would leave as it is gets no write and no clock
  /// (issue #5529).
  Future<
    ({
      Map<int, String> tankIdsByIndex,
      Map<String, int> cylinderNumbers,
      List<CylinderHandSetChange> kept,
      Set<String> written,
    })
  >
  _carryOverTanks({
    required String diveId,
    required DiveDataSourcesData source,
    required bool keepsMacDive,
    required List<DownloadedTank> resolvedTanks,
    required pigeon.ParsedDive parsed,
    required List<GasSwitchEvent> switches,
    required Set<String> switchedTankIds,
    required Map<String, double?> seriesStarts,
    required Iterable<CylinderHandSetChange> replaceCylinders,
    required DateTime now,
  }) async {
    final DiveDataSourcesData(:computerId, id: sourceId) = source;
    final tankIdsByIndex = <int, String>{};
    final kept = <CylinderHandSetChange>[];
    final written = <String>{};
    // Get existing tanks
    final existingTanks = await _tanksInStoredOrder(diveId);
    final cylinderNumbers = cylinderNumbersOf(existingTanks);

    // Build a map of existing tanks by tankOrder
    final matcher = await _loadMatcher();
    // Then the computer's sidemount stand-in setting (issue #5484), so the
    // corrected gas and roles are this parse's own and never read as the
    // diver's edits.
    final diveMode = DiveMode.fromCode(mapLibdcDiveModeCode(parsed.diveMode));
    final computerTanks = resolvedTanks.map(DiveParser.tankDataFrom).toList();
    final registered = applyTransmitterRegistry(
      computerTanks,
      matcher,
      computerId: computerId,
      diveMode: diveMode,
    );
    final parsedTanks = applySidemountStandIn(
      registered,
      await _standInSettingOf(computerId),
      mode: diveMode,
      sampled: _sampledTankIndices(parsed),
    );
    // Each cylinder's role before the stand-in, which the default tank is
    // judged by, as the download fills it before the stand-in (#5484).
    final rolesBeforeStandIn = {for (final t in registered) t.index: t.role};

    // Which existing row takes each parsed tank index (see
    // [pairReparsedTanks]): a row's source index wins, with the pre-v200
    // fallback to its order, corrected by the series this source wrote and
    // then by start pressure where the order is ambiguous (issue #5151). The
    // first decoding of a log kept from a file pairs with the file's
    // cylinders instead (see [pairFileCylinders]).
    // The cylinders the diver removed stay removed (issue #5520), and the
    // one the diver added at a removed one's order stays theirs.
    final removedRecord = await RemovedCylinders.read(db, diveId);
    final (rows: matches, :omitted, :fileCylinders) = _pairCylinders(
      source: source,
      stored: existingTanks,
      parsedTanks: parsedTanks,
      parsed: parsed,
      record: removedRecord,
      seriesStarts: seriesStarts,
    );
    final matchedIds = {for (final row in matches.values) row.id};

    // The parse before the registry: whether a role came from the
    // transmitter's name is a fact about the computer's data, which a
    // registry match then overrides (issue #2595).
    final nameDerivedRoles = {
      for (final t in resolvedTanks)
        if (t.roleSource != null) t.index: t.role ?? TankRole.backGas.name,
    };

    // The role is the diver's once they set it, so a re-parse leaves it
    // alone, unless it is still the computer's guess from the transmitter's
    // name (issue #2595): then this parse, with the registry applied,
    // decides it. A row from before v254 whose role is the one this parse
    // read off the name is that same guess, whether or not the transmitter
    // has been registered since.
    //
    // An Avelo Hydrotank (issue #4657) the computer tagged replaces a stored
    // back gas, by the rule resync shares (see [upgradesToHydrotank]).
    //
    // A stored role that is only the importer's O2 guess for a gas this parse
    // corrects follows the corrected gas (issue #5057): an older import gave
    // a back-gas transmitter the deco gas, and its roles with it. A
    // tank the registry set up is left out: its stored role came from the
    // diver's registry, or from the configuration its dive fits, even when
    // it agrees with the O2 guess. A transmitter on configurations none of
    // which fits this dive (issue #5323) set nothing up, so it is not.
    //
    // The same holds for the role an older import guessed for an
    // open-circuit gas of a CCR dive (issue #5801): every such gas is now a
    // bailout, and a stored role either older importer gave that gas
    // follows it.
    final computerRoles = {for (final t in resolvedTanks) t.index: t.role};
    final registrySetUp = transmitterRegistryReach(
      computerTanks,
      matcher,
      computerId: computerId,
      diveMode: diveMode,
    ).setUp;
    final parsedByIndex = {
      for (final t in parsedTanks)
        if (!registrySetUp.contains(t.index)) t.index: t,
    };
    //
    // A role the sidemount stand-in setting wrote is the computer's too
    // (issue #5484): this parse sets it again while the setting is on and
    // takes it back when it is off, and over the importer's O2 guess it
    // gives both cylinders of the pair their sides.
    final standInByIndex = {
      for (final t in parsedTanks)
        if (t.roleSource == TankRoleSource.sidemountStandIn.name) t.index: t,
    };
    //
    // A role the diver set by hand (issue #5801) is never the computer's,
    // whichever rule would otherwise match it.
    bool roleIsComputers(DiveTank existing, int index) =>
        !roleSetByHand(existing) &&
        (TankRoleSource.fromName(existing.roleSource) ==
                TankRoleSource.transmitterName ||
            TankRoleSource.fromName(existing.roleSource) ==
                TankRoleSource.sidemountStandIn ||
            (standInByIndex[index] != null &&
                roleGuessedForStandIn(existing, standInByIndex[index]!)) ||
            (existing.roleSource == null &&
                existing.tankRole == nameDerivedRoles[index]) ||
            upgradesToHydrotank(
              storedRole: existing.tankRole,
              storedRoleSource: existing.roleSource,
              parsedRole: computerRoles[index],
            ) ||
            (parsedByIndex[index] != null &&
                (roleGuessedForCorrectedGas(existing, parsedByIndex[index]!) ||
                    roleGuessedBeforeCcrBailout(
                      existing,
                      parsedByIndex[index]!,
                      parsed,
                    ))));

    // With the diver's switch on, sort the stored rows of unused open-circuit
    // gases before the claim (issue #3668), judged against this parse rather
    // than the role overlay below, which would hide a role the diver changed.
    // A row the importer wrote, including an older importer's back-gas guess
    // or preset fill, is the computer's own cylinder again: it takes this
    // parse's role and can be claimed, so a bailout transmitter still gets
    // its gas before the row goes.
    final unusedRows =
        omitUnusedOcGases && parsedTanks.any((t) => t.unusedOcGas)
        ? sortUnusedOcGasRows(
            parsedTanks,
            matches,
            defaultPreset: await _loadCleanupTankPreset(),
            dive: parsed,
          )
        : (edited: const <int>{}, importers: const <int>{});

    // A cylinder a stored gas switch names was breathed, whatever this parse
    // says (issue #32): neither the claim nor the unused-gas cleanup may
    // take it, or the switch would cascade away with it.
    final switchNamed = {
      for (final tank in parsedTanks)
        if (matches[tank.index] case final row?
            when switchedTankIds.contains(row.id))
          tank.index,
    };

    // A cylinder with a value the diver set by hand: a marked value that
    // equals the parse reads as the importer's, so only the mark tells
    // (#5057). Neither the claim nor the unused-gas cleanup may take it, or
    // the cylinder and its mark would go together.
    final marked = {
      for (final tank in parsedTanks)
        if (matches[tank.index] case final row?
            when HandSetMarks.decode(row.handSetFields).isNotEmpty)
          tank.index,
    };

    // A bailout transmitter claims the computer's pressureless cylinder for
    // its gas (#3307). Stored roles the diver set count, so a transmitter the
    // diver made the bailout keeps the cylinder merged; a stored cylinder the
    // diver edited is never claimed.
    final claim = claimBailoutGasesInDive(
      tanks: [
        for (final tank in parsedTanks)
          switch (matches[tank.index]) {
            final existing?
                when !roleIsComputers(existing, tank.index) &&
                    !unusedRows.importers.contains(tank.index) =>
              tank.copyWith(role: existing.tankRole, clearRoleSource: true),
            _ => tank,
          },
      ],
      diveMode: mapLibdcDiveModeCode(parsed.diveMode),
      switches: switches,
      samples: [
        for (final s in parsed.samples)
          (
            timeSeconds: s.timeSeconds,
            pressureBar: s.pressureBar,
            tankIndex: s.tankIndex,
            tankPressuresBar: s.tankPressuresBar,
          ),
      ],
      depths: [
        for (final s in parsed.samples)
          (t: s.timeSeconds, depth: s.depthMeters),
      ],
      keep: {
        for (final tank in parsedTanks)
          if (matches[tank.index] case final row?)
            // A regulator, trip cylinder or passport link is the diver's
            // too, whether or not the unused-gas switch below looks at it.
            if ((_isDiverEdited(row, tank, dive: parsed) ||
                    _carriesDiverOnlyData(row)) &&
                !unusedRows.importers.contains(tank.index))
              tank.index,
        // The wider unused-gas test: a hand-entered pressure, regulator, trip
        // cylinder or passport on such a row would go with a claim.
        ...unusedRows.edited,
        ...switchNamed,
        ...marked,
      },
    );

    // Then the cylinders of unused open-circuit gases go, after the claim has
    // seen them, except one whose own row the diver edited, or set a value
    // on by hand. A row the diver added in the editor reaches a dropped index
    // only through the order fallback and is left alone below.
    final unused = omitUnusedOcGases
        ? dropUnusedOcGases(
            claim.tanks,
            keep: {...unusedRows.edited, ...switchNamed, ...marked},
          )
        : (tanks: claim.tanks, dropped: const <int>{});

    // The pressures of a cylinder whose summary has none, which the pass
    // after this one writes.
    final sampleReadings = keepsMacDive
        ? _backfilledEndpoints(parsed)
        : const <int, ({double? start, double? end})>{};

    final accounted = removedRecord.isReconciled(sourceId);
    final newlyRemoved = <RemovedCylinder>[];
    final allStoredMatched = existingTanks.every(
      (row) => matchedIds.contains(row.id),
    );

    // A cylinder this parse adds is filled from the diver's default tank, as
    // a download fills one; a stored cylinder's size is the diver's or the
    // earlier download's, and stays.
    final defaultPreset = await _loadDefaultTankPreset();

    // A cylinder this parse adds sits at its index, unless a stored row
    // already holds that order: one the diver added in the editor, one the
    // parse paired that the diver moved there, or one the pre-v200 rule
    // below keeps. Then it goes after every stored row and parsed index, as
    // a Replace Source download appends one, so no two cylinders share a
    // number. A row merged away below frees its order too late to matter:
    // the cylinder is appended instead, still under a number of its own.
    var lastOrder = [
      for (final row in existingTanks) row.tankOrder,
      for (final tank in parsedTanks) tank.index,
    ].fold(-1, math.max);
    final storedOrders = {for (final row in existingTanks) row.tankOrder};
    int orderFor(int index) =>
        storedOrders.contains(index) ? ++lastOrder : index;

    // Claimed cylinders are gone from [claim.tanks]; a role overlaid above
    // is only on rows whose role this loop leaves alone.
    final newTankOrders = <int>{};
    for (final tank in unused.tanks) {
      newTankOrders.add(tank.index);
      final existing = matches[tank.index];
      if (existing != null) {
        tankIdsByIndex[tank.index] = existing.id;
        final parsedRole = tank.role ?? TankRole.backGas.name;
        final isComputers = roleIsComputers(existing, tank.index);
        // Update existing tank: overwrite computer fields, preserve user fields
        final computerValues = keepsMacDive
            ? withMacDiveCylinder(
                _computerCylinderValues(tank),
                existing,
                readings: sampleReadings[tank.index],
              )
            : _computerCylinderValues(tank);
        final guarded = keepCylinderHandSetFields(
          computerValues.copyWith(
            workingPressure: const Value.absent(),
            // The transmitter serial is computer-owned and written
            // unconditionally, so a re-parse is how a tank downloaded
            // before the serial was stored gains it (and a parse that stops
            // reporting one clears the stale value).
            transmitterSerial: Value(tank.transmitterSerial),
            // A legacy row gains its explicit source index here; a row that
            // already has one keeps it.
            sourceTankIndex: existing.sourceTankIndex == null
                ? Value(tank.index)
                : const Value.absent(),
            tankRole: isComputers ? Value(parsedRole) : const Value.absent(),
            roleSource: isComputers
                ? Value(tank.roleSource)
                : const Value.absent(),
            // tankName, presetName, equipmentId, tankMaterial and a role
            // the diver set are user-authored -- NOT touched, so the rest
            // of the registry is not applied to an existing row either.
          ),
          existing,
          cylinderNumber: cylinderNumbers[existing.id]!,
          replace: replaceCylinders,
        );
        kept.addAll(guarded.kept);
        // A row the diver made a hose stores no cylinder data, whatever
        // size or pressures the computer reports for it (issue #5753).
        final values = withHoseRowRule(
          guarded.companion,
          storedRole: existing.tankRole,
        );
        if (changedColumns(values, existing).isEmpty) continue;
        written.add(existing.id);
        await (db.update(
          db.diveTanks,
        )..where((t) => t.id.equals(existing.id))).write(
          values.copyWith(
            // A fresh clock, so a peer's newer copy cannot take the cleared
            // serial back, nor this write's values (#2644).
            hlc: Value(await _sync.issueRowClock()),
          ),
        );
      } else if (!fileCylinders &&
          removedRecord.removed.any(
            (c) => c.isParsedTank(computerId: computerId, index: tank.index),
          )) {
        // The diver removed this cylinder: it is not added back.
        continue;
      } else if (omitted.contains(tank.index) ||
          (!fileCylinders &&
              !accounted &&
              existingTanks.isNotEmpty &&
              allStoredMatched)) {
        // Nothing records what the diver removed before the record arrived,
        // so the gap is the only sign: take it for a removal, and keep it.
        // A stored cylinder the parse did not match may be this one read at
        // a new index, so then it is added, as before. One left out of a
        // file's cylinders is recorded too, so a later re-parse, which
        // pairs by index, does not add it.
        newlyRemoved.add(
          RemovedCylinder(
            tankOrder: tank.index,
            sourceTankIndex: tank.index,
            computerId: computerId,
            transmitterSerial: tank.transmitterSerial,
            startPressure: tank.startPressure,
            o2Percent: tank.o2Percent,
            hePercent: tank.hePercent,
          ),
        );
        continue;
      } else {
        // New tank: insert with defaults, registry and default tank applied.
        final added = defaultPreset == null
            ? tank
            : applyDefaultPresetToTank(
                tank,
                defaultPreset,
                role: tank.roleSource == TankRoleSource.sidemountStandIn.name
                    ? rolesBeforeStandIn[tank.index]
                    : tank.role,
              );
        // The same id another device re-parsing this source gives the
        // cylinder, so the two merge into one (see RewriteRowIds).
        final newTankId = await RewriteRowIds(db).next(
          entityType: 'diveTanks',
          table: 'dive_tanks',
          seed: '$diveId:$sourceId:${added.index}',
        );
        tankIdsByIndex[added.index] = newTankId;
        written.add(newTankId);
        await db
            .into(db.diveTanks)
            .insert(
              DiveTanksCompanion(
                id: Value(newTankId),
                diveId: Value(diveId),
                computerId: Value(computerId),
                volume: Value(added.volumeLiters),
                workingPressure: Value.absentIfNull(added.workingPressure),
                tankMaterial: Value.absentIfNull(added.material),
                presetName: Value.absentIfNull(added.presetName),
                equipmentId: Value.absentIfNull(added.equipmentId),
                tankName: Value.absentIfNull(added.tankName),
                startPressure: Value(added.startPressure),
                endPressure: Value(added.endPressure),
                o2Percent: Value(added.o2Percent),
                hePercent: Value(added.hePercent),
                tankOrder: Value(orderFor(added.index)),
                tankRole: Value(added.role ?? 'backGas'),
                roleSource: Value(added.roleSource),
                transmitterSerial: Value(added.transmitterSerial),
                sourceTankIndex: Value(added.index),
              ),
            );
      }
    }

    // Delete the computer's tanks that exist in DB but were neither matched
    // nor kept by order (the pre-v200 rule). A row with no source index that
    // the parse did not match is the diver's own cylinder, or a pre-v200 row
    // the parse never matched, which cannot be told apart: both are kept
    // (issue #32), so a re-parse never takes a cylinder the diver added.
    // A stored cylinder a transmitter claimed is merged into it, so it goes
    // even though this parse matched it. A row the parse did not match keeps
    // the pre-v200 rule: its order still counts as taken.
    newTankOrders.addAll(claim.remappedIndices.keys);
    // A row sitting at a dropped gas's order is never caught by the pre-v200
    // rule below; the gas's own rows are deleted here instead, since they
    // were matched and the loop below skips matched rows.
    newTankOrders.addAll(unused.dropped);
    for (final index in unused.dropped) {
      final row = matches[index];
      if (row == null || row.sourceTankIndex != index) continue;
      await (db.delete(db.diveTanks)..where((t) => t.id.equals(row.id))).go();
      await _sync.logDeletion(entityType: 'diveTanks', recordId: row.id);
    }
    final claimedIds = {
      for (final index in claim.remappedIndices.keys)
        if (matches[index] != null) matches[index]!.id,
    };
    for (final existing in existingTanks) {
      final claimed = claimedIds.contains(existing.id);
      if (matchedIds.contains(existing.id) && !claimed) continue;
      if (!matchedIds.contains(existing.id) &&
          existing.sourceTankIndex == null) {
        continue;
      }
      // A cylinder a stored switch names was breathed: the switch would
      // cascade away with the row (issue #32).
      if (switchedTankIds.contains(existing.id)) continue;
      // One the diver set values on by hand is theirs as much as the
      // computer's: a parse that no longer reads it does not take it. A
      // transmitter's claim is a positive match, so a claimed one merges.
      if (!claimed && HandSetMarks.decode(existing.handSetFields).isNotEmpty) {
        continue;
      }
      // Nor one carrying something only the diver adds: deleting it would
      // take the gear link, the name and the pressure history with it, and
      // the same bytes may never read that cylinder again.
      if (!claimed && _carriesDiverOnlyData(existing)) continue;
      if (claimed || !newTankOrders.contains(existing.tankOrder)) {
        await (db.delete(
          db.diveTanks,
        )..where((t) => t.id.equals(existing.id))).go();
        await _sync.logDeletion(entityType: 'diveTanks', recordId: existing.id);
      }
    }

    // Switches to a claimed cylinder land on the transmitter that claimed it.
    for (final entry in claim.remappedIndices.entries) {
      final claimerId = tankIdsByIndex[entry.value];
      if (claimerId != null) tankIdsByIndex[entry.key] = claimerId;
    }

    // A stored cylinder the parse did not match leaves the dive unsettled:
    // it may be one the parse reads at a new index.
    if ((!accounted && allStoredMatched) || newlyRemoved.isNotEmpty) {
      await removedRecord
          .reconciledFor(sourceId)
          .withRemoved(newlyRemoved)
          .write(db, _sync, diveId: diveId, now: now.millisecondsSinceEpoch);
    }

    return (
      tankIdsByIndex: tankIdsByIndex,
      cylinderNumbers: cylinderNumbers,
      kept: List<CylinderHandSetChange>.unmodifiable(kept),
      written: Set<String>.unmodifiable(written),
    );
  }

  /// A stored cylinder carrying something neither a download nor the
  /// transmitter registry writes: a regulator, a trip cylinder or a passport,
  /// or a name or gear link on a row with no transmitter serial, since the
  /// registry names and links a cylinder only through its serial. A preset's
  /// size and label are left out: an earlier download filled them from the
  /// diver's default tank.
  static bool _carriesDiverOnlyData(DiveTank row) {
    final extraRegulators = row.extraRegulatorIds?.trim();
    return row.regulatorEquipmentId != null ||
        (extraRegulators != null &&
            extraRegulators.isNotEmpty &&
            extraRegulators != '[]') ||
        row.tripCylinderId != null ||
        row.passportId != null ||
        (row.transmitterSerial == null &&
            (row.tankName != null || row.equipmentId != null));
  }

  /// A stored cylinder that carries something only the diver adds, or a mix
  /// or role that differs from what this parse reads for it (the diver
  /// corrected the analysis or the role). A role an older import guessed for
  /// an open-circuit gas of the CCR [dive] is no correction (issue #5801):
  /// this parse makes that gas a bailout.
  static bool _isDiverEdited(
    DiveTank row,
    TankData parsed, {
    required pigeon.ParsedDive dive,
  }) =>
      (row.volume ?? 0) > 0 ||
      row.tankName != null ||
      row.equipmentId != null ||
      row.presetName != null ||
      (row.o2Percent - parsed.o2Percent).abs() > 0.5 ||
      (row.hePercent - parsed.hePercent).abs() > 0.5 ||
      (row.tankRole != (parsed.role ?? TankRole.backGas.name) &&
          !roleGuessedBeforeCcrBailout(row, parsed, dive));

  /// Re-inserts per-tank pressure time-series from parsed samples, and backfills
  /// each tank's start/end pressure from the profile when the parsed tank
  /// summary lacks explicit values (air-integrated transmitters store pressure
  /// in the sample stream, not the tank header). Mirrors the download path so
  /// re-parsing does not drop tank pressure. The series of every cylinder in
  /// [tankIdsByIndex] were already cleared after the carry-over above.
  ///
  /// Returns each start or end pressure the diver set by hand that the
  /// backfill would have changed, and kept: every one not in
  /// [replaceCylinders]; and the cylinders whose pressure it changed, the
  /// only ones it stamps (issue #5529).
  Future<({List<CylinderHandSetChange> kept, Set<String> written})>
  _replaceTankPressureProfiles({
    required String diveId,
    required String? computerId,
    required String sourceId,
    required pigeon.ParsedDive parsed,
    required Map<int, String> tankIdsByIndex,
    required Map<String, int> cylinderNumbers,
    Iterable<CylinderHandSetChange> replaceCylinders = const [],
  }) async {
    const none = (kept: <CylinderHandSetChange>[], written: <String>{});
    if (tankIdsByIndex.isEmpty) return none;

    // Group sample pressures by tank index. A sample can carry a reading per
    // air-integrated transmitter (issue #1223), so this walks tankPressuresBar
    // rather than the single pressureBar/tankIndex pair.
    final pressuresByTank = groupPressuresByTank([
      for (final s in parsed.samples)
        (
          timeSeconds: s.timeSeconds,
          pressureBar: s.pressureBar,
          tankIndex: s.tankIndex,
          tankPressuresBar: s.tankPressuresBar,
        ),
    ]);
    if (pressuresByTank.isEmpty) return none;

    // Insert the pressure time-series for each known tank.
    for (final entry in pressuresByTank.entries) {
      final tankId = tankIdsByIndex[entry.key];
      if (tankId == null || entry.value.isEmpty) continue;
      await _tankSeries.insertSeries(
        // The same id another device re-parsing this source writes, so the
        // two fresh series merge into one (see RewriteRowIds).
        id: await RewriteRowIds(db).next(
          entityType: TankPressureSeriesRepository.entityType,
          table: 'tank_pressure_series',
          seed: '$diveId:$sourceId:$tankId',
        ),
        diveId: diveId,
        tankId: tankId,
        computerId: computerId,
        sourceId: sourceId,
        samples: [
          for (final point in entry.value)
            TankPressureSample(
              timestamp: point.timestamp,
              pressure: point.pressure,
            ),
        ],
      );
    }

    // Backfill start/end pressure from the profile when the parsed tank summary
    // didn't provide explicit values. A value the diver set by hand stays,
    // as the carry-over keeps it (issue #5057), unless the diver chose the
    // reading the preview showed.
    final kept = <CylinderHandSetChange>[];
    final written = <String>{};
    for (final MapEntry(key: index, value: endpoints) in _backfilledEndpoints(
      parsed,
    ).entries) {
      final tankId = tankIdsByIndex[index];
      if (tankId == null) continue;
      final row = await (db.select(
        db.diveTanks,
      )..where((t) => t.id.equals(tankId))).getSingle();
      final guarded = keepCylinderHandSetFields(
        DiveTanksCompanion(
          startPressure: Value.absentIfNull(endpoints.start),
          endPressure: Value.absentIfNull(endpoints.end),
        ),
        row,
        // A cylinder this parse added has no number yet, and no mark either.
        cylinderNumber: cylinderNumbers[row.id] ?? row.tankOrder + 1,
        // A pressure the preview read from the samples is replaced here, the
        // pass that writes it; the carry-over left it as stored.
        replace: replaceCylinders,
      );
      kept.addAll(guarded.kept);
      // No pressures on a hose row (issue #5753).
      final write = withHoseRowRule(
        guarded.companion,
        storedRole: row.tankRole,
      );
      if (changedColumns(write, row).isEmpty) continue;
      written.add(tankId);
      await (db.update(db.diveTanks)..where((t) => t.id.equals(tankId))).write(
        write.copyWith(hlc: Value(await _sync.issueRowClock())),
      );
    }
    return (
      kept: List<CylinderHandSetChange>.unmodifiable(kept),
      written: Set<String>.unmodifiable(written),
    );
  }

  // ==========================================================================
  // Static helpers
  // ==========================================================================

  /// Calculate bottom time from profile samples.
  ///
  /// Delegates to [BottomTimeCalculator], mirroring
  /// DiveComputerRepository._calculateBottomTimeFromPoints: bottom time
  /// runs from surface departure to the start of the final ascent, so
  /// multilevel dives count their shallower segments, and never exceeds
  /// [totalDurationSeconds], the computer's own reported runtime. Returns
  /// null if insufficient data.
  static int? _calculateBottomTimeFromSamples(
    List<pigeon.ProfileSample> samples, {
    required int totalDurationSeconds,
  }) {
    return BottomTimeCalculator.secondsFromSamples([
      for (final s in samples) (timestamp: s.timeSeconds, depth: s.depthMeters),
    ], totalDurationSeconds: totalDurationSeconds);
  }

  /// The average depth [parsed] gives, as the download stores it: the
  /// reported value, or the time-weighted mean of the samples when the
  /// parser reports none. libdivecomputer zero-fills the field, and most of
  /// its parsers (Shearwater, Suunto D9, Uwatec, Mares among them) never set
  /// it, so writing the raw field would blank a downloaded average depth.
  static double? _avgDepth(pigeon.ParsedDive parsed) =>
      parsed.avgDepthMeters != 0.0
      ? parsed.avgDepthMeters
      : timeWeightedMean(
          parsed.samples,
          time: (s) => s.timeSeconds,
          value: (s) => s.depthMeters,
        );

  /// [value] as the deco setting to write, when [parsed] reports any of the
  /// set (gradient factors, algorithm, conservatism); otherwise absent.
  ///
  /// They go as one set, as the download writes them, so a dive never holds
  /// one computer's factors beside another's algorithm. A parse of the same
  /// bytes reporting none of them cannot mean the computer ran without a
  /// configuration: the stored ones came from a planned-dive fill, which
  /// keeps the plan's where the computer reports none, or from an earlier
  /// parser, and blanking them would lose the plan's for good.
  static Value<T?> _decoSetting<T>(pigeon.ParsedDive parsed, T? value) =>
      parsed.gfLow != null ||
          parsed.gfHigh != null ||
          parsed.decoAlgorithm != null ||
          parsed.decoConservatism != null
      ? Value(value)
      : const Value.absent();

  /// Minimum water temperature for this parse, in Celsius.
  ///
  /// Some computers (Shearwater among them) report no top-level minimum and
  /// carry temperature only in the per-sample stream, so the download path
  /// derives the minimum from the samples when the header value is missing
  /// (`parsed_dive_mapper.dart`, and the profile import in
  /// `dive_computer_repository_impl.dart`). Re-parse mirrors that path; taking
  /// `minTemperatureCelsius` at face value here blanked the water temp of any
  /// already-downloaded dive from such a computer.
  static double? _minWaterTemp(pigeon.ParsedDive parsed) {
    final headerTemp = parsed.minTemperatureCelsius;
    if (headerTemp != null) return headerTemp;
    double? minTemp;
    for (final s in parsed.samples) {
      final t = s.temperatureCelsius;
      if (t == null) continue;
      if (minTemp == null || t < minTemp) minTemp = t;
    }
    return minTemp;
  }

  /// Extract maximum CNS percentage from profile samples.
  static double? _extractMaxCns(List<pigeon.ProfileSample> samples) {
    double? maxCns;
    for (final s in samples) {
      if (s.cns != null) {
        maxCns = maxCns == null ? s.cns! : (s.cns! > maxCns ? s.cns! : maxCns);
      }
    }
    return maxCns;
  }

  /// Map libdivecomputer event type strings to ProfileEventType enum names.
  static String? _mapEventTypeString(String type, {int? flags}) {
    switch (type) {
      case 'safetystop':
      case 'safetystop_voluntary':
      case 'safetystop_mandatory':
        return 'safetyStopStart';
      case 'deco':
      case 'deepstop':
        // libdivecomputer reports the two ends of a stop as one event type
        // with SAMPLE_FLAGS_BEGIN (1) or SAMPLE_FLAGS_END (2); an event with
        // neither is a bare marker and reads as the start. Mirrors the
        // download path in dive_computer_repository_impl.dart.
        return flags == kLibdcSampleFlagsEnd ? 'decoStopEnd' : 'decoStopStart';
      case 'violation':
        return 'decoViolation';
      case 'gaschange':
      case 'gaschange2':
        return 'gasSwitch';
      case 'bookmark':
        return 'bookmark';
      case 'ascent':
        return 'ascentRateWarning';
      case 'ceiling':
      case 'ceiling_safetystop':
        return 'decoViolation';
      case 'PO2':
        return 'ppO2High';
      case 'rbt':
      case 'airtime':
        // Remaining bottom time (Uwatec) and air time (Suunto) alarms both
        // mean the gas supply is running short at the current rate.
        return 'lowGas';
      default:
        return null;
    }
  }

  /// Determine severity for a mapped event type.
  static String _eventSeverity(String eventType) {
    switch (eventType) {
      case 'decoViolation':
      case 'ppO2High':
        return 'alert';
      case 'ascentRateWarning':
      case 'lowGas':
        return 'warning';
      default:
        return 'info';
    }
  }
}
