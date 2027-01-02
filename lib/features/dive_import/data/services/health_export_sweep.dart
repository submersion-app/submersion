import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_import/data/repositories/health_export_record_store.dart';
import 'package:submersion/features/dive_import/data/services/dive_export_facts.dart';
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
    required Future<Map<String, DiveExportFacts>> Function(
      Iterable<String> diveIds,
    )
    loadSavedFacts,
  }) : _service = service,
       _runner = runner,
       _records = records,
       _loadCandidates = loadCandidates,
       _loadSavedFacts = loadSavedFacts;

  static final _log = LoggerService.forClass(HealthExportSweep);

  final HealthExportService _service;
  final HealthExportRunner _runner;
  final HealthExportRecordStore _records;
  final Future<List<HealthExportCandidate>> Function(String, DateTime)
  _loadCandidates;

  /// The facts of the saved dives still in the log, in one batched read,
  /// so a sweep hands the runner only the saved dives that changed.
  final Future<Map<String, DiveExportFacts>> Function(Iterable<String>)
  _loadSavedFacts;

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
    final (:removed, saved: savedFacts) = await _removeDeleted();
    if (diverId == null || since == null) {
      return _releaseUnheld(savedFacts, removed: removed);
    }
    if (!await _service.canSave()) {
      return HealthExportSweepResult(removed: removed, notAllowed: true);
    }
    final candidates = await _loadCandidates(diverId, since);
    final candidateIds = {for (final c in candidates) c.id};
    final canSaveEnergy = await _service.canSaveEnergy();
    final due = [
      for (final c in candidates)
        if (_isDue(c) ||
            _isEnergyDue(c.id, savedFacts[c.id], canSaveEnergy: canSaveEnergy))
          c.id,
      // Saved dives no longer listed that changed since they were saved:
      // each is checked, and its workout deleted if Health must no longer
      // hold it, as for a dive now another diver's. One whose calories
      // changed is saved again, as an edited dive is.
      for (final MapEntry(key: id, value: facts) in savedFacts.entries)
        if (!candidateIds.contains(id) &&
            (_changed(id, facts, diverId) ||
                _isEnergyDue(id, facts, canSaveEnergy: canSaveEnergy)))
          id,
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

  /// With the switch off: checks each saved dive that changed since it was
  /// saved, and deletes the workout of any Health must no longer hold. A
  /// denial stops the sweep, as it would a save.
  Future<HealthExportSweepResult> _releaseUnheld(
    Map<String, DiveExportFacts> saved, {
    required int removed,
  }) async {
    var dropped = 0, failed = 0;
    final changed = [
      for (final MapEntry(key: id, value: facts) in saved.entries)
        if (_changed(id, facts, null)) id,
    ];
    for (final id in changed) {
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

  /// Whether saved dive [id], described by [facts], may no longer be what
  /// Health holds: edited since, now recorded by an Apple Watch, or now
  /// another diver's than [diverId] (else than the diver it was saved for).
  bool _changed(String id, DiveExportFacts facts, String? diverId) {
    final record = _records.recordFor(id);
    if (record == null) return false;
    final owner = diverId ?? record.diverId;
    return facts.syncVersion > record.syncVersion ||
        facts.recordedByAppleWatch ||
        facts.energyRevision == 'external' ||
        (owner != null && facts.diverId != owner);
  }

  /// Whether saved dive [id], described by [facts], needs its calories
  /// looked at again. Asked only with the switch on: off, nothing is saved.
  bool _isEnergyDue(
    String id,
    DiveExportFacts? facts, {
    required bool canSaveEnergy,
  }) =>
      facts != null &&
      (_records
              .recordFor(id)
              ?.isEnergyDue(
                facts.energyRevision,
                canSaveEnergy: canSaveEnergy,
              ) ??
          false);

  /// Whether [candidate] changed since it was saved, or since it was found
  /// to be a dive Health must not hold.
  bool _isDue(HealthExportCandidate candidate) {
    final version = candidate.syncVersion;
    return (_records.recordFor(candidate.id)?.syncVersion ?? -1) < version &&
        (_records.skippedVersion(candidate.id) ?? -1) < version;
  }

  /// Deletes the workouts of saved dives that are no longer in the log, and
  /// answers the facts of those that still are. A delete Health refuses
  /// keeps its record, so the next sweep tries again.
  Future<({int removed, Map<String, DiveExportFacts> saved})>
  _removeDeleted() async {
    final records = _records.all();
    final ids = records.keys.toList();
    if (ids.isEmpty) {
      return (removed: 0, saved: const <String, DiveExportFacts>{});
    }
    final saved = await _loadSavedFacts(ids);
    var removed = 0;
    for (final id in ids.where((id) => !saved.containsKey(id))) {
      try {
        await _service.deleteWorkout(
          id,
          mayHoldEnergy: records[id]!.mayHoldEnergy,
        );
        await _records.remove(id);
        removed++;
      } on HealthExportException catch (e) {
        _log.warning('Apple Health kept the workout of deleted dive $id: $e');
      }
    }
    return (removed: removed, saved: saved);
  }
}
