import 'dart:typed_data';

import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_repair/repair_debt.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/starter_cylinder_store.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/dive_log/domain/entities/computer_tissue_snapshot.dart';
import 'package:submersion/features/dive_computer/domain/entities/downloaded_dive.dart';
import 'package:submersion/features/dive_computer/data/services/bailout_gas_claim.dart';
import 'package:submersion/features/dive_computer/data/services/dive_parser.dart';
import 'package:submersion/features/dive_computer/data/services/downloaded_tank_defaults.dart';
import 'package:submersion/features/dive_computer/domain/services/profile_overlap_match.dart';
import 'package:submersion/features/dive_computer/data/services/transmitter_registry_matcher.dart';
import 'package:submersion/features/dive_computer/data/services/unused_oc_gas_cleanup.dart';
import 'package:submersion/features/dive_computer/data/services/sidemount_stand_in_tanks.dart';
import 'package:submersion/features/dive_log/domain/services/sidemount_stand_in.dart';
import 'package:submersion/features/dive_log/domain/services/transmitter_serial.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';
import 'package:submersion/features/transmitters/data/services/transmitter_auto_registrar.dart';

/// Mode for importing dives.
enum ImportMode {
  /// Only import dives that don't match existing dives
  newOnly,

  /// Import all dives, skipping exact duplicates
  all,

  /// Replace existing dive's source data with the downloaded version
  replaceSource,
}

/// How to resolve conflicts when a duplicate is detected.
enum ConflictResolution {
  /// Skip the downloaded dive, keep the existing one
  skip,

  /// Replace the existing dive's source data with the downloaded version
  replaceSource,

  /// Import as a new dive (creates duplicate)
  importAsNew,

  /// Ask the user for each conflict
  askUser,

  /// Merge as additional computer data on the matched dive
  consolidate,
}

/// Confidence level for duplicate detection.
enum DuplicateConfidence {
  /// Exact match (same fingerprint or very close match)
  exact,

  /// Very likely the same dive (time and depth match closely)
  likely,

  /// Possibly the same dive (time matches but depth differs)
  possible,

  /// No match found
  none,
}

/// Result of duplicate detection for a single dive.
class DuplicateResult {
  /// ID of the matching dive (null if no match)
  final String? matchingDiveId;

  /// Confidence level of the match
  final DuplicateConfidence confidence;

  /// Score from 0.0 to 1.0 indicating match quality
  final double score;

  /// Time difference in seconds (if matched)
  final int? timeDifferenceSeconds;

  /// Depth difference in meters (if matched)
  final double? depthDifferenceMeters;

  /// True when [matchingDiveId] is confidently the SAME data the diver
  /// already has, rather than fuzzy time/depth/duration matching: either an
  /// exact hit against one of the matched dive's EXISTING
  /// `dive_data_sources` keys (fingerprint or source UUID), or a contained-
  /// segment match (see [DiveImportService._detectContainedSegment]) —
  /// timestamp containment plus depth-curve agreement showing the download
  /// is a native re-recording of part of a dive already stored.
  ///
  /// Set by [DiveImportService.detectDuplicate]'s fingerprint and
  /// contained-segment passes. Propagated through
  /// `DiveMatchResult.matchedExistingSource` so the import wizard can
  /// default such matches to skip instead of consolidate — the downloaded
  /// dive is a re-download of data the matched dive already has, and
  /// "Combiner" would just refuse a same-computer pair anyway.
  final bool matchedExistingSource;

  const DuplicateResult({
    this.matchingDiveId,
    required this.confidence,
    required this.score,
    this.timeDifferenceSeconds,
    this.depthDifferenceMeters,
    this.matchedExistingSource = false,
  });

  /// No duplicate found
  factory DuplicateResult.noMatch() =>
      const DuplicateResult(confidence: DuplicateConfidence.none, score: 0.0);

  /// Whether a duplicate was found
  bool get isDuplicate => matchingDiveId != null;

  /// Whether this is a high-confidence match
  bool get isHighConfidence =>
      confidence == DuplicateConfidence.exact ||
      confidence == DuplicateConfidence.likely;
}

/// A conflict between a downloaded dive and an existing dive.
class ImportConflict {
  /// The downloaded dive
  final DownloadedDive downloaded;

  /// ID of the existing dive that matches
  final String existingDiveId;

  /// Duplicate detection result
  final DuplicateResult duplicateResult;

  /// User's resolution choice (null if not yet resolved)
  ConflictResolution? resolution;

  ImportConflict({
    required this.downloaded,
    required this.existingDiveId,
    required this.duplicateResult,
    this.resolution,
  });
}

/// A skipped duplicate that can be offered to the user for consolidation.
///
/// Collected during import when a dive is skipped as a duplicate, so the
/// caller can present a post-download review step.
class DuplicateCandidate {
  /// The downloaded dive that was skipped
  final DownloadedDive dive;

  /// ID of the existing dive that matched
  final String matchedDiveId;

  /// Match quality score from 0.0 to 1.0
  final double matchScore;

  /// Confidence level of the match
  final DuplicateConfidence confidence;

  const DuplicateCandidate({
    required this.dive,
    required this.matchedDiveId,
    required this.matchScore,
    required this.confidence,
  });
}

/// Result of an import operation.
class ImportResult {
  /// Number of dives successfully imported
  final int imported;

  /// Number of dives skipped (duplicates)
  final int skipped;

  /// Number of existing dives updated/replaced
  final int updated;

  /// Conflicts that require user resolution
  final List<ImportConflict> conflicts;

  /// IDs of the dives that were imported
  final List<String> importedDiveIds;

  /// The actual dive objects that were successfully imported
  final List<DownloadedDive> importedDives;

  /// Dives that were skipped as duplicates but could be consolidated.
  ///
  /// These are populated when [ConflictResolution.skip] is used, giving the
  /// caller an opportunity to offer a post-download consolidation review.
  final List<DuplicateCandidate> duplicateCandidates;

  /// Error message if import failed
  final String? errorMessage;

  /// Normalized transmitter serials on the imported tanks that matched no
  /// registry entry, distinct and sorted, so the wizard can point the diver
  /// at the registry (issue #1365).
  final List<String> unmatchedTransmitterSerials;

  const ImportResult({
    required this.imported,
    required this.skipped,
    required this.updated,
    required this.conflicts,
    required this.importedDiveIds,
    this.importedDives = const [],
    this.duplicateCandidates = const [],
    this.errorMessage,
    this.unmatchedTransmitterSerials = const [],
  });

  /// Create a successful result
  factory ImportResult.success({
    required int imported,
    required int skipped,
    required int updated,
    required List<String> importedDiveIds,
    required List<DownloadedDive> importedDives,
    List<ImportConflict> conflicts = const [],
    List<DuplicateCandidate> duplicateCandidates = const [],
    List<String> unmatchedTransmitterSerials = const [],
  }) => ImportResult(
    imported: imported,
    skipped: skipped,
    updated: updated,
    conflicts: conflicts,
    importedDiveIds: importedDiveIds,
    importedDives: importedDives,
    duplicateCandidates: duplicateCandidates,
    unmatchedTransmitterSerials: unmatchedTransmitterSerials,
  );

  /// Create a failed result
  factory ImportResult.failure(String error) => ImportResult(
    imported: 0,
    skipped: 0,
    updated: 0,
    conflicts: [],
    importedDiveIds: [],
    importedDives: [],
    duplicateCandidates: [],
    errorMessage: error,
  );

  /// Whether the import was successful
  bool get isSuccess => errorMessage == null;

  /// Whether there are unresolved conflicts
  bool get hasUnresolvedConflicts => conflicts.any((c) => c.resolution == null);

  /// Total dives processed
  int get totalProcessed => imported + skipped + updated;
}

/// Supplies the default tank preset to fill downloaded cylinders with for the
/// diver a dive is imported for (null for the active diver), or null when
/// that diver has not opted in (or the preset no longer exists).
typedef DefaultTankPresetLoader =
    Future<TankPresetEntity?> Function(String? diverId);

/// Fixes the stored cylinders of the dive [diveId] with the computer
/// [computerId]'s sidemount stand-in [setting] (issue #5484), after a
/// download onto a dive already in the log has linked their switches.
typedef StandInStoredFix =
    Future<void> Function(
      String computerId,
      String diveId,
      StandInSetting setting,
    );

/// Loads the transmitter registry of the diver a dive is imported for (null
/// for the active diver), at import time so an entry saved a moment ago
/// applies to the next download (issue #2050).
typedef ImportTransmitterMatcherLoader =
    Future<TransmitterMatcher> Function(String? diverId);

/// Whether the diver a dive is imported for (null for the active diver) has
/// asked rebreather downloads to leave out unused open-circuit gases (issue
/// #3668), read at import time so a switch flipped a moment ago applies.
typedef OmitUnusedOcGasesLoader = Future<bool> Function(String? diverId);

/// Whether the diver a dive is imported for (null for the active diver)
/// reads cylinder end pressures at surfacing (the "Tank pressure at
/// surfacing" setting, issue #5000), read at import time so a switch flipped
/// a moment ago applies.
typedef TrimTankPressureAtSurfacingLoader =
    Future<bool> Function(String? diverId);

/// The id of the trip whose dates cover a dive starting at [diveStart], among
/// the trips the diver it is imported for (null or empty for the active
/// diver) can see, or null when none does (issue #3022). Read per dive at
/// import time, so a trip planned a moment ago takes the next download.
typedef ImportTripResolver =
    Future<String?> Function(DateTime diveStart, String? diverId);

/// Service for importing downloaded dives into the app's database.
class DiveImportService {
  final DiveComputerRepository _repository;
  final DiveRepository? _diveRepository;
  final DiveParser _parser;
  final DefaultTankPresetLoader? _defaultTankPresetForImports;
  final ImportTransmitterMatcherLoader? _transmitterMatcherForImports;
  final OmitUnusedOcGasesLoader? _omitUnusedOcGasesForImports;
  final TrimTankPressureAtSurfacingLoader? _trimAtSurfacingForImports;
  final ImportTripResolver? _tripForImports;
  final StandInStoredFix? _standInStoredFix;
  final Set<String> _unmatchedSerials = {};
  final Set<DownloadedDive> _noConfigurationFits = Set.identity();
  static final _log = LoggerService.forClass(DiveImportService);

  DiveImportService({
    required DiveComputerRepository repository,
    DiveRepository? diveRepository,
    DiveParser? parser,
    DefaultTankPresetLoader? defaultTankPresetForImports,
    ImportTransmitterMatcherLoader? transmitterMatcherForImports,
    OmitUnusedOcGasesLoader? omitUnusedOcGasesForImports,
    TrimTankPressureAtSurfacingLoader? trimTankPressureAtSurfacingForImports,
    ImportTripResolver? tripForImports,
    StandInStoredFix? standInStoredFix,
  }) : _repository = repository,
       _diveRepository = diveRepository,
       _parser = parser ?? const DiveParser(),
       _defaultTankPresetForImports = defaultTankPresetForImports,
       _transmitterMatcherForImports = transmitterMatcherForImports,
       _omitUnusedOcGasesForImports = omitUnusedOcGasesForImports,
       _trimAtSurfacingForImports = trimTankPressureAtSurfacingForImports,
       _tripForImports = tripForImports,
       _standInStoredFix = standInStoredFix;

  /// Serials seen on tanks imported through this service that matched no
  /// registry entry. Accumulated across the per-dive entry points so the
  /// wizard can report them once at the end of a run; [importDives] and the
  /// wizard adapter call [resetUnmatchedTransmitterSerials] first, since the
  /// service is a long-lived provider and a stale serial from an earlier
  /// session must not surface in a later notice.
  List<String> get unmatchedTransmitterSerials =>
      _unmatchedSerials.toList()..sort();

  /// How many of [dives], imported through this service since the last
  /// reset, carry transmitters placed on cylinder configurations none of
  /// which fits the dive, or more than one (issue #5323): nothing set their
  /// cylinders up, so the wizard asks the diver to pick one.
  int countFittingNoConfiguration(Iterable<DownloadedDive> dives) =>
      dives.where(_noConfigurationFits.contains).length;

  /// Checks [dive], written by a path that skips this service's own
  /// registry step (a planned dive's fill), against the diver's cylinder
  /// configurations, so [countFittingNoConfiguration] counts it when its
  /// placed transmitters fit none, or more than one (issue #5323).
  /// Best-effort: a failure never fails the fill that called it.
  Future<void> noteConfigurationFit(
    DownloadedDive dive, {
    required String computerId,
    String? diverId,
  }) async {
    try {
      final matcher = await _loadTransmitterMatcher(diverId);
      if (matcher.isEmpty) return;
      final reach = transmitterRegistryReach(
        _parser.parseTanks(dive),
        matcher,
        computerId: computerId,
        diveMode: dive.diveMode,
      );
      if (reach.unfitted.isNotEmpty) _noConfigurationFits.add(dive);
    } catch (e, st) {
      _log.warning(
        'Checking a filled dive against configurations failed',
        error: e,
        stackTrace: st,
      );
    }
  }

  /// Start a fresh accumulation for the next import run.
  void resetUnmatchedTransmitterSerials() {
    _unmatchedSerials.clear();
    _noConfigurationFits.clear();
  }

  /// The diver's transmitter registry, or an empty matcher when none is
  /// configured or the load fails: a download must never fail because the
  /// registry could not be read.
  Future<TransmitterMatcher> _loadTransmitterMatcher(String? diverId) async {
    final loader = _transmitterMatcherForImports;
    if (loader == null) return const TransmitterMatcher.empty();
    try {
      return await loader(diverId);
    } catch (e, st) {
      _log.warning(
        'Transmitter registry unavailable, importing without it',
        error: e,
        stackTrace: st,
      );
      return const TransmitterMatcher.empty();
    }
  }

  /// Whether to leave out unused open-circuit gases (issue #3668). Off when no
  /// loader is configured or the load fails: a download must never fail, nor
  /// lose a cylinder, because a setting could not be read.
  Future<bool> _loadOmitUnusedOcGases(String? diverId) async {
    final loader = _omitUnusedOcGasesForImports;
    if (loader == null) return false;
    try {
      return await loader(diverId);
    } catch (e, st) {
      _log.warning(
        'Unused-gas setting unavailable, importing every gas',
        error: e,
        stackTrace: st,
      );
      return false;
    }
  }

  /// Whether [diverId]'s cylinder end pressures are read at surfacing (the
  /// "Tank pressure at surfacing" setting, issue #5000): a reported one the
  /// setting decides, and one derived from a pressure series. On when no
  /// loader is configured or the load fails, the setting's own default: a
  /// download must never fail because a setting could not be read. Public
  /// for the planned-dive fill, which writes its tanks itself.
  Future<bool> loadTrimTankPressureAtSurfacing(String? diverId) async {
    final loader = _trimAtSurfacingForImports;
    if (loader == null) return true;
    try {
      return await loader(diverId);
    } catch (e, st) {
      _log.warning(
        'Surfacing-pressure setting unavailable, reading end pressures at '
        'surfacing',
        error: e,
        stackTrace: st,
      );
      return true;
    }
  }

  /// The trip a new dive starting at [diveStart] joins (issue #3022), or null
  /// when no resolver is configured, no trip covers the dive, or the lookup
  /// fails: a download must never fail because the trips could not be read.
  Future<String?> _resolveTrip(DateTime diveStart, String? diverId) async {
    final resolver = _tripForImports;
    if (resolver == null) return null;
    try {
      return await resolver(diveStart, diverId);
    } catch (e, st) {
      _log.warning(
        'Trips unavailable, importing the dive without one',
        error: e,
        stackTrace: st,
      );
      return null;
    }
  }

  /// The sidemount stand-in setting of the computer [computerId] (issue
  /// #5484), read at import time so a setting saved a moment ago applies to
  /// the next download, or null when it is off, the computer is unknown or
  /// the read fails: a download must never fail because of it.
  Future<StandInSetting?> _loadStandInSetting(String computerId) async {
    try {
      return (await _repository.getComputerById(computerId))?.standInSetting;
    } catch (e, st) {
      _log.warning(
        'Sidemount stand-in setting unavailable, importing as parsed',
        error: e,
        stackTrace: st,
      );
      return null;
    }
  }

  /// The preset to fill downloaded cylinders with.
  ///
  /// [importDives] resolves it once for the whole batch. The wizard's
  /// per-dive entry points ([importSingleDiveAsNew], [resolveConflict])
  /// resolve it per call: one small preset lookup beside a profile write of
  /// thousands of samples, and deliberately not cached across calls so a
  /// toggle flipped in Settings applies to the next download.
  Future<TankPresetEntity?> _loadDefaultTankPreset(String? diverId) async {
    final loader = _defaultTankPresetForImports;
    if (loader == null) return null;
    return loader(diverId);
  }

  /// Import a list of downloaded dives.
  ///
  /// [dives] - The dives to import.
  /// [computer] - The dive computer the dives were downloaded from.
  /// [mode] - How to handle imports (newOnly, all, replace).
  /// [defaultResolution] - Default resolution for duplicates.
  /// [diverId] - Owner diver ID for new dives.
  ///
  /// When [defaultResolution] is [ConflictResolution.skip], skipped duplicates
  /// are collected into [ImportResult.duplicateCandidates] so the caller can
  /// offer a post-download consolidation review step.
  Future<ImportResult> importDives({
    required List<DownloadedDive> dives,
    required DiveComputer computer,
    ImportMode mode = ImportMode.newOnly,
    ConflictResolution defaultResolution = ConflictResolution.skip,
    String? diverId,
    String? descriptorVendor,
    String? descriptorProduct,
    int? descriptorModel,
    String? libdivecomputerVersion,
  }) => ChangeLogScope.run(
    DatabaseService.instance.databaseOrNull,
    source: ChangeLogSource.download,
    label: computer.displayName,
    body: () => RepairDebt.guard(
      DatabaseService.instance.databaseOrNull,
      () => _importDivesInner(
        dives: dives,
        computer: computer,
        mode: mode,
        defaultResolution: defaultResolution,
        diverId: diverId,
        descriptorVendor: descriptorVendor,
        descriptorProduct: descriptorProduct,
        descriptorModel: descriptorModel,
        libdivecomputerVersion: libdivecomputerVersion,
      ),
    ),
  );

  Future<ImportResult> _importDivesInner({
    required List<DownloadedDive> dives,
    required DiveComputer computer,
    required ImportMode mode,
    required ConflictResolution defaultResolution,
    required String? diverId,
    required String? descriptorVendor,
    required String? descriptorProduct,
    required int? descriptorModel,
    required String? libdivecomputerVersion,
  }) async {
    int imported = 0;
    int skipped = 0;
    int updated = 0;
    final importedDiveIds = <String>[];
    final importedDives = <DownloadedDive>[];
    final conflicts = <ImportConflict>[];
    final duplicateCandidates = <DuplicateCandidate>[];
    final replacedDiveIds = <String>[];

    // Sort dives chronologically (oldest first) so that sequential
    // getDiveNumberForDate() calls produce correct numbering.
    final sortedDives = List<DownloadedDive>.of(dives)
      ..sort((a, b) => a.startTime.compareTo(b.startTime));

    // One source-key snapshot for the whole batch. Downloaded dives carry
    // unique fingerprints, so a dive imported earlier in this loop can never
    // be a fingerprint match for a later one -- the snapshot cannot go stale
    // within the batch.
    final sourceKeysCache = _diveRepository != null
        ? await _diveRepository.getSourceKeysByDiveId()
        : null;

    final defaultTankPreset = await _loadDefaultTankPreset(diverId);
    final transmitterMatcher = await _loadTransmitterMatcher(diverId);
    final omitUnusedOcGases = await _loadOmitUnusedOcGases(diverId);
    final trimTankPressureAtSurfacing = await loadTrimTankPressureAtSurfacing(
      diverId,
    );
    resetUnmatchedTransmitterSerials();

    for (final dive in sortedDives) {
      try {
        // Check for duplicates
        final duplicateResult = await detectDuplicate(
          dive,
          diverId: diverId,
          computerId: computer.id,
          sourceKeysCache: sourceKeysCache,
        );

        if (duplicateResult.isDuplicate) {
          // Handle based on mode and confidence
          if (mode == ImportMode.newOnly ||
              (mode == ImportMode.all && duplicateResult.isHighConfidence)) {
            if (defaultResolution == ConflictResolution.askUser) {
              // Add to conflicts for user resolution
              conflicts.add(
                ImportConflict(
                  downloaded: dive,
                  existingDiveId: duplicateResult.matchingDiveId!,
                  duplicateResult: duplicateResult,
                ),
              );
            } else if (defaultResolution == ConflictResolution.skip) {
              // Record as a consolidation candidate for post-download review.
              // Don't count as "skipped" — pending review is a distinct state.
              duplicateCandidates.add(
                DuplicateCandidate(
                  dive: dive,
                  matchedDiveId: duplicateResult.matchingDiveId!,
                  matchScore: duplicateResult.score,
                  confidence: duplicateResult.confidence,
                ),
              );
            } else if (defaultResolution == ConflictResolution.replaceSource) {
              // Update existing dive
              await _updateExistingDive(
                dive,
                duplicateResult.matchingDiveId!,
                computer.id,
                omitUnusedOcGases: omitUnusedOcGases,
                trimTankPressureAtSurfacing: trimTankPressureAtSurfacing,
                transmitterMatcher: transmitterMatcher,
                descriptorVendor: descriptorVendor,
                descriptorProduct: descriptorProduct,
                descriptorModel: descriptorModel,
                libdivecomputerVersion: libdivecomputerVersion,
              );
              replacedDiveIds.add(duplicateResult.matchingDiveId!);
              updated++;
            } else {
              // Import as new (importAsNew or consolidate treated as new here;
              // consolidate at the conflict-resolution level is handled by
              // resolveConflict / DiveComputerAdapter._consolidateDive)
              final diveId = await _importNewDive(
                dive,
                computer.id,
                diverId,
                forceNew: true,
                defaultTankPreset: defaultTankPreset,
                transmitterMatcher: transmitterMatcher,
                omitUnusedOcGases: omitUnusedOcGases,
                trimTankPressureAtSurfacing: trimTankPressureAtSurfacing,
                descriptorVendor: descriptorVendor,
                descriptorProduct: descriptorProduct,
                descriptorModel: descriptorModel,
                libdivecomputerVersion: libdivecomputerVersion,
              );
              importedDiveIds.add(diveId);
              importedDives.add(dive);
              imported++;
            }
          } else if (mode == ImportMode.replaceSource) {
            // Replace existing
            await _updateExistingDive(
              dive,
              duplicateResult.matchingDiveId!,
              computer.id,
              omitUnusedOcGases: omitUnusedOcGases,
              trimTankPressureAtSurfacing: trimTankPressureAtSurfacing,
              transmitterMatcher: transmitterMatcher,
              descriptorVendor: descriptorVendor,
              descriptorProduct: descriptorProduct,
              descriptorModel: descriptorModel,
              libdivecomputerVersion: libdivecomputerVersion,
            );
            replacedDiveIds.add(duplicateResult.matchingDiveId!);
            updated++;
          } else {
            // Low confidence match in 'all' mode - import as new.
            // Must pass forceNew so importProfile skips its own matching.
            final diveId = await _importNewDive(
              dive,
              computer.id,
              diverId,
              forceNew: true,
              defaultTankPreset: defaultTankPreset,
              transmitterMatcher: transmitterMatcher,
              omitUnusedOcGases: omitUnusedOcGases,
              trimTankPressureAtSurfacing: trimTankPressureAtSurfacing,
              descriptorVendor: descriptorVendor,
              descriptorProduct: descriptorProduct,
              descriptorModel: descriptorModel,
              libdivecomputerVersion: libdivecomputerVersion,
            );
            importedDiveIds.add(diveId);
            importedDives.add(dive);
            imported++;
          }
        } else {
          // No duplicate - import as new
          final diveId = await _importNewDive(
            dive,
            computer.id,
            diverId,
            defaultTankPreset: defaultTankPreset,
            transmitterMatcher: transmitterMatcher,
            omitUnusedOcGases: omitUnusedOcGases,
            trimTankPressureAtSurfacing: trimTankPressureAtSurfacing,
            descriptorVendor: descriptorVendor,
            descriptorProduct: descriptorProduct,
            descriptorModel: descriptorModel,
            libdivecomputerVersion: libdivecomputerVersion,
          );
          importedDiveIds.add(diveId);
          importedDives.add(dive);
          imported++;
        }
      } catch (e) {
        // Log error but continue with other dives
        skipped++;
      }
    }

    // The stored cylinders keep the diver's edits, so the registry match a
    // new dive gets never reached them: a serial a Replace source just gave
    // one gets its item (#3676) and that transmitter's setup, fill-only
    // (issue #4388). Once for the batch.
    await settleTransmittersForDives(replacedDiveIds);

    return ImportResult.success(
      imported: imported,
      skipped: skipped,
      updated: updated,
      importedDiveIds: importedDiveIds,
      importedDives: importedDives,
      conflicts: conflicts,
      duplicateCandidates: duplicateCandidates,
      unmatchedTransmitterSerials: unmatchedTransmitterSerials,
    );
  }

  /// Detect if a downloaded dive matches an existing dive.
  ///
  /// Checks for an exact fingerprint match against ANY of a dive's sources
  /// (primary or consolidated secondary) before falling back to fuzzy
  /// time/depth/duration matching. This closes the re-download hole where a
  /// dive that was previously consolidated as a SECONDARY computer's data
  /// would not be recognized as a duplicate on the next download from that
  /// same secondary computer, since only the primary computer's fingerprint
  /// was ever checked.
  ///
  /// When [computerId] is given and the fuzzy pass above finds nothing,
  /// falls back to [_detectContainedSegment]: a dive computer that split one
  /// physical dive into two native log entries on a brief surface pause logs
  /// the second entry with its own later start time, which sits well outside
  /// [timeTolerance] of a FIRST entry that was already merged (in this app or
  /// another) into a longer dive. That merged dive's own recorded profile
  /// still spans the second entry's start, so this checks containment
  /// directly instead of comparing whole-dive summaries.
  Future<DuplicateResult> detectDuplicate(
    DownloadedDive dive, {
    double timeTolerance = 5.0, // minutes
    String? diverId,
    String? computerId,
    Map<String, Set<String>>? sourceKeysCache,
  }) async {
    final rawFingerprint = dive.rawFingerprint;
    if (rawFingerprint != null &&
        rawFingerprint.isNotEmpty &&
        _diveRepository != null) {
      final hexFingerprint = _hexEncodeUppercase(rawFingerprint);
      // Callers checking many dives in one session (the wizard adapter,
      // importDives) prefetch the source-key map once and pass it in;
      // querying it per dive is O(dives x whole-log source keys).
      final sourceKeys =
          sourceKeysCache ??
          await _diveRepository.getSourceKeysByDiveId(diverId: diverId);
      for (final entry in sourceKeys.entries) {
        if (entry.value.contains(hexFingerprint)) {
          return DuplicateResult(
            matchingDiveId: entry.key,
            confidence: DuplicateConfidence.exact,
            score: 1.0,
            matchedExistingSource: true,
          );
        }
      }
    }

    // Use the repository's enhanced matching with scoring
    final match = await _repository.findMatchingDiveWithScore(
      profileStartTime: dive.startTime,
      toleranceMinutes: timeTolerance.round(),
      durationSeconds: dive.durationSeconds,
      maxDepth: dive.maxDepth,
      diverId: diverId,
    );

    if (match == null) {
      if (computerId != null && computerId.isNotEmpty) {
        final contained = await _detectContainedSegment(
          dive,
          computerId: computerId,
          diverId: diverId,
        );
        if (contained != null) return contained;
      }
      return DuplicateResult.noMatch();
    }

    // Convert score to confidence level
    final confidence = _scoreToConfidence(match.score);

    // Convert time difference from ms to seconds
    final timeDiffSeconds = match.timeDifferenceMs ~/ 1000;

    return DuplicateResult(
      matchingDiveId: match.diveId,
      confidence: confidence,
      score: match.score,
      timeDifferenceSeconds: timeDiffSeconds,
      depthDifferenceMeters: match.depthDifferenceMeters,
    );
  }

  /// Whether [dive] is a native segment already recorded, on [computerId],
  /// inside an existing dive's own profile window -- see [detectDuplicate].
  ///
  /// Two checks must both pass, so an unrelated dive that merely started
  /// during the window (a buddy's separate dive logged on the same
  /// computer, days of edits later) is never claimed:
  /// - timestamp containment: [DiveComputerRepository.findComputerDivesContainingTime]
  ///   restricts candidates to dives whose recorded profile, on this same
  ///   computer, actually spans [dive]'s start;
  /// - curve agreement: [compareProfileOverlap] then requires [dive]'s own
  ///   samples to track that candidate's depth tightly over (nearly) their
  ///   whole length, not merely start inside its time span.
  ///
  /// Returns null rather than a low-confidence result when no candidate
  /// clears [ProfileOverlapMatch.isStrongMatch]; the caller falls through to
  /// [DuplicateResult.noMatch] itself.
  Future<DuplicateResult?> _detectContainedSegment(
    DownloadedDive dive, {
    required String computerId,
    String? diverId,
  }) async {
    if (_diveRepository == null || dive.profile.length < 2) return null;

    final candidates = await _repository.findComputerDivesContainingTime(
      computerId: computerId,
      time: dive.startTime,
      diverId: diverId,
    );
    if (candidates.isEmpty) return null;

    final incomingSamples = [
      for (final s in dive.profile)
        (offsetSeconds: s.timeSeconds, depth: s.depth),
    ];

    for (final candidate in candidates) {
      // The specific series the containment query matched, not the dive's
      // merged, all-sources profile: a consolidated or edited dive can hold
      // more than one series, and the merged view can mix in samples from a
      // different computer, or drop this exact one if a later edit
      // superseded it.
      final series = await _repository.getProfileSeriesById(candidate.seriesId);
      if (series == null || series.samples.length < 2) continue;

      final existingSamples = [
        for (final s in series.samples)
          (offsetSeconds: s.timestamp, depth: s.depth),
      ];
      final incomingOffsetSeconds = dive.startTime
          .difference(candidate.effectiveStart)
          .inSeconds;

      final overlap = compareProfileOverlap(
        existing: existingSamples,
        incoming: incomingSamples,
        incomingOffsetSeconds: incomingOffsetSeconds,
      );
      if (overlap == null || !overlap.isStrongMatch) continue;

      _log.info(
        'Contained-segment match: ${candidate.diveId} already spans this '
        'download (coverage ${overlap.coverage.toStringAsFixed(2)}, mean '
        'error ${overlap.meanAbsDepthErrorMeters.toStringAsFixed(2)}m)',
      );
      return DuplicateResult(
        matchingDiveId: candidate.diveId,
        confidence: DuplicateConfidence.exact,
        score: 1.0,
        timeDifferenceSeconds: incomingOffsetSeconds,
        matchedExistingSource: true,
      );
    }
    return null;
  }

  /// Convert a numeric score to a confidence level.
  DuplicateConfidence _scoreToConfidence(double score) {
    if (score >= 0.9) return DuplicateConfidence.exact;
    if (score >= 0.7) return DuplicateConfidence.likely;
    if (score >= 0.5) return DuplicateConfidence.possible;
    return DuplicateConfidence.none;
  }

  /// Import a downloaded dive as a new dive.
  ///
  /// [defaultTankPreset], when given, fills the cylinder size the computer
  /// did not report so volumetric SAC is reachable on the new dive.
  ///
  /// [retainSourceDiveNumber] keeps the number the source reported in
  /// [DownloadedDive.diveNumber] instead of assigning the next one. A dive
  /// whose source reported no number is still numbered automatically, so
  /// the option never leaves a dive unnumbered (issue #1832).
  Future<String> _importNewDive(
    DownloadedDive dive,
    String computerId,
    String? diverId, {
    bool forceNew = false,
    bool retainSourceDiveNumber = false,
    TankPresetEntity? defaultTankPreset,
    TransmitterMatcher? transmitterMatcher,
    bool omitUnusedOcGases = false,
    bool trimTankPressureAtSurfacing = true,
    String? descriptorVendor,
    String? descriptorProduct,
    int? descriptorModel,
    String? libdivecomputerVersion,
  }) async {
    int? diveNumber = retainSourceDiveNumber ? dive.diveNumber : null;
    if (diveNumber == null && _diveRepository != null) {
      diveNumber = await _diveRepository.getDiveNumberForDate(
        dive.startTime,
        diverId: diverId,
      );
    }

    // Parse profile data
    final profilePoints = _parser.parseProfile(dive);

    // Convert tanks to TankData, filling the cylinder size from the default
    // preset when the diver opted in (computers report pressure, not size).
    // Registry first so a matched entry claims its tank; the default preset
    // then fills only the back-gas tanks nobody claimed.
    final parsedTanks = _parser.parseTanks(
      dive,
      trimTankPressureAtSurfacing: trimTankPressureAtSurfacing,
    );
    final matchedTanks = transmitterMatcher == null
        ? parsedTanks
        : applyTransmitterRegistry(
            parsedTanks,
            transmitterMatcher,
            computerId: computerId,
            diveMode: dive.diveMode,
          );
    if (transmitterMatcher != null) {
      for (final tank in parsedTanks) {
        final serial = normalizeTransmitterSerial(tank.transmitterSerial);
        if (serial == null) continue;
        final known = transmitterMatcher.knows(
          serial: serial,
          computerId: computerId,
          index: tank.index,
        );
        if (!known) _unmatchedSerials.add(serial);
      }
      final reach = transmitterRegistryReach(
        parsedTanks,
        transmitterMatcher,
        computerId: computerId,
        diveMode: dive.diveMode,
      );
      if (reach.unfitted.isNotEmpty) _noConfigurationFits.add(dive);
    }
    // A transmitter the registry made the bailout takes the gas list's
    // bailout cylinder, and switches to that cylinder follow it (#3307).
    final claim = _claimBailoutGases(dive, matchedTanks);
    // After the claim, so a bailout transmitter has taken an unused gas's mix
    // before that gas's own cylinder goes (issue #3668).
    final kept = omitUnusedOcGases
        ? dropUnusedOcGases(claim.tanks).tanks
        : claim.tanks;
    final preset = defaultTankPreset == null
        ? kept
        : applyDefaultPresetToTanks(kept, defaultTankPreset);
    // After the default preset, which fills back-gas cylinders only, so a
    // sidemount pair still gets the diver's default size (issue #5484).
    final tanks = applySidemountStandIn(
      preset,
      await _loadStandInSetting(computerId),
      mode: dive.diveMode,
      sampled: sampledTankIndicesOf(dive),
    );

    // Convert events to EventData
    final events = _convertEvents(dive.events);

    // Convert gas switches to GasSwitchData
    final gasSwitches = [
      for (final sw in _parser.parseGasSwitches(dive))
        GasSwitchData(
          timestamp: sw.timestamp,
          depth: sw.depth,
          toTankIndex: claim.remappedIndices[sw.toTankIndex] ?? sw.toTankIndex,
        ),
    ];

    // Import using repository
    final diveId = await _repository.importProfile(
      computerId: computerId,
      profileStartTime: dive.startTime,
      points: profilePoints,
      durationSeconds: dive.durationSeconds,
      maxDepth: dive.maxDepth,
      avgDepth: dive.avgDepth,
      isPrimary: true,
      diverId: diverId,
      tanks: tanks,
      decoAlgorithm: dive.decoAlgorithm,
      gfLow: dive.gfLow,
      gfHigh: dive.gfHigh,
      decoConservatism: dive.decoConservatism,
      computerTissue: dive.computerTissue,
      diveMode: dive.diveMode,
      diluentO2: dive.diluentO2,
      diluentHe: dive.diluentHe,
      events: events,
      gasSwitches: gasSwitches,
      diveNumber: diveNumber,
      forceNew: forceNew,
      rawData: dive.rawData,
      rawFingerprint: dive.rawFingerprint,
      descriptorVendor: descriptorVendor,
      descriptorProduct: descriptorProduct,
      descriptorModel: descriptorModel,
      libdivecomputerVersion: libdivecomputerVersion,
      entryLatitude: dive.entryLatitude,
      entryLongitude: dive.entryLongitude,
      exitLatitude: dive.exitLatitude,
      exitLongitude: dive.exitLongitude,
      // Already resolved by parsed_dive_mapper: the dive header's minimum
      // where the computer reports one, else the coldest sample. Computers
      // that log temperature only in the header (the Cressi Leonardo) have no
      // other route into the dive record.
      minTemperature: dive.minTemperature,
      surfacePressure: dive.surfacePressure,
      // A summary the source reported itself (Garmin Connect, issue #1798).
      // All null for libdivecomputer downloads, which derive what they can.
      bottomTimeSeconds: dive.bottomTimeSeconds,
      surfaceIntervalSeconds: dive.surfaceIntervalSeconds,
      waterType: dive.waterType,
      cnsStart: dive.cnsStart,
      cnsEnd: dive.cnsEnd,
      otu: dive.otu,
      // The trip whose dates cover the dive (issue #3022). Only a new dive
      // row takes it; a dive this download matches keeps its own trip. A
      // dive the source gave no time is filed at the moment of the download,
      // which says nothing about its trip, so it joins none (as for an
      // undated file dive, #2618).
      tripId: dive.startTimeReported
          ? await _resolveTrip(dive.startTime, diverId)
          : null,
      trimTankPressureAtSurfacing: trimTankPressureAtSurfacing,
    );

    return diveId;
  }

  /// Import a single dive as a new dive, ignoring any duplicate match.
  ///
  /// Used when the user explicitly chooses "Import as New" from the
  /// post-download consolidation review. [retainSourceDiveNumber] is the
  /// wizard's "Retain source dive numbers" option; see [_importNewDive].
  Future<String> importSingleDiveAsNew(
    DownloadedDive dive, {
    required String computerId,
    String? diverId,
    String? descriptorVendor,
    String? descriptorProduct,
    int? descriptorModel,
    String? libdivecomputerVersion,
    bool retainSourceDiveNumber = false,
  }) async {
    return _importNewDive(
      dive,
      computerId,
      diverId,
      forceNew: true,
      retainSourceDiveNumber: retainSourceDiveNumber,
      defaultTankPreset: await _loadDefaultTankPreset(diverId),
      transmitterMatcher: await _loadTransmitterMatcher(diverId),
      omitUnusedOcGases: await _loadOmitUnusedOcGases(diverId),
      trimTankPressureAtSurfacing: await loadTrimTankPressureAtSurfacing(
        diverId,
      ),
      descriptorVendor: descriptorVendor,
      descriptorProduct: descriptorProduct,
      descriptorModel: descriptorModel,
      libdivecomputerVersion: libdivecomputerVersion,
    );
  }

  /// [_importNewDive]'s bailout transmitter claim (#3307) for [dive]'s
  /// cylinders, shared with the re-download path's unused-gas drop.
  BailoutClaim _claimBailoutGases(DownloadedDive dive, List<TankData> tanks) =>
      claimBailoutGasesInDive(
        tanks: tanks,
        diveMode: dive.diveMode.code,
        switches: dive.gasSwitches,
        samples: [
          for (final s in dive.profile)
            (
              timeSeconds: s.timeSeconds,
              pressureBar: s.pressure,
              tankIndex: s.tankIndex,
              tankPressuresBar: s.tankPressures,
            ),
        ],
        depths: [
          for (final s in dive.profile) (t: s.timeSeconds, depth: s.depth),
        ],
      );

  /// Replace an existing dive's source data with a fresh download.
  ///
  /// Clears the old profile and data source rows for this computer, then
  /// re-imports so the new raw bytes and parsed data are stored. Other
  /// computers' readings of the dive are left alone, and this computer keeps
  /// the primary or secondary role it had (#2582).
  Future<void> _updateExistingDive(
    DownloadedDive dive,
    String existingDiveId,
    String computerId, {
    bool omitUnusedOcGases = false,
    bool trimTankPressureAtSurfacing = true,
    TransmitterMatcher? transmitterMatcher,
    String? descriptorVendor,
    String? descriptorProduct,
    int? descriptorModel,
    String? libdivecomputerVersion,
  }) async {
    // The diver's own gas switches, read before the clear, which takes them
    // with this computer's (#5798).
    final diverSwitched = await diverSwitchedTankIds(existingDiveId);
    // Remove the existing profile + source row so importProfile won't
    // short-circuit on the "already exists" check.
    final wasPrimary = await _repository.clearSourceAndProfiles(
      diveId: existingDiveId,
      computerId: computerId,
    );

    final profilePoints = _parser.parseProfile(dive);
    final events = _convertEvents(dive.events);
    var gasSwitches = _parser.parseGasSwitches(dive);
    // Tanks are passed so a gas switch links to the stored cylinder this
    // reading was matched to by source index, and by gas mix only where
    // there is none, never by a possibly-stale cylinder index (issue #5484).
    // importProfile keeps the stored cylinders, which may be the diver's
    // edits, and adds only those this parse reports at an index none of them
    // holds, such as a sidemount pair's second transmitter (#2517).
    var tanks = _parser.parseTanks(
      dive,
      trimTankPressureAtSurfacing: trimTankPressureAtSurfacing,
    );
    // With the unused-gas switch on, a gas the diver never carried is not
    // re-added (issue #3668). A bailout transmitter this download adds as a
    // new cylinder takes its gas first, as on a new dive; a stored cylinder
    // keeps what it holds. With nothing to drop, the switch changes nothing.
    if (omitUnusedOcGases && tanks.any((t) => t.unusedOcGas)) {
      final claim = _claimBailoutGases(
        dive,
        transmitterMatcher == null
            ? tanks
            : applyTransmitterRegistry(
                tanks,
                transmitterMatcher,
                computerId: computerId,
                diveMode: dive.diveMode,
              ),
      );
      tanks = dropUnusedOcGases(claim.tanks).tanks;
      gasSwitches = [
        for (final sw in gasSwitches)
          GasSwitchData(
            timestamp: sw.timestamp,
            depth: sw.depth,
            toTankIndex:
                claim.remappedIndices[sw.toTankIndex] ?? sw.toTankIndex,
          ),
      ];
    }
    // The stored cylinders stay as they are (#2517); a cylinder this
    // download adds arrives as a sidemount pair's, and the switches link by
    // slot where the pair shares its gas (issue #5484).
    final standIn = await _loadStandInSetting(computerId);
    tanks = applySidemountStandIn(
      tanks,
      standIn,
      mode: dive.diveMode,
      sampled: sampledTankIndicesOf(dive),
    );

    // The new-dive form's cylinder the diver never touched is a placeholder:
    // one whose gas this reading does not hold goes before importProfile
    // could pair it with the reading's first cylinder by its place (#5798),
    // unless a switch the diver entered, gone with the clear, named it.
    if (diverSwitched != null) {
      await removeUnclaimedStarterCylinders(
        existingDiveId,
        [
          for (final tank in tanks)
            GasMix(o2: tank.o2Percent, he: tank.hePercent),
        ],
        dives: _diveRepository,
        keep: diverSwitched,
      );
    }

    // Re-import onto the dive the duplicate check found, named by its id. A
    // time match missed a dive the diver had moved since (Fix dive times, a
    // start set by hand) or one found by fingerprint or contained segment,
    // and the dive was already cleared by then, so the fresh reading went to
    // a new dive with no diver. With addMissingTanks set, importProfile
    // treats the named dive as a matched one, not a planned dive to fill.
    await _repository.importProfile(
      targetDiveId: existingDiveId,
      computerId: computerId,
      profileStartTime: dive.startTime,
      points: profilePoints,
      durationSeconds: dive.durationSeconds,
      maxDepth: dive.maxDepth,
      avgDepth: dive.avgDepth,
      // A dive left with no reading makes this one primary regardless.
      isPrimary: wasPrimary,
      tanks: tanks,
      decoAlgorithm: dive.decoAlgorithm,
      gfLow: dive.gfLow,
      gfHigh: dive.gfHigh,
      decoConservatism: dive.decoConservatism,
      computerTissue: dive.computerTissue,
      diveMode: dive.diveMode,
      diluentO2: dive.diluentO2,
      diluentHe: dive.diluentHe,
      events: events,
      gasSwitches: gasSwitches,
      rawData: dive.rawData,
      rawFingerprint: dive.rawFingerprint,
      descriptorVendor: descriptorVendor,
      descriptorProduct: descriptorProduct,
      descriptorModel: descriptorModel,
      libdivecomputerVersion: libdivecomputerVersion,
      entryLatitude: dive.entryLatitude,
      entryLongitude: dive.entryLongitude,
      exitLatitude: dive.exitLatitude,
      exitLongitude: dive.exitLongitude,
      // Already resolved by parsed_dive_mapper: the dive header's minimum
      // where the computer reports one, else the coldest sample. Computers
      // that log temperature only in the header (the Cressi Leonardo) have no
      // other route into the dive record.
      minTemperature: dive.minTemperature,
      surfacePressure: dive.surfacePressure,
      // Only the source row takes these on an existing dive (issue #1798).
      bottomTimeSeconds: dive.bottomTimeSeconds,
      surfaceIntervalSeconds: dive.surfaceIntervalSeconds,
      waterType: dive.waterType,
      cnsStart: dive.cnsStart,
      cnsEnd: dive.cnsEnd,
      otu: dive.otu,
      addMissingTanks: true,
      trimTankPressureAtSurfacing: trimTankPressureAtSurfacing,
    );
    // The stored cylinders, now their switches are linked by slot. Best
    // effort, as the setting's read: the profile is already written, so a
    // failure here must not fail the download.
    final storedFix = _standInStoredFix;
    if (standIn != null && storedFix != null) {
      try {
        await storedFix(computerId, existingDiveId, standIn);
      } catch (e, st) {
        _log.warning(
          'Sidemount stand-in fix of the stored cylinders failed',
          error: e,
          stackTrace: st,
        );
      }
    }
  }

  /// Attach [dive]'s download to the planned dive [targetDiveId] (issue
  /// #2002). Like [_updateExistingDive] but nothing is cleared first, since
  /// a planned dive holds no source for this computer, and the target is
  /// named explicitly so a sibling dive at the same minute cannot be picked
  /// by the time match.
  ///
  /// The deco settings and tissue snapshot are the values the fill already
  /// wrote onto the row, the download's own or the plan's where it reports
  /// none. This reading becomes the dive's primary, so [importProfile] writes
  /// them outright, and the raw download's nulls would blank the plan's.
  Future<void> attachToPlannedDive(
    DownloadedDive dive,
    String targetDiveId,
    String computerId, {
    required ({
      int? gfLow,
      int? gfHigh,
      String? decoAlgorithm,
      int? decoConservatism,
      ComputerTissueSnapshot? computerTissue,
    })
    settled,
    String? descriptorVendor,
    String? descriptorProduct,
    int? descriptorModel,
    String? libdivecomputerVersion,
    // The diver the planned dive belongs to, whose surfacing setting reads
    // its end pressures (issue #5000); null for the active diver.
    String? diverId,
  }) async {
    final profilePoints = _parser.parseProfile(dive);
    final events = _convertEvents(dive.events);
    final gasSwitches = _parser.parseGasSwitches(dive);
    final trimTankPressureAtSurfacing = await loadTrimTankPressureAtSurfacing(
      diverId,
    );
    // No sidemount stand-in here (issue #5484): the planned dive's cylinders
    // were merged from the plan by mix and carry no transmitter slot, so a
    // re-parse or the cylinders card fixes a stand-in on such a dive.
    final tanks = _parser.parseTanks(
      dive,
      trimTankPressureAtSurfacing: trimTankPressureAtSurfacing,
    );
    final attachedTo = await _repository.importProfile(
      computerId: computerId,
      profileStartTime: dive.startTime,
      points: profilePoints,
      durationSeconds: dive.durationSeconds,
      maxDepth: dive.maxDepth,
      avgDepth: dive.avgDepth,
      isPrimary: true,
      tanks: tanks,
      decoAlgorithm: settled.decoAlgorithm,
      gfLow: settled.gfLow,
      gfHigh: settled.gfHigh,
      decoConservatism: settled.decoConservatism,
      computerTissue: settled.computerTissue,
      diveMode: dive.diveMode,
      events: events,
      gasSwitches: gasSwitches,
      rawData: dive.rawData,
      rawFingerprint: dive.rawFingerprint,
      descriptorVendor: descriptorVendor,
      descriptorProduct: descriptorProduct,
      descriptorModel: descriptorModel,
      libdivecomputerVersion: libdivecomputerVersion,
      entryLatitude: dive.entryLatitude,
      entryLongitude: dive.entryLongitude,
      exitLatitude: dive.exitLatitude,
      exitLongitude: dive.exitLongitude,
      minTemperature: dive.minTemperature,
      surfacePressure: dive.surfacePressure,
      bottomTimeSeconds: dive.bottomTimeSeconds,
      surfaceIntervalSeconds: dive.surfaceIntervalSeconds,
      waterType: dive.waterType,
      cnsStart: dive.cnsStart,
      cnsEnd: dive.cnsEnd,
      otu: dive.otu,
      targetDiveId: targetDiveId,
      trimTankPressureAtSurfacing: trimTankPressureAtSurfacing,
    );
    if (attachedTo != targetDiveId) {
      throw StateError(
        'importProfile attached to $attachedTo, expected $targetDiveId',
      );
    }
  }

  /// Resolve a specific conflict and import the dive accordingly.
  Future<String?> resolveConflict(
    ImportConflict conflict,
    ConflictResolution resolution,
    String computerId, {
    String? diverId,
    String? descriptorVendor,
    String? descriptorProduct,
    int? descriptorModel,
    String? libdivecomputerVersion,
  }) async {
    conflict.resolution = resolution;

    switch (resolution) {
      case ConflictResolution.skip:
        return null;

      case ConflictResolution.replaceSource:
        // The registry only feeds the unused-gas claim, so it is read only
        // when the switch is on.
        final omitUnusedOcGases = await _loadOmitUnusedOcGases(diverId);
        final trimTankPressureAtSurfacing =
            await loadTrimTankPressureAtSurfacing(diverId);
        await _updateExistingDive(
          conflict.downloaded,
          conflict.existingDiveId,
          computerId,
          omitUnusedOcGases: omitUnusedOcGases,
          trimTankPressureAtSurfacing: trimTankPressureAtSurfacing,
          transmitterMatcher: omitUnusedOcGases
              ? await _loadTransmitterMatcher(diverId)
              : null,
          descriptorVendor: descriptorVendor,
          descriptorProduct: descriptorProduct,
          descriptorModel: descriptorModel,
          libdivecomputerVersion: libdivecomputerVersion,
        );
        await settleTransmittersForDives([conflict.existingDiveId]);
        return conflict.existingDiveId;

      case ConflictResolution.importAsNew:
        return await _importNewDive(
          conflict.downloaded,
          computerId,
          diverId,
          defaultTankPreset: await _loadDefaultTankPreset(diverId),
          transmitterMatcher: await _loadTransmitterMatcher(diverId),
          omitUnusedOcGases: await _loadOmitUnusedOcGases(diverId),
          trimTankPressureAtSurfacing: await loadTrimTankPressureAtSurfacing(
            diverId,
          ),
          descriptorVendor: descriptorVendor,
          descriptorProduct: descriptorProduct,
          descriptorModel: descriptorModel,
          libdivecomputerVersion: libdivecomputerVersion,
        );

      case ConflictResolution.askUser:
        // This shouldn't be called with askUser
        return null;

      case ConflictResolution.consolidate:
        // Consolidation is handled by DiveComputerAdapter._consolidateDive(),
        // which imports the download as a new dive then folds it into the
        // matched dive via DiveConsolidationService.apply().
        return null;
    }
  }

  /// Hex-encode [bytes] the same way SQLite's `hex()` function does
  /// (uppercase, no separators), so it can be compared against
  /// `DiveRepository.getSourceKeysByDiveId`'s fingerprint keys.
  static String _hexEncodeUppercase(Uint8List bytes) {
    final buffer = StringBuffer();
    for (final byte in bytes) {
      buffer.write(byte.toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString().toUpperCase();
  }

  List<EventData> _convertEvents(List<DownloadedEvent> events) {
    return events
        .map(
          (e) => EventData(
            timestamp: e.timeSeconds,
            type: e.type,
            flags: e.flags,
            value: e.value,
          ),
        )
        .toList();
  }
}
