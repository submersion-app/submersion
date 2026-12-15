import 'package:flutter/foundation.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/data_quality/data/services/quality_scan_service.dart';
import 'package:submersion/features/dive_import/data/services/dive_reimport_service.dart';
import 'package:submersion/features/dive_import/data/services/stored_source_dive_finder.dart';
import 'package:submersion/features/dive_import/data/repositories/imported_file_repository.dart';
import 'package:submersion/features/dive_import/domain/dive_resync_failure.dart';
import 'package:submersion/features/dive_log/data/services/cylinder_hand_set_fields.dart';
import 'package:submersion/features/dive_log/data/services/derived_metrics_scheduler.dart';
import 'package:submersion/features/dive_log/data/services/hand_set_fields.dart';
import 'package:submersion/features/dive_log/data/services/hand_set_snapshot.dart';
import 'package:submersion/features/equipment/data/services/sensor_summary_scheduler.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/parsers/import_parser.dart';
import 'package:submersion/features/universal_import/data/parsers/parser_registry.dart';
import 'package:submersion/features/demo_mode/data/demo_mode_gate.dart';
import 'package:submersion/features/demo_mode/domain/demo_sealed_feature.dart';

class DiveResyncOutcome {
  final bool succeeded;

  /// Why the resync did not land, for the page to phrase in the diver's
  /// language. Null on success.
  final DiveResyncFailure? failureReason;

  /// See [DiveReimportResult.profilePreserved] -- the resync landed, but the
  /// profile was deliberately left as it was.
  final bool profilePreserved;

  const DiveResyncOutcome.success({this.profilePreserved = false})
    : succeeded = true,
      failureReason = null;
  const DiveResyncOutcome.failure(this.failureReason)
    : succeeded = false,
      profilePreserved = false;
}

/// Re-parses the file a dive was originally imported from (the stored
/// `imported_files` row) and applies the result through
/// [DiveReimportService].
///
/// [StoredSourceDiveFinder] finds the dive inside that file (by content, and
/// by the stored diver key for a logbook several divers share) and says why
/// when it cannot; this class adds the demo gate and the write.
class DiveResyncOrchestrator {
  final AppDatabase db;
  final ImportedFileRepository importedFiles;
  final ImportParser Function(ImportFormat) parserFor;
  final DiveReimportService _writer;

  DiveResyncOrchestrator({
    required this.db,
    ImportedFileRepository? importedFiles,
    ImportParser Function(ImportFormat)? parserFor,
    DiveReimportService? writer,
    void Function(List<String> diveIds)? scheduleRefresh,
  }) : importedFiles = importedFiles ?? ImportedFileRepository(),
       parserFor = parserFor ?? parserForFormat,
       _writer = writer ?? DiveReimportService(db: db),
       _scheduleRefresh = scheduleRefresh ?? _scheduleDerivedRefresh;

  /// Queues what is computed from a dive for the dive a resync rewrote, as
  /// every other rewrite does: its quality findings, sensor summaries and
  /// derived metrics. Injected in tests.
  final void Function(List<String> diveIds) _scheduleRefresh;

  static void _scheduleDerivedRefresh(List<String> diveIds) {
    scheduleQualityScan(diveIds);
    scheduleSensorSummaryRefresh(diveIds);
    scheduleDerivedMetricsRefresh(diveIds);
  }

  /// The service [resync] writes through, so a test can check which one the
  /// provider handed in.
  @visibleForTesting
  DiveReimportService get writer => _writer;

  StoredSourceDiveFinder get _finder => StoredSourceDiveFinder(
    db: db,
    importedFiles: importedFiles,
    parserFor: parserFor,
  );

  /// Values the diver set by hand stay, the dive's (issue #4909) and its
  /// cylinders' (issue #5057), unless named in [replaceHandSet]: the values
  /// the diver chose the file's value for after [previewHandSetChanges].
  Future<DiveResyncOutcome> resync(
    String diveId, {
    Iterable<HandSetReviewChange> replaceHandSet = const [],
  }) async {
    DemoModeGate.instance.ensureNotDemo(DemoSealedFeature.diveComputerDownload);
    // The file is parsed outside the write, so the write checks the lookup
    // still holds: a clock repair or source change landing meanwhile (a
    // sync, another screen) makes it stale, and the dive is looked up again
    // rather than overwritten by a match to what came before.
    for (var attempt = 0; ; attempt++) {
      final lookup = await _finder.find(diveId);
      // On the dive's clock, so a whole-hour clock repair stays (#5523).
      final best = lookup.parsedDiveOnDiveClock;
      if (best == null) return DiveResyncOutcome.failure(lookup.failure);

      final result = await _writer.applyReimport(
        diveId: diveId,
        diveData: best,
        now: DateTime.now(),
        replaceHandSet: replaceHandSet,
        startSetByHand: lookup.startSetByHand,
        basis: lookup.basis,
      );
      if (result.stale && attempt < _staleLookupRetries) continue;
      if (!result.updated) {
        return DiveResyncOutcome.failure(result.skippedReason);
      }
      _scheduleRefresh([diveId]);
      return DiveResyncOutcome.success(
        profilePreserved: result.profilePreserved,
      );
    }
  }

  /// How many times a resync looks the dive up again after its lookup went
  /// stale before it gives up: a dive changing under every parse is still
  /// being edited, and is left to the diver to resync once it settles.
  static const _staleLookupRetries = 1;

  /// The values the diver set by hand that [resync] would replace, each with
  /// the file's value: the dive's (issue #4909), then its cylinders' (issue
  /// #5057). Reads the file as [resync] does and writes nothing. None when
  /// the file or the dive in it cannot be found: the resync itself then
  /// says why.
  Future<List<HandSetReviewChange>> previewHandSetChanges(String diveId) async {
    if (!await hasHandSetMarks(db, diveId) &&
        !await hasCylinderHandSetMarks(db, diveId) &&
        !await hasUnmarkedCorrections(db, diveId) &&
        !await _finder.startMayBeSetByHand(diveId)) {
      return const [];
    }
    final lookup = await _finder.find(diveId);
    final best = lookup.parsedDiveOnDiveClock;
    if (best == null) return const [];
    return _writer.previewHandSetChanges(
      diveId: diveId,
      diveData: best,
      startSetByHand: lookup.startSetByHand,
    );
  }
}
