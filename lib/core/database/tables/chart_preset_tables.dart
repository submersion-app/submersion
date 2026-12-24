/// A diver's named dive profile chart presets (issue #5504).
library;

// Table classes are pure drift DSL. build_runner reads the column
// getter bodies to generate the `$<Table>Table` subclasses, whose
// fields override the getters, so the bodies never run and no test
// can cover them.
// coverage:ignore-file

import 'package:drift/drift.dart';

import 'package:submersion/core/database/tables/diver_tables.dart';

/// Named dive profile chart presets (v620): which lines a chart draws, and
/// the rule that picks the preset for a dive. One row per preset, per
/// diver, synced like saved Connections maps. The Default preset has no
/// row: it is the default columns of `diver_settings`.
///
/// `config` is one JSON object holding the switches, the right axis metric
/// and the rule. A switch it does not hold reads as the app's built-in
/// value, and keys a build does not know are kept when it rewrites the
/// object, so a preset written by a newer build is never damaged by an
/// older one.
@DataClassName('ChartPresetRow')
class ChartPresets extends Table {
  TextColumn get id => text()();
  TextColumn get diverId =>
      text().references(Divers, #id, onDelete: KeyAction.cascade)();
  TextColumn get name => text()();
  TextColumn get config => text()();

  /// The preset's place in the diver's list, which is also the order rules
  /// are tried in.
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// This row's own clock, stamped when it is marked pending.
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
