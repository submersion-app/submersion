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

  /// The database the rows go to. Another may be the open one by the time
  /// the debt is settled.
  final AppDatabase database;
  bool _closed = false;

  /// Marks [db] before the first row arrives. Never throws: rows must arrive
  /// whether or not the mark could be written.
  static Future<RepairDebt> begin(AppDatabase db) async {
    final debt = RepairDebt._(db);
    _open[db] = (_open[db] ?? 0) + 1;
    try {
      await OpenCheckStore.setRepairsOwed(db, true);
    } catch (error, stackTrace) {
      _log.warning(
        'Could not mark repairs as owed',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return debt;
  }

  /// Runs the data repairs, then closes this debt. Never throws.
  Future<void> settle() async {
    if (_closed) return;
    var repaired = false;
    try {
      repaired = (await runDataRepairs(database)).failures == 0;
    } catch (error, stackTrace) {
      _log.warning(
        'Could not repair the rows that arrived; the next open will',
        error: error,
        stackTrace: stackTrace,
      );
    }
    await close(repaired: repaired);
  }

  /// Closes this debt, whose holder ran the data repairs itself. The mark
  /// goes if they all succeeded ([repaired]) and no other debt is open on
  /// this database. Never throws.
  Future<void> close({required bool repaired}) async {
    if (_closed) return;
    abandon();
    if (!repaired || _open[database] != 0) return;
    try {
      await OpenCheckStore.setRepairsOwed(database, false);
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
