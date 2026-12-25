/// What launch remembers about the last full check (issue #6053).
library;

// Table classes are pure drift DSL. build_runner reads the column
// getter bodies to generate the `$<Table>Table` subclasses, whose
// fields override the getters, so the bodies never run and no test
// can cover them.
// coverage:ignore-file

import 'package:drift/drift.dart';

/// One row, id 1: which build last ran the full open pass over this file, and
/// whether data repairs are still owed. Read and written through
/// `OpenCheckStore`.
///
/// Device-local and never synced. No column is named `hlc` on purpose: the
/// sync registration guard treats any such table as synced.
@DataClassName('OpenCheckRow')
class OpenCheck extends Table {
  @override
  String get tableName => 'open_check';

  IntColumn get id => integer()();

  /// `openStampFor` of the build whose full pass last left the structure as
  /// expected; null when none did.
  TextColumn get stamp => text().nullable()();

  /// When [stamp] was saved, in epoch milliseconds.
  IntColumn get checkedAt => integer().nullable()();

  /// Rows may have arrived that the data repairs have not seen.
  BoolColumn get repairsOwed => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}
