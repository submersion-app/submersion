import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/services.dart' show PlatformException;
import 'package:path/path.dart' as p;
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/import_wizard/domain/models/import_cancellation_token.dart';
import 'package:submersion/features/import_wizard/domain/models/import_step_failure.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/universal_import/data/models/detection_result.dart';
import 'package:submersion/features/universal_import/data/models/diver_target.dart';
import 'package:submersion/features/universal_import/data/models/field_mapping.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_options.dart';
import 'package:submersion/features/universal_import/data/models/import_payload.dart';
import 'package:submersion/features/universal_import/data/csv/pipeline/csv_pipeline.dart';
import 'package:submersion/features/universal_import/data/csv/presets/built_in_presets.dart';
import 'package:submersion/features/universal_import/data/csv/presets/preset_registry.dart';
import 'package:submersion/features/universal_import/presentation/providers/csv_preset_providers.dart';
import 'package:submersion/features/universal_import/data/parsers/csv_import_parser.dart';
import 'package:submersion/features/universal_import/data/parsers/import_parser.dart';
import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_bundle.dart';
import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_route_reader.dart';
import 'package:submersion/features/universal_import/data/services/format_detector.dart';
import 'package:submersion/features/universal_import/data/models/picked_import_file.dart';
import 'package:submersion/features/universal_import/data/parsers/parser_registry.dart';
import 'package:submersion/features/dive_import/data/services/fit_parser_service.dart';
import 'package:submersion/features/universal_import/data/services/batch_parse_service.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_computer_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/universal_import/data/services/garmin_device_detector.dart';
import 'package:submersion/features/universal_import/data/services/garmin_device_importer.dart';
import 'package:submersion/features/universal_import/data/services/garmin_download_history.dart';
import 'package:submersion/features/universal_import/data/services/garmin_mtp_source.dart';
import 'package:submersion/features/universal_import/data/services/garmin_mtp_stager.dart';
import 'package:submersion/features/universal_import/data/services/divemate_schema.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_db_reader.dart';
import 'package:submersion/features/universal_import/data/services/macdive_db_reader.dart';
import 'package:submersion/features/universal_import/data/services/default_diver_mapping.dart';
import 'package:submersion/features/universal_import/data/services/payload_diver_expander.dart';
import 'package:submersion/features/universal_import/data/services/payload_merger.dart';
import 'package:submersion/features/universal_import/data/services/shearwater_db_reader.dart';
import 'package:submersion/features/universal_import/data/services/payload_dive_rewrite.dart';
import 'package:submersion/features/universal_import/data/services/imported_tank_pressure_clean_up.dart';
import 'package:submersion/features/universal_import/data/services/zip_expansion_service.dart';
import 'package:submersion/features/universal_import/domain/services/bundled_photo_exporter.dart';
import 'package:submersion/features/universal_import/domain/services/import_media_resolver.dart';
import 'package:submersion/features/universal_import/presentation/providers/empty_payload_message.dart';
import 'package:submersion/features/universal_import/presentation/providers/universal_import_state.dart';
import 'package:submersion/core/services/files/picked_file_materializer.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/demo_mode/data/demo_mode_gate.dart';
import 'package:submersion/features/demo_mode/domain/demo_sealed_feature.dart';

export 'package:submersion/features/universal_import/presentation/providers/universal_import_state.dart';

// ============================================================================
// Notifier
// ============================================================================

/// Manages the universal import wizard flow.
class UniversalImportNotifier extends StateNotifier<UniversalImportState> {
  static const _log = LoggerService('UniversalImportNotifier');

  UniversalImportNotifier(
    this._ref, {
    BatchParseService batchParseService = const BatchParseService(),
    ImportParser Function(ImportFormat format) parserFor = parserForFormat,
    ZipExpansionService zipExpansionService = const ZipExpansionService(),
    GarminDeviceDetector garminDeviceDetector = const GarminDeviceDetector(),
    GarminMtpStager? garminMtpStager,
    GarminDownloadHistory? garminDownloadHistory,
    FitParserService fitParserService = const FitParserService(),
    Future<bool> Function(String path) folderWriteProbe = folderAcceptsWrites,
    bool readPicksInMemory = kIsWeb,
  }) : _folderWriteProbe = folderWriteProbe,
       _readPicksInMemory = readPicksInMemory,
       _batchParseService = batchParseService,
       _parserForFormat = parserFor,
       _zipExpansion = zipExpansionService,
       _garminDetector = garminDeviceDetector,
       _garminMtpStager = garminMtpStager,
       _garminHistory = garminDownloadHistory,
       _fitParser = fitParserService,
       super(const UniversalImportState());

  final Ref _ref;

  /// Localizations for the errors this notifier records. It has no
  /// `BuildContext`, and the wizard shows these strings as they are.
  ///
  /// Falls back to English when the language setting cannot be read. It
  /// lives in settings, and a settings failure is one of the errors these
  /// strings report: throwing again from inside that catch would skip the
  /// failure and leave the step loading.
  AppLocalizations get _l10n {
    try {
      return l10nForLocaleTag(_ref.read(localeProvider));
    } catch (e) {
      _log.warning('Language setting unavailable, reporting in English: $e');
      return l10nForLocaleTag('en');
    }
  }

  /// Injectable so a widget test can answer the writability question
  /// without real filesystem work: `testWidgets` runs in a fake-async
  /// zone that never completes real IO, so an awaited probe would park
  /// forever.
  final Future<bool> Function(String path) _folderWriteProbe;

  /// Whether picked files are read through their handles rather than copied
  /// to the temp directory first. A browser hands a pick over with no path
  /// and has no temp directory to copy it to (#5439). Injectable because
  /// [kIsWeb] is a constant a test cannot change.
  final bool _readPicksInMemory;

  /// Injectable so tests can drive deterministic batch-parse outcomes
  /// (progress, cancellation) without real file timing.
  final BatchParseService _batchParseService;

  /// Injectable so tests can hold a parse open at a chosen moment.
  final ImportParser Function(ImportFormat format) _parserForFormat;

  /// Expands ZIP archives (DiveCloud exports) into their member files at
  /// intake so members flow through normal detection and batching.
  final ZipExpansionService _zipExpansion;

  /// Detects a Garmin dive computer mounted as a USB drive. Injectable so
  /// tests can point it at a temporary directory tree.
  final GarminDeviceDetector _garminDetector;

  /// Copies an MTP watch's files to a staging folder (Windows, issue #4223).
  /// Null where there is no MTP source; built from the detector's when the
  /// caller passes none.
  final GarminMtpStager? _garminMtpStager;

  GarminMtpStager? get _mtpStager {
    if (_garminMtpStager != null) return _garminMtpStager;
    final source = _garminDetector.mtpSource;
    return source == null ? null : GarminMtpStager(source: source);
  }

  /// Where each Garmin's download marker is kept (issue #4223). Null keeps
  /// none, so every download reads every activity.
  final GarminDownloadHistory? _garminHistory;

  GarminDeviceImporter get _garminImporter => GarminDeviceImporter(
    detector: _garminDetector,
    mtpStager: _mtpStager,
    history: _garminHistory,
    fitParser: _fitParser,
  );

  /// Filters dive FITs from non-dive activities when importing from a Garmin
  /// device (it returns null for runs/rides/corrupt files).
  final FitParserService _fitParser;

  /// Build a [PresetRegistry] that includes both built-in and user-saved
  /// presets so auto-detection scores against all of them.
  Future<PresetRegistry> _buildPresetRegistry() async {
    final registry = PresetRegistry(builtInPresets: builtInCsvPresets);
    try {
      final userPresets = await _ref.read(userCsvPresetsProvider.future);
      for (final preset in userPresets) {
        registry.addUserPreset(preset);
      }
    } catch (_) {
      // If loading user presets fails, proceed with built-ins only.
    }
    return registry;
  }

  // -- Format Detection --

  /// Run format detection and normalize SQLite → Shearwater when appropriate.
  ///
  /// Shared by [loadFileFromBytes] and [pickFile] to avoid duplicating the
  /// detection + Shearwater special-casing logic.
  ///
  /// [fileName] tells a navigation console's own files (a `NNN.DAT`, or a
  /// ZIP of one recording's files), which carry no signature of their own,
  /// apart from other files: they are routes, handed off like the console's
  /// CSV (issue #5586).
  Future<DetectionResult> _detectFormat(
    Uint8List bytes, {
    String? fileName,
  }) async {
    if (fileName != null && isSeacraftEncConsoleFile(fileName, bytes)) {
      return const DetectionResult(
        format: ImportFormat.navTrack,
        confidence: 1.0,
      );
    }
    const detector = FormatDetector();
    var detection = detector.detect(bytes);

    if (detection.format == ImportFormat.sqlite) {
      // A browser has no SQLite engine to open the file with, so the probe
      // that tells the flavours apart cannot run: the file stays a database
      // this device cannot import, and the wizard says so (issue #4121).
      if (!_ref.read(deviceCapabilitiesProvider).sqliteImport) {
        return detection;
      }
      // Probe the SQLite table set once and reuse for each DB flavor
      // check. Without this, every flavor would re-write the full byte
      // array to its own temp file and re-open sqlite — wasteful for
      // large dive databases on mobile/low-end devices.
      final tables = await ShearwaterDbReader.probeSqliteTableNames(bytes);
      if (ShearwaterDbReader.matchesTables(tables)) {
        detection = const DetectionResult(
          format: ImportFormat.shearwaterDb,
          sourceApp: SourceApp.shearwater,
          confidence: 0.95,
        );
      } else if (MacDiveDbReader.matchesTables(tables)) {
        detection = const DetectionResult(
          format: ImportFormat.macdiveSqlite,
          sourceApp: SourceApp.macdive,
          confidence: 0.95,
        );
      } else if (DivingLogDbReader.matchesTables(tables)) {
        // Checked last: its marker table is a single common name, so the
        // more specific flavours claim their own files first. DiveMate
        // writes the same schema, so the file is asked which program wrote
        // it before it is called Diving Log (#3110).
        detection = await DiveMateSchema.isDiveMateDb(bytes)
            ? const DetectionResult(
                format: ImportFormat.diveMateDdb,
                sourceApp: SourceApp.diveMate,
                confidence: 0.95,
              )
            : const DetectionResult(
                format: ImportFormat.divingLogSqlite,
                sourceApp: SourceApp.divingLog,
                confidence: 0.95,
              );
      }
    }

    return detection;
  }

  /// Stores photo/temp-dir bookkeeping from a ZIP expansion into state.
  ///
  /// Always overwrites, even for a non-ZIP (empty) expansion: otherwise the
  /// photo map from a previous ZIP import would linger through a subsequent
  /// non-ZIP import (pickFiles/pickFolder do not fully reset state) and its
  /// photos could be misattached to the new dives. Temp dirs superseded by
  /// this expansion are deleted so extracted data does not accumulate.
  ///
  /// Public only so a test can drive it: the picker entry points that need
  /// it most go through the static file picker and cannot be exercised.
  @visibleForTesting
  void applyExpansionExtras(ArchiveExpansion expansion) {
    final superseded = [
      for (final dir in state.zipTempDirPaths)
        if (!expansion.tempDirPaths.contains(dir)) dir,
    ];
    // Every photo decision belongs to the selection that prompted it. A
    // fresh pick drops them all, or a destination chosen for one archive
    // would silently receive the next archive's photos, and a resolution
    // or skip from an earlier logbook would open the Photos step's gate
    // for a new one that has not been looked at.
    state = state.copyWith(
      photoPathsByBaseName: expansion.photoPathsByBaseName,
      unmatchedPhotoCount: expansion.unmatchedPhotoPaths.length,
      zipTempDirPaths: expansion.tempDirPaths,
      clearBundledPhotoFolderPath: true,
      clearPhotoFolderPath: true,
      clearPhotoResolution: true,
      photosSkipped: false,
    );
    _deleteTempDirs(superseded);
  }

  /// Completes once every temp-directory deletion started before it was
  /// read is done. A deletion started after that is not covered: read it
  /// again, after the step whose cleanup is to be awaited.
  ///
  /// Nothing in the app waits on it: cleanup stays fire-and-forget. A test
  /// awaits it to see a deletion land, instead of sleeping and hoping the
  /// recursive delete was quick enough (issue #4343).
  @visibleForTesting
  Future<void> get pendingTempCleanup => _pendingTempCleanup;
  Future<void> _pendingTempCleanup = Future<void>.value();

  /// Deletes one extracted-ZIP temp directory. A test swaps in one that
  /// holds a deletion open, to start another while it runs.
  @visibleForTesting
  Future<void> Function(Directory dir) deleteTempDir = _deleteRecursively;

  static Future<void> _deleteRecursively(Directory dir) =>
      dir.delete(recursive: true);

  /// Best-effort, fire-and-forget deletion of extracted-ZIP temp directories.
  void _deleteTempDirs(List<String> paths) {
    if (paths.isEmpty) return;
    final run = () async {
      for (final path in paths) {
        try {
          await deleteTempDir(Directory(path));
        } catch (_) {
          // Temp cleanup is best-effort, and a folder already gone lands
          // here too; the OS reclaims systemTemp anyway.
        }
      }
    }();
    // Joined, not chained: each cleanup starts at once, as before, and the
    // one future still covers every cleanup in flight. Neither side can
    // fail, since each delete swallows its own error.
    _pendingTempCleanup = Future.wait([_pendingTempCleanup, run]);
    unawaited(_pendingTempCleanup);
  }

  /// Single-file load by path (used when a ZIP expands to exactly one
  /// member and by the classic picker path).
  ///
  /// With [stillWanted], nothing is loaded once it answers false: reading
  /// takes a moment, and whoever asked may have been reset by then.
  Future<void> _loadSingleFromFilePath(
    String filePath, {
    bool Function()? stillWanted,
  }) async {
    await _loadSingle(
      name: p.basename(filePath),
      path: filePath,
      bytes: await File(filePath).readAsBytes(),
      stillWanted: stillWanted,
    );
  }

  /// Picks read through their handles, never through a path (#5439): one
  /// keeps the classic single-file flow, several enter batch triage with
  /// their bytes in hand.
  Future<void> _loadPicksInMemory(List<PlatformFile> picks) async {
    if (picks.length == 1) {
      final pick = picks.single;
      await _loadSingle(name: pick.name, bytes: await pick.readAsBytes());
      return;
    }
    await _loadBatch([
      for (final pick in picks)
        (name: pick.name, path: null, read: pick.readAsBytes),
    ]);
  }

  Future<void> _loadSingle({
    required String name,
    required Uint8List bytes,
    String? path,
    bool Function()? stillWanted,
  }) async {
    final detection = await _detectFormat(bytes, fileName: name);
    if (stillWanted != null && !stillWanted()) return;
    state = state.copyWith(
      isLoading: false,
      files: [
        PickedImportFile(
          name: name,
          path: path,
          bytes: bytes,
          detection: detection,
          status: ImportFileStatus.pending,
        ),
      ],
      detectionResult: detection,
      // A hand-off format (a Seacraft ENC route, a Suunto JSON export) is
      // imported by its own flow; it never advances to Confirm Source. The
      // file-selection step shows that flow's hand-off card instead, which
      // reads the bytes straight off this state.
      currentStep: detection.format.isHandoff
          ? ImportWizardStep.fileSelection
          : ImportWizardStep.sourceConfirmation,
    );
  }

  // -- External File Loading (drag-and-drop / sharing intents) --

  /// Load a file from raw bytes, bypassing the file picker.
  ///
  /// Used by drag-and-drop on desktop and file sharing intents on mobile.
  /// Runs format detection and advances to [ImportWizardStep.sourceConfirmation]
  /// only when the format is supported. Returns the [DetectionResult] so
  /// callers can check for unsupported formats before navigating.
  Future<DetectionResult> loadFileFromBytes(
    Uint8List bytes,
    String fileName,
  ) async {
    // Reset to a clean slate so stale fileBytes/detectionResult from a
    // previous run don't leak through if detection fails or is unsupported.
    final staleTempDirs = state.zipTempDirPaths;
    state = const UniversalImportState().copyWith(isLoading: true);
    _deleteTempDirs(staleTempDirs);

    try {
      // A console's ZIP is one route, detected below as a whole.
      if (ZipExpansionService.isZipBytes(bytes) &&
          !isSeacraftEncBundleOnly(bytes)) {
        final expansion = await _zipExpansion.expandZipBytes(bytes, fileName);
        applyExpansionExtras(expansion);
        if (expansion.filePaths.isEmpty) {
          final message = _l10n.universalImport_error_noFilesInArchive;
          state = state.copyWith(isLoading: false, error: message);
          return DetectionResult(
            format: ImportFormat.unknown,
            confidence: 0.0,
            warnings: [message],
          );
        }
        if (expansion.filePaths.length == 1) {
          await _loadSingleFromFilePath(expansion.filePaths.first);
        } else {
          await _loadBatchFromPaths(expansion.filePaths);
        }
        state = state.copyWith(wasLoadedExternally: true);
        return state.detectionResult ??
            const DetectionResult(format: ImportFormat.unknown, confidence: 0);
      }

      final detection = await _detectFormat(bytes, fileName: fileName);

      // Don't advance to sourceConfirmation for unsupported formats so the
      // wizard isn't left holding stale bytes if the caller shows a snackbar
      // and doesn't navigate. A hand-off format (a Seacraft ENC route, a
      // Suunto JSON export) is the one exception: deliberately unsupported
      // by the universal pipeline, it still needs its bytes kept in state so
      // the file-selection step's hand-off card can pass them on.
      if (!detection.format.isSupported && !detection.format.isHandoff) {
        state = state.copyWith(isLoading: false);
        return detection;
      }

      state = state.copyWith(
        isLoading: false,
        files: [
          PickedImportFile(
            name: fileName,
            bytes: bytes,
            detection: detection,
            status: ImportFileStatus.pending,
          ),
        ],
        detectionResult: detection,
        currentStep: detection.format.isHandoff
            ? ImportWizardStep.fileSelection
            : ImportWizardStep.sourceConfirmation,
        wasLoadedExternally: true,
      );

      return detection;
    } catch (e) {
      final message = _l10n.universalImport_error_loadFailed('$e');
      state = state.copyWith(isLoading: false, error: message);
      return DetectionResult(
        format: ImportFormat.unknown,
        confidence: 0.0,
        warnings: [message],
      );
    }
  }

  // -- Step 0: File Selection --

  /// Pick one or more files and run format detection.
  ///
  /// A single selection keeps the classic wizard flow (Confirm Source, CSV
  /// mapping); multiple selections enter the batch triage flow.
  Future<void> pickFiles() async {
    // Reset to fileSelection so the canAdvance provider transitions
    // false -> true when detection completes, enabling auto-advance
    // even when re-selecting a file.
    state = state.copyWith(
      isLoading: true,
      clearError: true,
      currentStep: ImportWizardStep.fileSelection,
    );

    try {
      final result = await FilePicker.pickFiles(type: FileType.any);

      if (result.isEmpty) {
        state = state.copyWith(isLoading: false);
        return;
      }

      if (_readPicksInMemory) {
        await _loadPicksInMemory(result);
        return;
      }

      // Copy in any handle without a local path (Android SAF picks) rather
      // than filtering it out: dropping them silently would shrink the
      // selection and then report "no importable files" for a pick the user
      // made correctly.
      final pickedPaths = [
        for (final f in await materializePickedFiles(result)) f.path,
      ];
      final expansion = await _zipExpansion.expandAll(pickedPaths);
      applyExpansionExtras(expansion);

      if (expansion.filePaths.isEmpty) {
        state = state.copyWith(
          isLoading: false,
          error: _l10n.universalImport_error_noFilesInArchive,
        );
        return;
      }
      if (expansion.filePaths.length == 1) {
        await _loadSingleFromFilePath(expansion.filePaths.first);
        return;
      }
      await _loadBatchFromPaths(expansion.filePaths);
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: _l10n.universalImport_error_pickFailed('$e'),
      );
    }
  }

  /// Load many files by path: detect each (bytes read then discarded),
  /// classify CSV/unsupported as excluded, and enter the triage step.
  ///
  /// With [stillWanted], nothing is loaded once it answers false, as for
  /// [_loadSingleFromFilePath].
  Future<void> _loadBatchFromPaths(
    List<String> paths, {
    bool Function()? stillWanted,
  }) => _loadBatch([
    for (final path in paths)
      (name: p.basename(path), path: path, read: File(path).readAsBytes),
  ], stillWanted: stillWanted);

  /// Detects each entry's format, keeping the bytes only of an entry with no
  /// path: one with a path is read again when the batch is parsed.
  Future<void> _loadBatch(
    List<_BatchEntry> entries, {
    bool Function()? stillWanted,
  }) async {
    final files = <PickedImportFile>[];
    for (final (:name, :path, :read) in entries) {
      try {
        final bytes = await read();
        final detection = await _detectFormat(bytes, fileName: name);
        // A hand-off file (a Seacraft ENC route, a Suunto JSON export) is
        // excluded from the batch exactly like a CSV needing the single-file
        // mapping wizard: it needs its own import flow, not the universal
        // pipeline, so it reuses `excludedCsv` ->
        // `ImportFileOutcomeStatus.needsIndividualImport` in the bulk summary
        // (universal_adapter.dart) rather than `unsupported`.
        final status =
            detection.format == ImportFormat.csv || detection.format.isHandoff
            ? ImportFileStatus.excludedCsv
            : detection.format.isSupported
            ? ImportFileStatus.pending
            : ImportFileStatus.unsupported;
        files.add(
          PickedImportFile(
            name: name,
            path: path,
            bytes: path == null ? bytes : null,
            detection: detection,
            status: status,
          ),
        );
      } catch (e) {
        files.add(
          PickedImportFile(
            name: name,
            path: path,
            detection: const DetectionResult(
              format: ImportFormat.unknown,
              confidence: 0,
            ),
            status: ImportFileStatus.failed,
            error: e.toString(),
          ),
        );
      }
    }

    if (stillWanted != null && !stillWanted()) return;
    final firstPending = files.where(
      (f) => f.status == ImportFileStatus.pending,
    );
    state = state.copyWith(
      isLoading: false,
      files: files,
      // Gate providers key off detectionResult; use the first importable
      // file's detection so canAdvance behaves for batches too. When the
      // batch has no importable file, CLEAR any stale detection so the
      // wizard cannot advance past triage.
      detectionResult: firstPending.isNotEmpty
          ? firstPending.first.detection
          : null,
      clearDetectionResult: firstPending.isEmpty,
      currentStep: ImportWizardStep.sourceConfirmation,
    );
  }

  /// Load multiple files by path (drag-and-drop). Resets prior state and
  /// enters the triage step. Marks the load as external so the wizard does
  /// not reset it on init.
  Future<void> loadFilesFromPaths(List<String> paths) async {
    final staleTempDirs = state.zipTempDirPaths;
    state = const UniversalImportState().copyWith(isLoading: true);
    _deleteTempDirs(staleTempDirs);
    final expansion = await _zipExpansion.expandAll(paths);
    applyExpansionExtras(expansion);
    if (expansion.filePaths.isEmpty) {
      state = state.copyWith(
        isLoading: false,
        error: _l10n.universalImport_error_noFilesInArchive,
      );
      return;
    }
    if (expansion.filePaths.length == 1) {
      await _loadSingleFromFilePath(expansion.filePaths.first);
    } else {
      await _loadBatchFromPaths(expansion.filePaths);
    }
    state = state.copyWith(wasLoadedExternally: true);
  }

  /// Resolves the payload's referenced photos against [rootPath].
  ///
  /// Never throws into the wizard: a scan failure resolves to zero matches
  /// and the user can pick a different folder or skip. Photos must not be
  /// able to block a dive import.
  Future<void> resolvePhotosIn(String rootPath) async {
    final media = state.payload?.entitiesOf(ImportEntityType.media);
    if (media == null || media.isEmpty) return;

    state = state.copyWith(photoFolderPath: rootPath, isLoading: true);

    ImportMediaResolution resolution;
    try {
      resolution = await const ImportMediaResolver().resolve(
        media: media,
        rootPath: rootPath,
      );
    } catch (e) {
      _log.warning('Photo resolution failed under $rootPath: $e');
      resolution = ImportMediaResolution(
        resolvedPathByIndex: const {},
        reRootedCount: 0,
        filenameOnlyCount: 0,
        notFoundCount: media.length,
      );
    }

    state = state.copyWith(
      photoResolution: resolution,
      photosSkipped: false,
      isLoading: false,
    );
  }

  /// Records where photos bundled in an imported archive should be saved.
  /// They are written there at import time and linked in place.
  ///
  /// Returns false, recording nothing, when the folder cannot be written
  /// to, so the user hears about a read-only pick now rather than finding
  /// the photos missing after the import.
  Future<bool> chooseBundledPhotoFolder(String path) async {
    if (!await _folderWriteProbe(path)) {
      _log.warning('Bundled photo folder is not writable: $path');
      return false;
    }
    state = state.copyWith(bundledPhotoFolderPath: path, photosSkipped: false);
    return true;
  }

  /// Proceeds without photos: neither the logbook's referenced photos nor
  /// any bundled in an archive are imported.
  void skipPhotos() {
    state = state.copyWith(
      photosSkipped: true,
      clearPhotoResolution: true,
      clearPhotoFolderPath: true,
      clearBundledPhotoFolderPath: true,
    );
  }

  /// Desktop only: pick a folder and recursively gather importable files.
  Future<void> pickFolder() async {
    state = state.copyWith(
      isLoading: true,
      clearError: true,
      currentStep: ImportWizardStep.fileSelection,
    );

    try {
      final dirPath = await FilePicker.getDirectoryPath();
      if (dirPath == null) {
        state = state.copyWith(isLoading: false);
        return;
      }

      final paths = await scanFolderForImportableFiles(dirPath);
      if (paths.isEmpty) {
        state = state.copyWith(
          isLoading: false,
          error: _l10n.universalImport_error_noFilesInFolder,
        );
        return;
      }

      // Folder scans surface ZIPs (DiveCloud exports); expand them so
      // members flow through the batch like directly picked files.
      final expansion = await _zipExpansion.expandAll(paths);
      applyExpansionExtras(expansion);
      final expandedPaths = expansion.filePaths;

      if (expandedPaths.isEmpty) {
        state = state.copyWith(
          isLoading: false,
          error: _l10n.universalImport_error_noFilesInFolder,
        );
        return;
      }

      if (expandedPaths.length == 1) {
        // Single hit: behave exactly like a single-file pick.
        await _loadSingleFromFilePath(expandedPaths.first);
        return;
      }

      await _loadBatchFromPaths(expandedPaths);
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: _l10n.universalImport_error_folderScanFailed('$e'),
      );
    }
  }

  /// Desktop only: detect a Garmin dive computer connected by cable and
  /// load its dive activities into the wizard.
  ///
  /// Garmin watches expose activities as FIT files under `GARMIN/Activity`,
  /// a folder that mixes dives with runs/rides; non-dive FITs are filtered
  /// out before triage. When several Garmins are connected the first is
  /// used, mounted volumes ahead of MTP watches.
  ///
  /// A watch reached over MTP (Windows, issue #4223) has no folder to read,
  /// so its files are copied into a staging folder first, which the wizard
  /// deletes with its other temp folders. Only activities after the
  /// watch's download marker are read, unless [request] reads them all.
  ///
  /// A download is dropped once the wizard is reset or another download
  /// starts: copying a watch takes a while, and one still running from an
  /// earlier opening must not load its dives into this one.
  Future<void> importFromGarminDevice([
    GarminImportRequest request = const GarminImportRequest(),
  ]) async {
    DemoModeGate.instance.ensureNotDemo(DemoSealedFeature.cloudImport);
    _lastGarminRequest = request;
    final run = ++_garminRun;
    bool isCurrent() => mounted && run == _garminRun;
    // This download's staging folder, if it made one.
    String? stagingDir;
    state = state.copyWith(
      isLoading: true,
      clearError: true,
      currentStep: ImportWizardStep.fileSelection,
      garminNothingNew: false,
      clearGarminPendingMarker: true,
    );

    try {
      final outcome = await _garminImporter.run(
        request,
        onProgress: (progress) {
          if (isCurrent()) state = state.copyWith(garminProgress: progress);
        },
        onTempDir: (dirPath) {
          stagingDir = dirPath;
          // Registered before anything can fail, so the folder is always
          // cleaned up. Also drops an earlier import's leftovers, as a
          // fresh pick does. A stale download does not register: that
          // would delete the staging folder of the one that replaced it.
          if (isCurrent()) {
            applyExpansionExtras(
              ArchiveExpansion(filePaths: const [], tempDirPaths: [dirPath]),
            );
          }
        },
      );
      if (!isCurrent()) return;
      switch (outcome) {
        case GarminNotConnected():
          state = state.copyWith(
            isLoading: false,
            error: _l10n.universalImport_error_garminNotFound,
          );
        case GarminNoDives():
          state = state.copyWith(
            isLoading: false,
            error: _l10n.universalImport_error_garminNoDives,
          );
        case GarminNothingNew():
          state = state.copyWith(isLoading: false, garminNothingNew: true);
        case GarminDivesFound(:final divePaths, :final pendingMarker):
          // Not marked wasLoadedExternally: a Garmin import always runs
          // inside the wizard, and the mark would make its next opening
          // skip the reset, showing these dives again without reading the
          // watch.
          state = state.copyWith(garminPendingMarker: pendingMarker);
          // Reading the files takes a moment too, and a reset in that
          // moment must not be undone by their arrival.
          if (divePaths.length == 1) {
            await _loadSingleFromFilePath(
              divePaths.first,
              stillWanted: isCurrent,
            );
          } else {
            await _loadBatchFromPaths(divePaths, stillWanted: isCurrent);
          }
      }
    } on PlatformException catch (e) {
      if (!isCurrent()) return;
      state = state.copyWith(
        isLoading: false,
        error: switch (e.code) {
          'busy' => _l10n.universalImport_error_garminBusy,
          'notFound' => _l10n.universalImport_error_garminNotFound,
          _ => _l10n.universalImport_error_garminReadFailed(
            e.message ?? e.code,
          ),
        },
      );
    } catch (e) {
      if (!isCurrent()) return;
      state = state.copyWith(
        isLoading: false,
        error: _l10n.universalImport_error_garminReadFailed('$e'),
      );
    } finally {
      if (isCurrent()) state = state.copyWith(clearGarminProgress: true);
      // A stale download removes its own staging folder, now that it has
      // stopped reading it. Either it was never registered, or the reset or
      // the newer download deleted it while this one still had files open,
      // which fails on Windows and would leave the folder behind. Deleting
      // a folder that is already gone is harmless.
      final staging = stagingDir;
      if (staging != null && !isCurrent()) _deleteTempDirs([staging]);
    }
  }

  /// Runs the last Garmin download again, reading every activity on the
  /// watch, after it found nothing new.
  Future<void> importAllFromGarminDevice() => importFromGarminDevice(
    GarminImportRequest(
      computerId: _lastGarminRequest.computerId,
      readAll: true,
    ),
  );

  GarminImportRequest _lastGarminRequest = const GarminImportRequest();

  /// Numbers the Garmin downloads, and moves on at every reset. A download
  /// whose number is no longer this one is stale and leaves the state alone.
  int _garminRun = 0;

  // -- Step 1: Source Confirmation --

  /// Store a pending source-app and format override chosen by the user.
  ///
  /// This is persisted in state so the wizard's [onBeforeAdvance] callback
  /// can pass it through to [confirmSource] when the user taps "Next".
  void setPendingSourceOverride(SourceApp? app, {ImportFormat? format}) {
    state = app == null
        ? state.copyWith(
            clearPendingSourceOverride: true,
            clearPendingFormatOverride: true,
          )
        : state.copyWith(
            pendingSourceOverride: app,
            pendingFormatOverride: format,
            clearPendingFormatOverride: format == null,
          );
  }

  /// Confirm the detected source or override with a user selection.
  ///
  /// When [overrideApp] is null the pending override from state is used.
  ///
  /// Throws [ImportStepFailure] when nothing could be parsed, and
  /// [ImportStepCancelled] when the parse was stopped. Both stop the wizard.
  Future<void> confirmSource({
    SourceApp? overrideApp,
    ImportFormat? overrideFormat,
  }) async {
    if (state.isBatch) {
      await _parseBatch();
      return;
    }

    final detection = state.detectionResult;
    if (detection == null) return;

    // Reset to sourceConfirmation so the canAdvance provider transitions
    // false -> true, enabling auto-advance even when re-confirming.
    //
    // Anything an earlier confirmation parsed is dropped here: re-confirming
    // means re-deciding what this file is, so a payload built under the old
    // answer is stale. The CSV branch below never parses -- it hands off to
    // Map Fields -- so without this an override to CSV after a successful
    // parse would keep the old payload, and Map Fields would auto-skip on it,
    // confirmFieldMapping would early-return on it, and Review would show the
    // superseded import.
    state = state.copyWith(
      currentStep: ImportWizardStep.sourceConfirmation,
      clearPayload: true,
      selections: const {},
    );

    final pendingSource = state.pendingSourceOverride;
    final pendingFormat = state.pendingFormatOverride;
    final effectiveOverride = overrideApp ?? pendingSource;

    final format = overrideFormat ?? pendingFormat ?? detection.format;
    final sourceApp =
        effectiveOverride ?? detection.sourceApp ?? SourceApp.generic;

    final options = ImportOptions(
      sourceApp: sourceApp,
      format: format,
      fileName: state.fileName,
    );

    // For CSV files, run pipeline detection to check for multi-file presets.
    if (format == ImportFormat.csv && state.fileBytes != null) {
      final pipeline = CsvPipeline(registry: await _buildPresetRegistry());
      try {
        final parsedCsv = pipeline.parse(state.fileBytes!);
        final csvDetection = pipeline.detect(parsedCsv);

        final nextStep = csvDetection.hasAdditionalFileRoles
            ? ImportWizardStep.additionalFiles
            : ImportWizardStep.fieldMapping;

        state = state.copyWith(
          options: options,
          clearPendingSourceOverride: true,
          clearPendingFormatOverride: true,
          detectedCsvPreset: csvDetection.matchedPreset,
          parsedCsv: parsedCsv,
          currentStep: nextStep,
        );
        return;
      } catch (_) {
        // If pipeline detection fails, fall through to normal CSV flow.
      }
    }

    state = state.copyWith(
      options: options,
      clearPendingSourceOverride: true,
      clearPendingFormatOverride: true,
      currentStep: format == ImportFormat.csv
          ? ImportWizardStep.fieldMapping
          : ImportWizardStep.review,
    );

    // For non-CSV formats, parse immediately and await so payload is ready
    // before the wizard advances past the Map Fields step.
    if (format != ImportFormat.csv) {
      try {
        await _parseAndInstall();
      } on ImportStepCancelled {
        // Stopping a parse is not a new answer to what this file is, so the
        // diver's choice comes back. Different options mean a reset or a new
        // file took over, and the choice went with the old file.
        if (identical(state.options, options)) {
          state = state.copyWith(
            pendingSourceOverride: pendingSource,
            pendingFormatOverride: pendingFormat,
          );
        }
        rethrow;
      }
    }
  }

  // -- Step 2a: Additional Files (multi-file CSV presets only) --

  /// Pick a secondary file (e.g. dive profile CSV for Subsurface).
  Future<void> pickAdditionalFile() async {
    state = state.copyWith(isLoading: true, clearError: true);

    try {
      final pickedFile = await FilePicker.pickFile(type: FileType.any);

      if (pickedFile == null) {
        state = state.copyWith(isLoading: false);
        return;
      }

      // Reads through the handle, so a SAF pick with no local path works
      // instead of failing with "Could not access file".
      final bytes = await pickedFile.readAsBytes();

      state = state.copyWith(
        isLoading: false,
        additionalFileBytes: bytes,
        additionalFileName: pickedFile.name,
        currentStep: ImportWizardStep.fieldMapping,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: _l10n.universalImport_error_additionalFilePickFailed('$e'),
      );
    }
  }

  /// Skip the optional additional file and proceed to field mapping.
  void skipAdditionalFile() {
    state = state.copyWith(currentStep: ImportWizardStep.fieldMapping);
  }

  // -- Step 2b: Field Mapping (CSV only) --

  /// Update the field mapping for CSV imports.
  ///
  /// Clears any previously produced payload so it will be regenerated from
  /// the updated mapping when the user advances past the Map Fields step.
  void updateFieldMapping(FieldMapping mapping) {
    state = state.copyWith(fieldMapping: mapping, clearPayload: true);
  }

  /// Confirm field mapping and proceed to parsing.
  ///
  /// This is a no-op if the payload has already been produced (e.g. for
  /// non-CSV formats where parsing happens immediately after source
  /// confirmation).
  Future<void> confirmFieldMapping() async {
    if (state.payload != null) return;
    state = state.copyWith(currentStep: ImportWizardStep.review);
    await _parseAndInstall();
  }

  // -- Parse Cancellation --

  /// The parse the wizard is waiting on, from the file's bytes to its review.
  /// Null when none is running.
  ImportCancellationToken? _parseToken;

  /// Stops waiting for the parse in flight, and the step that started it ends
  /// in [ImportStepCancelled]. A parse commits nothing, so there is nothing to
  /// undo. One already on a worker isolate cannot be stopped: it runs out
  /// unseen and its result is dropped.
  ///
  /// A large file parses on a worker, so the app stays responsive and the
  /// diver can leave the wizard and start again before it returns (#3865).
  void cancelParse() => _parseToken?.cancel();

  /// The state the parse in flight started from, which says what it is reading.
  UniversalImportState? _parseStartedFrom;

  /// Whether [token] still speaks for this notifier. Once a reset or a new
  /// file has replaced it, the state belongs to whatever came next, and a
  /// parse finishing late must leave it alone.
  bool _ownsState(ImportCancellationToken token) =>
      identical(token, _parseToken);

  /// Drops the parse in flight as soon as anything replaces what it is reading,
  /// whichever way it arrives. A parse's own last write replaces the files too,
  /// by which point it has nothing left to do.
  @override
  set state(UniversalImportState value) {
    final started = _parseStartedFrom;
    if (started != null &&
        !(identical(value.fileBytes, started.fileBytes) &&
            identical(value.files, started.files))) {
      _parseToken?.cancel();
      _parseToken = null;
      _parseStartedFrom = null;
    }
    super.state = value;
  }

  /// Runs [parse] as the parse in flight, under a token of its own.
  ///
  /// Whatever way it ends, it does not leave the step loading: an error nothing
  /// else caught would keep the progress row running, with a Cancel that has
  /// nothing left to stop.
  Future<void> _underNewParse(
    Future<void> Function(ImportCancellationToken token) parse,
  ) async {
    _parseToken?.cancel();
    final token = _parseToken = ImportCancellationToken();
    _parseStartedFrom = state;
    try {
      await parse(token);
    } finally {
      if (_ownsState(token)) {
        _parseToken = null;
        _parseStartedFrom = null;
        if (state.isLoading) state = state.copyWith(isLoading: false);
      }
    }
  }

  // -- Batch Parsing (multi-file imports) --

  Future<void> _parseBatch() => _underNewParse(_parseBatchUnder);

  Future<void> _parseBatchUnder(ImportCancellationToken token) async {
    state = state.copyWith(
      isLoading: true,
      clearError: true,
      parseTotal: state.pendingFiles.length,
      parseCurrent: 0,
    );

    final result = await _batchParseService.parseAll(
      state.files,
      onProgress: (current, total) {
        if (!_ownsState(token)) return;
        state = state.copyWith(parseCurrent: current, parseTotal: total);
      },
      cancelToken: token,
    );

    if (result.cancelled || token.isCancelled) {
      throw _batchCancelled(token, result);
    }

    if (result.parsed.isEmpty) {
      // Clear the detection result so the Confirm Source / triage step's
      // canAdvance gate (universalAdapterSourceReadyProvider, which only checks
      // detectionResult.isFormatSupported) goes false -- there is no payload to
      // review, so Next must not stay enabled.
      state = state.copyWith(
        isLoading: false,
        files: result.files,
        clearDetectionResult: true,
      );
      throw _fail(_l10n.universalImport_error_noDataInFiles);
    }

    final payload = await token.untilCancelled(
      _applySurfacingPressureRule(
        const PayloadMerger().merge(result.parsed),
        cancelToken: token,
      ),
    );
    if (payload == null) throw _batchCancelled(token, result);

    state = state.copyWith(
      isLoading: false,
      files: result.files,
      payload: payload,
      clearDiverMapping: true,
      selections: _defaultSelections(payload),
      currentStep: ImportWizardStep.review,
    );
  }

  /// Back to triage for a batch stopped part way, leaving the wizard on it.
  ImportStepCancelled _batchCancelled(
    ImportCancellationToken token,
    BatchParseResult result,
  ) {
    if (_ownsState(token)) {
      // Stay on triage; reset parse bookkeeping so a re-run starts clean.
      // Files already parsed this run must be reset to pending: their
      // FilePayloads (result.parsed) are not retained in state, and
      // parseAll skips non-pending files, so on a re-run they would be
      // silently dropped from the merged import. Resetting makes a re-run
      // re-parse and merge them.
      final resetFiles = [
        for (final f in result.files)
          f.status == ImportFileStatus.parsed
              ? f.copyWith(status: ImportFileStatus.pending, diveCount: 0)
              : f,
      ];
      state = state.copyWith(
        isLoading: false,
        files: resetFiles,
        parseCurrent: 0,
        parseTotal: 0,
        currentStep: ImportWizardStep.sourceConfirmation,
      );
    }
    return const ImportStepCancelled();
  }

  // -- Parsing --

  /// Parse the selected file and move the wizard to review.
  ///
  /// Throws [ImportStepFailure] when no payload could be produced. The wizard
  /// gates every later step on that payload, so returning quietly here would
  /// let it advance onto a step with nothing to act on -- for a non-CSV file
  /// that is the CSV-only Map Fields step, which then reads "0 of 0 columns
  /// mapped" with Next disabled and no explanation. For the same reason it
  /// throws [ImportStepCancelled] when the parse was stopped.
  Future<void> _parseAndInstall() async {
    final bytes = state.fileBytes;
    final opts = state.options;
    if (bytes == null || opts == null) {
      throw _fail(_l10n.universalImport_error_fileUnreadable);
    }

    await _underNewParse((token) => _parseUnder(token, bytes, opts));
  }

  Future<void> _parseUnder(
    ImportCancellationToken token,
    Uint8List bytes,
    ImportOptions opts,
  ) async {
    // A batch before this leaves its counts behind, and a single file would
    // show them.
    state = state.copyWith(
      isLoading: true,
      clearError: true,
      parseCurrent: 0,
      parseTotal: 0,
    );

    final ImportPayload? payload;
    try {
      final registry = opts.format == ImportFormat.csv
          ? await _buildPresetRegistry()
          : null;
      final parser = _parserFor(opts.format, registry: registry);
      final ImportPayload? parsed = await token.untilCancelled(
        parser is CsvImportParser
            ? parser.parse(
                bytes,
                options: opts,
                customMappingOverride: state.fieldMapping,
                profileFileBytes: state.additionalFileBytes,
              )
            : parser.parse(bytes, options: opts),
      );
      payload = parsed == null
          ? null
          : await token.untilCancelled(
              _applySurfacingPressureRule(parsed, cancelToken: token),
            );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to parse import file',
        error: e,
        stackTrace: stackTrace,
      );
      throw _fail(_l10n.universalImport_error_parseFailed('$e'));
    }
    if (payload == null) throw _parseCancelled(token);

    // The per-row warnings are English transformer strings, so a CSV whose
    // every row was skipped is summarised rather than shown its first one.
    if (payload.isEmpty) {
      throw _fail(
        emptyPayloadMessage(
          _l10n,
          payload.warnings,
          mapsColumns: opts.format.mapsColumns,
        ),
      );
    }

    _installPayload(payload);
  }

  /// Back to Confirm Source for a file whose parse was stopped.
  ImportStepCancelled _parseCancelled(ImportCancellationToken token) {
    if (_ownsState(token)) {
      state = state.copyWith(
        isLoading: false,
        currentStep: ImportWizardStep.sourceConfirmation,
      );
    }
    return const ImportStepCancelled();
  }

  /// Makes [payload] the one the review steps act on, with every row
  /// selected. Shared by file parsing and [setExternalPayload] so both leave
  /// the notifier in the same state.
  void _installPayload(ImportPayload payload, {int remotePhotoCount = 0}) {
    state = state.copyWith(
      isLoading: false,
      payload: payload,
      clearDiverMapping: true,
      selections: _defaultSelections(payload),
      currentStep: ImportWizardStep.review,
      remotePhotoCount: remotePhotoCount,
    );
  }

  /// Installs a payload built outside file parsing, by a source that
  /// fetches it itself (divelogs.de).
  ///
  /// Goes through the same surfacing-pressure rule a parsed file does. Photo
  /// decisions from any earlier import are cleared, and [remotePhotoCount]
  /// tells the Photos step how many photos the source will download at import
  /// time. The caller only hands over a payload with something in it; an
  /// empty fetch is its own message.
  Future<void> setExternalPayload(
    ImportPayload payload, {
    int remotePhotoCount = 0,
  }) async {
    state = state.copyWith(
      clearError: true,
      photoPathsByBaseName: const {},
      unmatchedPhotoCount: 0,
      photosSkipped: false,
      clearPhotoResolution: true,
      clearPhotoFolderPath: true,
      clearBundledPhotoFolderPath: true,
    );
    _installPayload(
      await _applySurfacingPressureRule(payload),
      remotePhotoCount: remotePhotoCount,
    );
  }

  /// Record [message] on the state and return the failure to throw.
  ///
  /// The state copy is what the steps already on screen render; the throw is
  /// what stops the wizard advancing past them.
  ///
  /// Anything a previous attempt parsed goes with it. A user can walk back to
  /// Confirm Source, change the source and confirm again, so a failure here
  /// can land on top of an earlier success -- and every gate past this point
  /// reads that payload, so leaving it would carry a superseded import
  /// forward under a message saying the current one failed.
  ImportStepFailure _fail(String message) {
    state = state.copyWith(
      isLoading: false,
      error: message,
      clearPayload: true,
      selections: const {},
    );
    return ImportStepFailure(message);
  }

  ImportParser _parserFor(ImportFormat format, {PresetRegistry? registry}) {
    if (format == ImportFormat.csv) {
      return CsvImportParser(
        customMapping: state.fieldMapping,
        pipeline: registry != null ? CsvPipeline(registry: registry) : null,
      );
    }
    return _parserForFormat(format);
  }

  /// Default review selections: everything selected. Duplicates are the
  /// wizard's to flag, through the import adapter's `checkDuplicates`.
  Map<ImportEntityType, Set<int>> _defaultSelections(ImportPayload payload) => {
    for (final type in payload.availableTypes)
      type: {for (var i = 0; i < payload.entitiesOf(type).length; i++) i},
  };

  /// Read cylinder end pressure at the moment of surfacing rather than at the
  /// end of the recording, when the diver has that on (issue #1092). Applied
  /// to the finished payload so every format is covered at one seam, and after
  /// the parsers have run so a parser that derives other figures from the
  /// source's own start/end pair (FIT cylinder volume) still sees them.
  ///
  /// A start or end pressure taken from a transmitter dropout is replaced
  /// first, whatever the preference (issue #2441): it is wrong for every
  /// diver, and the surfacing rule should see the corrected value.
  ///
  /// Walks every sample of every dive on this isolate, so it gives way as it
  /// goes rather than stalling the wizard on a large logbook (#3854).
  Future<ImportPayload> _applySurfacingPressureRule(
    ImportPayload payload, {
    ImportCancellationToken? cancelToken,
  }) {
    final trim = _ref.read(settingsProvider).trimTankPressureAtSurfacing;
    return rewriteDivesInSlices(
      payload,
      (dive) => importedDiveTankPressures(dive, trimAtSurfacing: trim),
      cancelToken: cancelToken,
    );
  }

  // -- Step 3: Review (Selection Management) --

  /// Toggle selection of a single item.
  void toggleSelection(ImportEntityType type, int index) {
    final current = Set<int>.from(state.selectionFor(type));
    if (current.contains(index)) {
      current.remove(index);
    } else {
      current.add(index);
    }
    state = state.copyWith(selections: {...state.selections, type: current});
  }

  /// Select all items of a given entity type.
  void selectAll(ImportEntityType type) {
    final count = state.totalCountFor(type);
    state = state.copyWith(
      selections: {
        ...state.selections,
        type: Set<int>.from(List.generate(count, (i) => i)),
      },
    );
  }

  /// Deselect all items of a given entity type.
  void deselectAll(ImportEntityType type) {
    state = state.copyWith(
      selections: {...state.selections, type: const <int>{}},
    );
  }

  // -- Divers step (issue #1893) --

  /// Seeds the Divers step's choices for a multi-diver payload. A mapping
  /// already present is kept, so walking Back and Next never resets choices
  /// the user made; a fresh parse clears it first.
  void initDiverMapping({
    required List<Diver> profiles,
    required String activeDiverId,
  }) {
    final parsed = state.parsedPayload;
    if (parsed == null || !parsed.needsDiverMapping) return;
    if (state.diverMapping.isNotEmpty) return;
    state = state.copyWith(
      diverMapping: defaultDiverMapping(
        sourceDivers: parsed.sourceDivers,
        profiles: profiles,
        activeDiverId: activeDiverId,
      ),
    );
  }

  void setDiverTarget(String sourceKey, DiverTarget target) {
    state = state.copyWith(
      diverMapping: {...state.diverMapping, sourceKey: target},
    );
  }

  /// Splits the parsed payload across profiles per the diver mapping,
  /// always starting from the parsed payload. A photo resolution is keyed by
  /// media index, so it is dropped when the media list changes under it.
  void applyDiverMapping({required String activeDiverId}) {
    final parsed = state.parsedPayload;
    if (parsed == null || !parsed.needsDiverMapping) return;
    final expanded = PayloadDiverExpander.expand(
      parsed,
      state.diverMapping,
      activeDiverId: activeDiverId,
    );
    final mediaChanged = !const DeepCollectionEquality().equals(
      expanded.entitiesOf(ImportEntityType.media),
      state.payload?.entitiesOf(ImportEntityType.media),
    );
    state = state.copyWith(
      sourcePayload: parsed,
      payload: expanded,
      clearPhotoResolution: mediaChanged,
    );
  }

  /// Clear the external-load flag after the wizard has consumed it.
  void clearExternalLoadFlag() {
    state = state.copyWith(wasLoadedExternally: false);
  }

  @visibleForTesting
  void debugSetFilesForTest(List<PickedImportFile> files) {
    state = state.copyWith(
      files: files,
      currentStep: ImportWizardStep.sourceConfirmation,
    );
  }

  void reset() {
    // A Garmin download still running belongs to the session being reset.
    _garminRun++;
    final staleTempDirs = state.zipTempDirPaths;
    state = const UniversalImportState();
    _deleteTempDirs(staleTempDirs);
  }
}

/// One file of a batch: its name, its path when it has one, and how to read
/// it.
typedef _BatchEntry = ({
  String name,
  String? path,
  Future<Uint8List> Function() read,
});

// ============================================================================
// Provider
// ============================================================================

final universalImportNotifierProvider =
    StateNotifierProvider<UniversalImportNotifier, UniversalImportState>((ref) {
      return UniversalImportNotifier(
        ref,
        garminDeviceDetector: GarminDeviceDetector(
          mtpSource: ref.read(garminMtpSourceProvider),
        ),
        garminDownloadHistory: ref.read(garminDownloadHistoryProvider),
      );
    });

/// Garmin dive computers currently mounted as USB drives. Empty on mobile or
/// when none is connected; the import UI shows the Garmin option only when a
/// device is actually present, so it stays hidden for everyone else.
final garminDevicesProvider = FutureProvider.autoDispose<List<GarminDevice>>((
  ref,
) async {
  if (!GarminDeviceDetector.isSupportedPlatform) return const [];
  return GarminDeviceDetector(
    mtpSource: ref.watch(garminMtpSourceProvider),
  ).detect();
});

/// Where each Garmin's download marker is kept: on its saved computer
/// (issue #4223).
final garminDownloadHistoryProvider = Provider<GarminDownloadHistory>((ref) {
  return RepositoryGarminDownloadHistory(
    ref.watch(diveComputerRepositoryProvider),
    diverId: () async => (await ref.read(currentDiverProvider.future))?.id,
  );
});

/// Reads Garmin watches that connect over MTP. Windows only (issue #4223);
/// null everywhere else, where the plugin has no MTP reader.
final garminMtpSourceProvider = Provider<GarminMtpSource?>((ref) {
  if (!GarminMtpSource.isSupportedPlatform) return null;
  return PigeonGarminMtpSource();
});
