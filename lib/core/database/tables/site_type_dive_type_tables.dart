// The diver's edits to which dive types a site type adds.
//
// Declared here rather than in database.dart so drift_dev resolves a small
// library per column during code generation (issue #2502).

import 'package:drift/drift.dart';

import 'package:submersion/core/database/tables/diver_tables.dart';

/// A diver's choice for one site type and dive type pair (v422, issue
/// #2026). A site type adds the dive types whose names match its own; a
/// [linked] row adds the pair and an unlinked row leaves it out. A row is
/// written once the diver changes the pair from the name match and is kept
/// after, even when changed back to agree. Neither id has a foreign key: built-ins are
/// referenced by slug, as in `site_site_types`. The diver cascades. One row
/// per (diver, site type, dive type); sync settles two devices' copies of a
/// pair by that key.
@DataClassName('SiteTypeDiveTypeRow')
class SiteTypeDiveTypes extends Table {
  // coverage:ignore-start
  TextColumn get id => text()();
  TextColumn get diverId =>
      text().references(Divers, #id, onDelete: KeyAction.cascade)();
  TextColumn get siteTypeId => text()();
  TextColumn get diveTypeId => text()();

  /// True adds the pair, false switches a name match off.
  BoolColumn get linked => boolean().withDefault(const Constant(true))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution.
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  /// Leads with the diver: every read is "this diver's mapping".
  @override
  List<Set<Column>> get uniqueKeys => [
    {diverId, siteTypeId, diveTypeId},
  ];
  // coverage:ignore-end
}
