part of 'app_database_migrations.dart';

/// Decides, at every open, whether the full pass has to run (issue #6053).
///
/// The pass is over a thousand statements that find nothing on a healthy
/// database. It runs when the ladder just created or upgraded the file, when
/// the structure is not what this build expects (a restore, a sync adoption,
/// a parallel branch's version collision), when this build has not been over
/// the file yet, and when data repairs are owed. Everything a healthy
/// database needs at every open is below.
extension BeforeOpenDecision on AppDatabase {
  /// Whether this connection's open ran the full pass.
  bool get ranFullPass => _migrationOutcome.ranFullPass;

  Future<void> _beforeOpen(OpeningDetails details) async {
    if (await _needsFullPass(details)) {
      _migrationOutcome.ranFullPass = true;
      final repaired = await runFullPass();
      await _settleFullPass(repaired);
      return;
    }
    // The pass switches this on part way through, after the rebuilds that
    // need it off. Without the pass there is nothing to wait for.
    await customStatement('PRAGMA foreign_keys = ON');
    await _seedBuiltInLists();
    await _assertChangeLog(); // always last
  }

  /// Everything the open can put right, whatever the state of the file, and
  /// what its data repairs corrected. For the open itself and for Repair
  /// database.
  ///
  /// Its rebuilds need foreign keys off when it starts and no transaction
  /// around it; it switches them on part way through.
  Future<DataRepairCounts> runFullPass() async {
    _repaired = const DataRepairCounts();
    await _runFullPass();
    return _repaired;
  }

  Future<bool> _needsFullPass(OpeningDetails details) async {
    if (details.wasCreated || details.hadUpgrade) return true;
    try {
      if ((await findStructureDifferences(this)).isNotEmpty) return true;
      // The stamp and the owed mark can wait for the app's own open. The
      // background isolate has seconds, and another process is likely to be
      // writing.
      if (headless) return false;
      final (:stamp, :repairsOwed) = await OpenCheckStore.read(this);
      return repairsOwed || stamp != openStampFor(this);
    } catch (error, stackTrace) {
      developer.log(
        'Could not check whether the full open pass is needed; running it',
        name: 'AppDatabase',
        error: error,
        stackTrace: stackTrace,
      );
      return true;
    }
  }

  /// Remembers the pass that just ran, unless the structure still differs:
  /// then the next open tries again, as every open once did.
  Future<void> _settleFullPass(DataRepairCounts repaired) async {
    if (headless) return;
    try {
      final left = await findStructureDifferences(this);
      if (left.isNotEmpty) {
        developer.log(
          'The structure still differs after the full open pass '
          '(${left.length}): ${left.take(20).join(', ')}',
          name: 'AppDatabase',
        );
        return;
      }
      await OpenCheckStore.saveStamp(this, openStampFor(this));
      await OpenCheckStore.setRepairsOwed(this, repaired.failures > 0);
    } catch (error, stackTrace) {
      developer.log(
        'Could not remember the full open pass; the next open repeats it',
        name: 'AppDatabase',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// The built-in lists, put back at every open. They are identical on every
  /// device and cannot be deleted, yet a sync adoption clears their tables
  /// and refills them from a payload that leaves built-ins out, and a library
  /// copied from such a device carries the hole with it. INSERT OR IGNORE, so
  /// nothing a diver changed is overwritten.
  Future<void> _seedBuiltInLists() async {
    await customStatement(kSeedBuiltInDiveTypesSql);
    await customStatement(kSeedBuiltInDiveRolesSql);
    await customStatement(kSeedBuiltInServiceKindsSql);
    await _assertServiceCategoryColumn(); // the built-in kinds' categories
    await customStatement(kSeedBuiltInCurrencyRulesSql);
    await customStatement(kSeedBuiltInSiteTypesSql);
    await _seedBuiltInPreDiveTemplates();
  }
}
