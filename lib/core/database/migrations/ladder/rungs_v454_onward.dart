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

    // v457: connected_accounts.provider_account_id, the provider's own id
    // for the account a row signed in to (a Dropbox account_id), so a
    // sign-in is checked by account rather than by email. Additive and
    // nullable, no backfill here (DropboxAccountIdBackfill records it while
    // a token works: after a completed sync, or at launch on a device with
    // no sync backend); re-asserted in beforeOpen through
    // _assertConnectedAccountsSchema. The floor does not move. Renumbered
    // from 450, 453 and then 455 as main passed them (#5836, #5853, #5844):
    // a database past a rung never runs it. Numbered 457: open #5737 claims
    // 454 and #5738 455.
    if (from < 457) await _assertConnectedAccountsSchema();
    if (from < 457) await reportProgress();

    // v458 (issue #5735): VDST's own course list. more_agencies_refresher
    // loses 'vdst', now covered by vdst_refresher, and the built-in
    // specialty currency rules gain VDST's rebreather, cavern and
    // decompression courses. Built-in rules' scopes; the floor does not
    // move. Renumbered from 455 when main passed it (#5844, #5850): a
    // database past a rung never runs it.
    if (from < 458) await _applyVdstCourseListToCurrencyRules();
    if (from < 458) await reportProgress();
  }
}
