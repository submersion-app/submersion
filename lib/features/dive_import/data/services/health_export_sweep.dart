import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_import/data/repositories/health_export_record_store.dart';
import 'package:submersion/features/dive_import/data/services/health_export_candidates.dart';
import 'package:submersion/features/dive_import/data/services/health_export_runner.dart';
import 'package:submersion/features/dive_import/domain/services/health_export_service.dart';

/// What one sweep did.
class HealthExportSweepResult {
  const HealthExportSweepResult({
    this.saved = 0,
    this.skipped = 0,
    this.failed = 0,
    this.removed = 0,
    this.notAllowed = false,
  });

  /// Dives saved to Apple Health.
  final int saved;

  /// Dives Health must not hold (an Apple Watch also recorded them).
  final int skipped;

  /// Dives Health refused, left for the next sweep.
  final int failed;

  /// Workouts deleted because their dive was.
  final int removed;

  /// Saving stopped because Submersion may not save workouts.
  final bool notAllowed;
}

/// Keeps Apple Health in step with the log (issue #2931): saves the bound
/// diver's dives that are new or changed since they were saved, from the
/// date the switch was turned on (or a backfill's start), and deletes the
/// workouts of dives that were deleted, here or on another device.
///
/// Never prompts for permission: a sweep runs in the background, so one
/// without it stops and says so. Never throws.
class HealthExportSweep {
  HealthExportSweep({
    required HealthExportService service,
    required HealthExportRunner runner,
    required HealthExportRecordStore records,
    required Future<List<HealthExportCandidate>> Function(
      String diverId,
      DateTime since,
    )
    loadCandidates,
    required Future<Set<String>> Function(Iterable<String> diveIds)
    existingDiveIds,
  }) : _service = service,
       _runner = runner,
       _records = records,
       _loadCandidates = loadCandidates,
       _existingDiveIds = existingDiveIds;

  static final _log = LoggerService.forClass(HealthExportSweep);

  final HealthExportService _service;
  final HealthExportRunner _runner;
  final HealthExportRecordStore _records;
  final Future<List<HealthExportCandidate>> Function(String, DateTime)
  _loadCandidates;
  final Future<Set<String>> Function(Iterable<String>) _existingDiveIds;

  /// Sweeps for [diverId]'s dives from [since] (a wall-clock-UTC value). With
  /// no diver, only deleted dives are taken out of Health. [onProgress] hears
  /// how many of the dives to save are done.
  Future<HealthExportSweepResult> run({
    String? diverId,
    DateTime? since,
    void Function(int done, int total)? onProgress,
  }) async {
    try {
      if (!await _service.isAvailable()) return const HealthExportSweepResult();
      final removed = await _removeDeleted();
      if (diverId == null || since == null) {
        return HealthExportSweepResult(removed: removed);
      }
      if (!await _service.canSave()) {
        return HealthExportSweepResult(removed: removed, notAllowed: true);
      }
      final records = _records.all();
      final due = [
        for (final c in await _loadCandidates(diverId, since))
          if ((records[c.id]?.syncVersion ?? -1) < c.syncVersion) c.id,
      ];
      var saved = 0, skipped = 0, failed = 0;
      onProgress?.call(0, due.length);
      for (final (index, id) in due.indexed) {
        switch (await _runner.exportDive(id, prompt: false)) {
          case HealthExportOutcome.saved || HealthExportOutcome.upToDate:
            saved++;
          case HealthExportOutcome.notExportable:
            skipped++;
          case HealthExportOutcome.denied:
            return HealthExportSweepResult(
              saved: saved,
              skipped: skipped,
              failed: failed,
              removed: removed,
              notAllowed: true,
            );
          case HealthExportOutcome.unavailable || HealthExportOutcome.failed:
            failed++;
        }
        onProgress?.call(index + 1, due.length);
      }
      return HealthExportSweepResult(
        saved: saved,
        skipped: skipped,
        failed: failed,
        removed: removed,
      );
    } catch (e, stackTrace) {
      _log.error('Apple Health sweep failed', error: e, stackTrace: stackTrace);
      return const HealthExportSweepResult();
    }
  }

  /// Deletes the workouts of saved dives that are no longer in the log. A
  /// delete Health refuses keeps its record, so the next sweep tries again.
  Future<int> _removeDeleted() async {
    final saved = _records.all().keys;
    if (saved.isEmpty) return 0;
    final existing = await _existingDiveIds(saved);
    var removed = 0;
    for (final id in saved.where((id) => !existing.contains(id)).toList()) {
      try {
        await _service.deleteWorkout(id);
        await _records.remove(id);
        removed++;
      } on HealthExportException catch (e) {
        _log.warning('Apple Health kept the workout of deleted dive $id: $e');
      }
    }
    return removed;
  }
}
