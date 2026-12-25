part of 'app_database_migrations.dart';

/// The full pass's self-heal for the packed profile series, split out of
/// before_open.dart to keep it under the migration file size limit (issue
/// #6133).
extension BeforeOpenProfilePack on AppDatabase {
  Future<void> _packLegacyProfileRowsBackstop() async {
    // v182 backstop: re-assert the packed profile series tables, then
    // pack any dive that still has legacy rows and no series row. A
    // schema-version collision with a parallel branch skips the rung on
    // devices that took the other branch's number first, so this is the
    // self-heal for series tables a device would otherwise never build.
    // Cheap once packed (an indexed NOT EXISTS per legacy dive). v183
    // drops the legacy tables, and the packer no-ops once they are gone
    // (a missing table reports no columns, so neither side is packable),
    // which is what makes this safe to keep running afterwards. Note the
    // v183 rung packs for itself: beforeOpen runs after onUpgrade, so on
    // the upgrading open this call comes too late to feed the drop.
    // Best effort: the ladder's own call is where a packing failure is
    // visible and retried. Here a malformed legacy table, a series table
    // a parallel branch shaped differently, or a busy lock from the
    // second isolate must not turn into a database that cannot open.
    //
    // The schema assert is INSIDE the try for that reason, the way the
    // v182 and v183 rungs already place it. CREATE TABLE IF NOT EXISTS
    // is a no-op against an existing table of any shape, so the assert
    // goes on to CREATE INDEX ... (dive_id, is_primary): against a
    // series table lacking that column SQLite raises "no such column",
    // and outside the guard that throw failed the open on every launch
    // rather than the one self-heal it belongs to.
    try {
      await _assertProfileSeriesSchema();
      final report = await packLegacyProfileRows(this);
      if (report.failedDives > 0) {
        developer.log(
          'beforeOpen: ${report.failedDives} dive(s) could not be packed '
          'and stay in the legacy tables for a later open',
          name: 'AppDatabase',
        );
      }
      // v183 convergence: the rung skips its table drop when its own
      // pack threw, and a rung never runs twice, so without this the
      // legacy tables would survive forever on that database. Once a
      // later open's pack succeeds the samples are all in the series and
      // the tables can go. Gated on the stored version so a database
      // still below 183 (a migration fixture, or one caught mid-ladder)
      // keeps its tables until its own rung has run, and gated per table
      // on the matching series table existing, for the same reason the
      // rung is: a series table whose foreign-key parents are absent is
      // never created, and the pack over it moves nothing.
      //
      // Nested try so the log names the step that threw. A drop or purge
      // failure here is its own event, and it must not be reported as a
      // packing failure; a pack failure, by contrast, has to keep the
      // drop from running at all, which is why this sits INSIDE the
      // pack's try rather than beside it.
      try {
        if (await _storedSchemaVersion() >= 183) {
          // The purge is unconditional at 183, matching its own doc:
          // those rows describe two entities this build never exports
          // again, so they are dead whether or not the legacy tables
          // are still here. Gating it on the tables tied it to
          // something unrelated, and a device that crossed 183 through
          // a parallel branch's rung of the same number (which dropped
          // the tables itself) then kept them forever: sync_records
          // that can never be acknowledged, and tombstones riding
          // every base publish.
          if (await _legacySampleTablesPresent()) {
            await _dropPackedLegacySampleTables();
          }
          await _purgeLegacySampleBookkeeping();
        }
      } catch (e, stackTrace) {
        developer.log(
          'Backstop drop of the legacy sample tables failed; continuing',
          name: 'AppDatabase',
          error: e,
          stackTrace: stackTrace,
        );
      }
    } catch (e, stackTrace) {
      developer.log(
        'Backstop pack of legacy profile rows failed; continuing',
        name: 'AppDatabase',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }
}
