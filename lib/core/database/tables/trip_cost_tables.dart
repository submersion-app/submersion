// What a trip cost, line by line.
//
// Declared here rather than in database.dart so drift_dev resolves a small
// library per column during code generation (issue #2502).

import 'package:drift/drift.dart';

import 'package:submersion/core/database/tables/diver_tables.dart';
import 'package:submersion/core/database/tables/site_tables.dart';
import 'package:submersion/core/database/tables/trip_tables.dart';

/// One cost line on a trip (v412, issue #5286): planned (an estimate) or
/// paid. Each line belongs to the diver profile that entered it, so a trip
/// shared between profiles keeps each one's money apart. Deleted with its
/// trip by the trip repository, as the trip's other children are.
@DataClassName('TripCostRow')
class TripCosts extends Table {
  // coverage:ignore-start
  TextColumn get id => text()();
  TextColumn get tripId => text().references(Trips, #id)();

  /// The diver profile that entered the line and whose money it is.
  TextColumn get diverId =>
      text().references(Divers, #id, onDelete: KeyAction.cascade)();

  /// The centre charged, if any.
  TextColumn get diveCenterId => text().nullable().references(
    DiveCenters,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// The `dive_center_prices` row the line was made from. No foreign key:
  /// the price may later change or go, and the line keeps its own amount.
  TextColumn get sourcePriceId => text().nullable()();

  /// What the line is for, by `PriceKind` name.
  TextColumn get kind => text()();
  TextColumn get description => text().withDefault(const Constant(''))();

  /// How many of [unitAmount]; the line's total is the product.
  RealColumn get quantity => real().withDefault(const Constant(1.0))();

  /// The price of one, in [currency].
  RealColumn get unitAmount => real()();

  /// ISO 4217 code; null means the diver's default currency.
  TextColumn get currency => text().nullable()();

  /// planned or paid, by `TripCostStatus` name. Planned lines never count
  /// as money spent.
  TextColumn get status => text()();

  /// When a paid line was paid, epoch ms; null while planned.
  IntColumn get paidOn => integer().nullable()();
  TextColumn get notes => text().withDefault(const Constant(''))();

  /// Position in the trip's list, ascending.
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution.
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
  // coverage:ignore-end
}
