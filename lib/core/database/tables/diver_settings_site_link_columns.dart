/// The automatic site link columns of `DiverSettings`, kept in a mixin so
/// `diver_settings_tables.dart` stays under the 800-line guard of
/// `database_table_libraries_test.dart`.
library;

// Table columns are pure drift DSL. build_runner reads the column getter
// bodies to generate the `$<Table>Table` subclasses, whose fields override
// the getters, so the bodies never run and no test can cover them.
// coverage:ignore-file

import 'package:drift/drift.dart';

/// Whether a dive computer download links its new dives to the nearest own
/// site, and whether it may use the phone's position for it (v551, issue
/// #5967).
mixin DiverSettingsSiteLinkColumns on Table {
  /// Link a download's new dives to the nearest own site.
  BoolColumn get autoAssignSiteOnDownload =>
      boolean().withDefault(const Constant(true))();

  /// The automatic site link may use the phone's position.
  BoolColumn get usePhoneLocationForSite =>
      boolean().withDefault(const Constant(true))();
}
