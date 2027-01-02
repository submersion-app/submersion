/// A diver's saved views of the Insights map (issue #6431).
library;

// Table classes are pure drift DSL. build_runner reads the column
// getter bodies to generate the `$<Table>Table` subclasses, whose
// fields override the getters, so the bodies never run and no test
// can cover them.
// coverage:ignore-file

import 'package:drift/drift.dart';

import 'package:submersion/core/database/tables/diver_tables.dart';

/// Named setups of the Insights map (v880): the layers that are on, their
/// options, the time range and, when the diver asked for it, where the map
/// was looking. One row per view, per diver, synced like saved Connections
/// maps.
///
/// `config` is one JSON object. Layers, options and keys a build does not
/// know are skipped when it applies a view, and a rename leaves `config`
/// alone, so a view written by a newer build is never damaged by an older
/// one.
@DataClassName('InsightsMapViewRow')
class InsightsMapViews extends Table {
  TextColumn get id => text()();
  TextColumn get diverId =>
      text().references(Divers, #id, onDelete: KeyAction.cascade)();
  TextColumn get name => text()();
  TextColumn get config => text()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// This row's own clock, stamped when it is marked pending.
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
