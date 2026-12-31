/// Timestamped hand-entered cylinder pressure facts captured outside a dive.
library;

// Table classes are pure drift DSL; the generated table subclass overrides
// these getters, so their bodies do not execute in the app or in tests.
// coverage:ignore-file

import 'package:drift/drift.dart';

import 'package:submersion/core/database/tables/dive_tables.dart';
import 'package:submersion/core/database/tables/diver_tables.dart';

/// A pressure observation is a fact at a moment, not a pressure trace.
///
/// The optional dive/tank fields are allocations made later. Quick capture
/// deliberately leaves them null so a diver never needs a draft or inventory.
@DataClassName('ManualPressureObservationRow')
class ManualPressureObservations extends Table {
  TextColumn get id => text()();
  TextColumn get diverId =>
      text().nullable().references(Divers, #id, onDelete: KeyAction.cascade)();
  TextColumn get diveId =>
      text().nullable().references(Dives, #id, onDelete: KeyAction.setNull)();
  TextColumn get tankId => text().nullable()();
  RealColumn get pressureBar => real()();
  IntColumn get observedAt => integer()();
  TextColumn get boundary => text().nullable()(); // start | end
  TextColumn get cylinderLabel => text().nullable()();
  TextColumn get cylinderRole => text().nullable()();
  RealColumn get gasO2 => real().nullable()();
  RealColumn get gasHe => real().nullable()();
  TextColumn get context => text().withDefault(const Constant(''))();
  BoolColumn get assignmentConfirmed =>
      boolean().withDefault(const Constant(false))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
