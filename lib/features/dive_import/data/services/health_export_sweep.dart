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

  /// Dives saved to Apple Health. Dives already saved at their current
  /// version are not counted.
  final int saved;

  /// Dives found to be ones Health must not hold, such as a dive with no
  /// length. Each is counted once per version.
  final int skipped;

  /// Dives Health refused, or that could not be read, left for the next
  /// sweep.
  final int failed;

  /// Workouts deleted because their dive was deleted, or became one Health
  /// must not hold.
  final int removed;

  /// Saving stopped because Submersion may not save workouts.
  final bool notAllowed;
}

/// Keeps Apple Health in step with the log (issue #2931): saves the bound
/// diver's dives that are new or changed since they were saved, from the
/// date the switch was turned on (or a backfill's start), and deletes the
/// workouts of dives that were deleted, here or on another device, or that
/// became dives Health must not hold (planned, a draft, merged with the
/// diver's Apple Watch recording).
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
  /// no diver (the switch is off) nothing is saved, but saved dives that were
  /// deleted, or that Health must no longer hold, are still taken out of
  /// Health. [onProgress] hears how many of the dives to save are done.
  Future<HealthExportSweepResult> run({
    String? diverId,
    DateTime? since,
    void Function(int done, int total)? onProgress,
  }) async {
    try {
      if (!await _service.isAvailable()) return const HealthExportSweepResult();
      return await _records.deferWrites(
        () => _sweep(diverId: diverId, since: since, onProgress: onProgress),
      );
    } catch (e, stackTrace) {
      _log.error('Apple Health sweep failed', error: e, stackTrace: stackTrace);
      return const HealthExportSweepResult();
    }
  }

  Future<HealthExportSweepResult> _sweep({
    required String? diverId,
    required DateTime? since,
    required void Function(int done, int total)? onProgress,
  }) async {
    final (:removed, :existing) = await _removeDeleted();
    if (diverId == null || since == null) {
      return _releaseUnheld(existing, removed: removed);
    }
    if (!await _service.canSave()) {
      return HealthExportSweepResult(removed: removed, notAllowed: true);
    }
    final candidates = await _loadCandidates(diverId, since);
    final candidateIds = {for (final c in candidates) c.id};
    final due = [
      for (final c in candidates)
        if (_isDue(c)) c.id,
      // Saved dives no longer listed: each is checked, and its workout
      // deleted if Health must no longer hold it, as for a dive now another
      // diver's.
      for (final id in _records.all().keys)
        if (existing.contains(id) && !candidateIds.contains(id)) id,
    ];
    var saved = 0, skipped = 0, failed = 0, dropped = 0;
    HealthExportSweepResult result({bool notAllowed = false}) =>
        HealthExportSweepResult(
          saved: saved,
          skipped: skipped,
          failed: failed,
          removed: removed + dropped,
          notAllowed: notAllowed,
        );
    onProgress?.call(0, due.length);
    for (final (index, id) in due.indexed) {
      switch (await _runner.exportDive(id, diverId: diverId, prompt: false)) {
        case HealthExportOutcome.saved:
          saved++;
        case HealthExportOutcome.upToDate:
          break;
        case HealthExportOutcome.notExportable:
          skipped++;
        case HealthExportOutcome.removed:
          dropped++;
        case HealthExportOutcome.denied:
          return result(notAllowed: true);
        case HealthExportOutcome.unavailable || HealthExportOutcome.failed:
          failed++;
      }
      onProgress?.call(index + 1, due.length);
    }
    return result();
  }

  /// With the switch off: checks each saved dive still in the log, and
  /// deletes the workout of any Health must no longer hold. A denial stops
  /// the sweep, as it would a save.
  Future<HealthExportSweepResult> _releaseUnheld(
    Set<String> existing, {
    required int removed,
  }) async {
    var dropped = 0, failed = 0;
    for (final id in _records.all().keys.where(existing.contains).toList()) {
      switch (await _runner.releaseIfUnheld(id)) {
        case HealthExportOutcome.removed:
          dropped++;
        case HealthExportOutcome.denied:
          return HealthExportSweepResult(
            removed: removed + dropped,
            failed: failed,
            notAllowed: true,
          );
        case HealthExportOutcome.unavailable || HealthExportOutcome.failed:
          failed++;
        case HealthExportOutcome.saved ||
            HealthExportOutcome.upToDate ||
            HealthExportOutcome.notExportable:
          break;
      }
    }
    return HealthExportSweepResult(removed: removed + dropped, failed: failed);
  }

  /// Whether [candidate] changed since it was saved, or since it was found
  /// to be a dive Health must not hold.
  bool _isDue(HealthExportCandidate candidate) {
    final version = candidate.syncVersion;
    return (_records.recordFor(candidate.id)?.syncVersion ?? -1) < version &&
        (_records.skippedVersion(candidate.id) ?? -1) < version;
  }

  /// Deletes the workouts of saved dives that are no longer in the log, and
  /// says which saved dives still are. A delete Health refuses keeps its
  /// record, so the next sweep tries again.
  Future<({int removed, Set<String> existing})> _removeDeleted() async {
    final saved = _records.all().keys.toList();
    if (saved.isEmpty) return (removed: 0, existing: const <String>{});
    final existing = await _existingDiveIds(saved);
    var removed = 0;
    for (final id in saved.where((id) => !existing.contains(id))) {
      try {
        await _service.deleteWorkout(id);
        await _records.remove(id);
        removed++;
      } on HealthExportException catch (e) {
        _log.warning('Apple Health kept the workout of deleted dive $id: $e');
      }
    }
    return (removed: removed, existing: existing);
  }
}
