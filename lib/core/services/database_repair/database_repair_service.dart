import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/data_repairs.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/open_check/expected_structure.dart';
import 'package:submersion/core/database/open_check/open_check_store.dart';
import 'package:submersion/core/database/open_check/structure_check.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_repair/peer_row_repairs.dart';
import 'package:submersion/core/services/database_repair/repair_debt.dart';
import 'package:submersion/core/services/logger_service.dart';

/// What Repair database does, in order.
enum RepairStep { file, backup, structure, diveDetails, computers }

enum RepairStepState { waiting, running, done, failed, skipped }

class RepairStepResult {
  const RepairStepResult(
    this.step, {
    this.state = RepairStepState.waiting,
    this.corrected = 0,
  });

  final RepairStep step;
  final RepairStepState state;

  /// How many things it put right. A failed step can have put some right.
  final int corrected;

  RepairStepResult copyWith({RepairStepState? state, int? corrected}) =>
      RepairStepResult(
        step,
        state: state ?? this.state,
        corrected: corrected ?? this.corrected,
      );
}

/// Where a repair stands, or how it ended: one result per [RepairStep].
class RepairReport {
  const RepairReport(this.steps);

  factory RepairReport.waiting() => RepairReport({
    for (final step in RepairStep.values) step: RepairStepResult(step),
  });

  final Map<RepairStep, RepairStepResult> steps;

  bool get allDone =>
      steps.values.every((step) => step.state == RepairStepState.done);

  /// Every step ran and none had anything to put right.
  bool get foundNothing =>
      allDone && steps.values.every((step) => step.corrected == 0);

  /// Every step that has not ended has failed.
  RepairReport failRest() => RepairReport(
    Map.unmodifiable({
      for (final MapEntry(:key, :value) in steps.entries)
        key: switch (value.state) {
          RepairStepState.waiting || RepairStepState.running => value.copyWith(
            state: RepairStepState.failed,
          ),
          _ => value,
        },
    }),
  );

  RepairReport _with(RepairStepResult result) =>
      RepairReport(Map.unmodifiable({...steps, result.step: result}));

  /// Every step still waiting is not going to run.
  RepairReport _stopped() => RepairReport(
    Map.unmodifiable({
      for (final MapEntry(:key, :value) in steps.entries)
        key: value.state == RepairStepState.waiting
            ? value.copyWith(state: RepairStepState.skipped)
            : value,
    }),
  );
}

/// Settings > Data > Data tools > Repair database (issue #6053): checks the
/// file, backs it up, then runs every repair the app has over the whole
/// library, the ones launch skips on a healthy database included.
///
/// Left out, since they would undo a choice the diver made:
/// `ComputerGearDiveHeal`, which puts a computer back on dives it was taken
/// off, and the clears of cylinder names equal to a transmitter's label and of
/// dive values equal to the site's.
class DatabaseRepairService {
  DatabaseRepairService({
    required AppDatabase db,
    required SyncRepository sync,
    required Future<void> Function() backup,
  }) : _db = db,
       _sync = sync,
       _backup = backup;

  static final _log = LoggerService.forClass(DatabaseRepairService);

  final AppDatabase _db;
  final SyncRepository _sync;
  final Future<void> Function() _backup;

  /// Runs the steps in order, telling [onProgress] each time one starts or
  /// ends. Damage, or a backup that fails, stops it with nothing changed; a
  /// later step that fails does not stop the ones after it. Never throws.
  Future<RepairReport> run({
    void Function(RepairReport progress)? onProgress,
  }) async {
    final progress = _Progress(onProgress);

    // Before the backup: a damaged file is backed up as a raw copy, which
    // retention then keeps in place of a healthy one.
    if (!await progress.run(RepairStep.file, _checkFile)) {
      return progress.stop();
    }

    final debt = RepairDebt.open(_db);
    try {
      // Nothing else in the app writes between the steps: foreign keys are
      // off during the pass, and an import or download must not be half way
      // through a dive. The background isolate has its own connection,
      // which is why every repair also runs in a transaction.
      final backedUp = await debt.runAlone(
        () async {
          await debt.mark();
          await ChangeLogScope.run(
            _db,
            source: ChangeLogSource.system,
            label: ChangeLogLabels.databaseRepair,
            lease: kChangeLogLongLease,
            body: () => _repair(progress),
          );
        },
        // Once the dives of a running download are in, and again if more
        // arrive meanwhile: restoring it must not lose them. It can upload a
        // copy, too long to keep the database from everything else.
        prepare: () => progress.run(RepairStep.backup, () async {
          await _backup();
          return 0;
        }),
        // A sync or an import can take long to end, and the page cannot be
        // left meanwhile, so it has to show a step that is running.
        onWait: () => progress.start(RepairStep.backup),
      );
      if (!backedUp) {
        debt.abandon();
        return progress.stop();
      }
    } catch (error, stackTrace) {
      _log.error(
        'Repair database could not finish',
        error: error,
        stackTrace: stackTrace,
      );
      progress.failRest();
    }
    final report = progress.report;
    await debt.close(repaired: report.allDone);
    if (report.allDone) await _rememberPass();
    _db.notifyUpdates({
      for (final table in _db.allTables) TableUpdate.onTable(table),
    });
    return report;
  }

  Future<int> _checkFile() async {
    final rows = await _db.customSelect('PRAGMA quick_check').get();
    final problems = [
      for (final row in rows)
        if (row.data.values.first != 'ok') row.data.values.first,
    ];
    if (problems.isNotEmpty) {
      throw StateError('Damaged database: ${problems.take(5).join('; ')}');
    }
    return 0;
  }

  Future<void> _repair(_Progress progress) async {
    var pass = const DataRepairCounts();
    await progress.run(RepairStep.structure, () async {
      final before = (await findStructureDifferences(_db)).length;
      // Its rebuilds need foreign keys off when it starts.
      await _db.customStatement('PRAGMA foreign_keys = OFF');
      try {
        pass = await _db.runFullPass();
      } finally {
        await _db.customStatement('PRAGMA foreign_keys = ON');
      }
      final left = await findStructureDifferences(_db);
      final corrected = before - left.length;
      // An old sample table still here is kept on purpose, and no repair can
      // change that.
      final unresolved = [
        for (final difference in left)
          if (!kLegacySampleTables.contains(difference.name)) difference,
      ];
      if (unresolved.isNotEmpty) {
        throw _PartlyDone(
          corrected < 0 ? 0 : corrected,
          'Still different: ${unresolved.take(20).join(', ')}',
        );
      }
      return corrected < 0 ? 0 : corrected;
    });

    await progress.run(RepairStep.diveDetails, () async {
      final result = await runPeerRowRepairs(_db, _sync, onRequest: true);
      final corrected = pass.dives + pass.internal + result.corrected;
      if (result.failures.isNotEmpty) {
        throw _PartlyDone(corrected, result.failures.first);
      }
      return corrected;
    });

    await progress.run(RepairStep.computers, () async {
      // Again after the pass: the dive details can bring back a shape these
      // look for, and the pass hides a repair of its own that failed.
      final repaired = await runDataRepairs(_db);
      progress.addTo(
        RepairStep.diveDetails,
        repaired.dives + repaired.internal,
      );
      final corrected = pass.computers + repaired.computers;
      if (repaired.failures > 0) {
        throw _PartlyDone(corrected, '${repaired.failures} repairs failed');
      }
      return corrected;
    });
  }

  /// This was a full pass, so the next open need not make one.
  Future<void> _rememberPass() async {
    try {
      await OpenCheckStore.saveStamp(_db, openStampFor(_db));
    } catch (error, stackTrace) {
      _log.warning(
        'Could not remember the repair; the next open repeats the pass',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }
}

/// A step that put [corrected] things right and could not do the rest.
class _PartlyDone implements Exception {
  const _PartlyDone(this.corrected, this.reason);

  final int corrected;
  final Object reason;

  @override
  String toString() => '$reason';
}

/// The report as it grows.
class _Progress {
  _Progress(this._onProgress);

  final void Function(RepairReport progress)? _onProgress;
  RepairReport report = RepairReport.waiting();

  /// Shows [step] as running, ahead of the [run] that does it.
  void start(RepairStep step) =>
      _set(RepairStepResult(step, state: RepairStepState.running));

  /// Runs [body], which returns how many things it corrected, as [step];
  /// true when it did all of it.
  Future<bool> run(RepairStep step, Future<int> Function() body) async {
    start(step);
    try {
      final corrected = await body();
      _set(
        RepairStepResult(
          step,
          state: RepairStepState.done,
          corrected: corrected,
        ),
      );
      return true;
    } catch (error, stackTrace) {
      DatabaseRepairService._log.error(
        'Repair step ${step.name} failed',
        error: error,
        stackTrace: stackTrace,
      );
      _set(
        RepairStepResult(
          step,
          state: RepairStepState.failed,
          corrected: error is _PartlyDone ? error.corrected : 0,
        ),
      );
      return false;
    }
  }

  void addTo(RepairStep step, int corrected) {
    if (corrected == 0) return;
    final result = report.steps[step]!;
    _set(result.copyWith(corrected: result.corrected + corrected));
  }

  RepairReport stop() {
    report = report._stopped();
    _onProgress?.call(report);
    return report;
  }

  /// Marks every step that has not ended as failed.
  void failRest() {
    report = report.failRest();
    _onProgress?.call(report);
  }

  void _set(RepairStepResult result) {
    report = report._with(result);
    _onProgress?.call(report);
  }
}
