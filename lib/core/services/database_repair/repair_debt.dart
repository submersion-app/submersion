import 'dart:async';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/open_check/open_check_store.dart';
import 'package:submersion/core/services/logger_service.dart';

/// Repairs owed for rows that are arriving from outside this build: a file
/// import, a download, a sync, an adoption (issue #6053).
///
/// A healthy launch skips the open pass that used to repair such rows, so
/// whoever brings them settles the debt when they are in. The mark in the
/// database is for a process that dies before that: the next open finds it
/// and runs the full pass.
class RepairDebt {
  RepairDebt._(this.database);

  static final _log = LoggerService.forClass(RepairDebt);

  /// How many debts are open on each database of this process.
  static final _open = Expando<int>('open repair debts');

  /// How many debts were ever opened on each database of this process, so
  /// that a settling debt notices one that came, even if it is gone again.
  static final _begun = Expando<int>('repair debts begun');

  /// Completed when the next debt on a database closes.
  static final _closing = Expando<Completer<void>>('repair debt closing');

  /// The database the rows go to. Another may be the open one by the time
  /// the debt is settled.
  final AppDatabase database;
  bool _closed = false;

  /// What [_begun] read when the repairs that settle this debt started. A
  /// debt begun after that has rows they may not have seen.
  int? _covered;

  /// Marks [db] before the first row arrives. Never throws: rows must arrive
  /// whether or not the mark could be written.
  static Future<RepairDebt> begin(AppDatabase db) async {
    final debt = RepairDebt.open(db);
    await debt.mark();
    return debt;
  }

  /// A debt with nothing owed yet, for a holder that has work to do before
  /// its first change. It calls [mark] ahead of that change.
  factory RepairDebt.open(AppDatabase db) {
    _open[db] = (_open[db] ?? 0) + 1;
    _begun[db] = (_begun[db] ?? 0) + 1;
    return RepairDebt._(db);
  }

  /// Marks the database, so that the next open repairs if this never closes.
  /// Never throws.
  Future<void> mark() async {
    try {
      await OpenCheckStore.setRepairsOwed(database, true);
    } catch (error, stackTrace) {
      _log.warning(
        'Could not mark repairs as owed',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Runs the data repairs, then closes this debt. Never throws.
  ///
  /// They go over the whole library, so not while another debt is open: its
  /// holder may be half way through a dive, whose samples are in and whose
  /// data source is not, and a repair would give that dive a source beside
  /// the one about to be written. The last debt open repairs for them all.
  Future<void> settle() async {
    while (!_closed && _open[database] == 1) {
      final begun = _covered = _begun[database];
      bool undisturbed() => _begun[database] == begun;
      var repaired = false;
      try {
        final counts = await runDataRepairs(database, goOn: undisturbed);
        repaired = counts.failures == 0;
      } catch (error, stackTrace) {
        _log.warning(
          'Could not repair the rows that arrived; the next open will',
          error: error,
          stackTrace: stackTrace,
        );
      }
      // One that came and went meanwhile left its rows to this debt.
      if (undisturbed()) return close(repaired: repaired);
    }
    abandon();
  }

  /// Runs [body] with the database to itself, once this is the only debt open:
  /// the holder of another may be half way through a dive (see [settle]). One
  /// that begins after that has to wait for [body] before its first write.
  /// Calls [onWait] each time it has to wait for another debt to close.
  ///
  /// [prepare] runs just before, also with no other debt open but without
  /// holding the database, which its work may take too long for. If one began
  /// since, whose rows [prepare] may have missed, it runs again. When it
  /// returns false, [body] does not run and this returns false too.
  Future<bool> runAlone(
    Future<void> Function() body, {
    Future<bool> Function()? prepare,
    void Function()? onWait,
  }) async {
    while (true) {
      while (_open[database] != 1) {
        onWait?.call();
        await (_closing[database] ??= Completer<void>()).future;
      }
      final begun = _begun[database];
      if (prepare != null && !await prepare()) return false;
      final ran = await database.exclusively(() async {
        // Another can have begun during [prepare] or this wait.
        if (_open[database] != 1 || _begun[database] != begun) return false;
        _covered = begun;
        await body();
        return true;
      });
      if (ran) return true;
    }
  }

  /// Closes this debt, whose holder ran the data repairs itself. The mark
  /// goes if they all succeeded ([repaired]), no other debt is open on this
  /// database and none came since they started. Never throws.
  Future<void> close({required bool repaired}) async {
    if (_closed) return;
    final covered = _covered ?? _begun[database];
    abandon();
    if (!repaired) return;
    try {
      // Asked inside the transaction: a write already waiting for the
      // database goes first, and can leave a debt of its own.
      await database.transaction(() async {
        if (_open[database] != 0 || _begun[database] != covered) return;
        await OpenCheckStore.setRepairsOwed(database, false);
      });
    } catch (error, stackTrace) {
      _log.warning(
        'Could not clear the repairs owed; the next open repeats them',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Closes this debt and leaves the mark, so the next open repairs.
  void abandon() {
    if (_closed) return;
    _closed = true;
    _open[database] = _open[database]! - 1;
    _closing[database]?.complete();
    _closing[database] = null;
  }

  /// For a single write too small to go over the whole library after, or a
  /// repair that failed: the next open does it. Never throws.
  static Future<void> leaveToNextOpen(AppDatabase db) async =>
      (await begin(db)).abandon();

  /// Runs [body], which brings rows into [db], and settles whether or not it
  /// succeeds: a failed import can have written half of them.
  static Future<T> guard<T>(AppDatabase? db, Future<T> Function() body) async {
    if (db == null) return body();
    final debt = await begin(db);
    try {
      return await body();
    } finally {
      await debt.settle();
    }
  }
}
