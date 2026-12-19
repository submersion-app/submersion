part of '../app_database_migrations.dart';

/// The rungs that take a database to schema version 454 and above.
///
/// New rungs are appended here. When this file nears 800 lines, give
/// it a closed range like its neighbours and start the next one.
///
/// A rung that rewrites stored values in place (not one that only adds
/// columns or copies them) lists the column in `changeLogRewrittenColumns`,
/// so a revert will not put back a value from before the rewrite.
extension RungsFromV454 on AppDatabase {
  Future<void> _rungsFromV454(
    Migrator m,
    int from,
    Future<void> Function() reportProgress,
  ) async {
    // v456 (issue #5844): diver_settings.marine_life_naming_level, its own
    // sync clock and the mark of a level carried over from an old
    // preference. Nullable, no backfill (each device adopts its own pref on
    // load), re-asserted in beforeOpen. The floor does not move. Numbered
    // 456: main holds 453 (#5851), and open #5737 claims 454 and #5738 and
    // #5850 455.
    if (from < 456) await _assertMarineLifeNamingLevelColumn();
    if (from < 456) await reportProgress();
  }
}
