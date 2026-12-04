// A dive centre's price list.
//
// Declared here rather than in database.dart so drift_dev resolves a small
// library per column during code generation (issue #2502).

import 'package:drift/drift.dart';

import 'package:submersion/core/database/tables/site_tables.dart';

/// One price a dive centre charges (v412, issue #5286): a single dive, a
/// dive package, gear rental, a fill, a fee. Reference data for comparing
/// centres and estimating a trip; what was actually paid lives on
/// `trip_costs` and `dives.cost`. Cascades with its centre.
@DataClassName('DiveCenterPriceRow')
class DiveCenterPrices extends Table {
  // coverage:ignore-start
  TextColumn get id => text()();
  TextColumn get diveCenterId =>
      text().references(DiveCenters, #id, onDelete: KeyAction.cascade)();

  /// What the price is for, by `PriceKind` name: singleDive, divePackage,
  /// gearRental, nitrox, boatFee, parkFee, course or custom.
  TextColumn get kind => text()();

  /// The diver's own name for the price; null shows the kind's name.
  TextColumn get label => text().nullable()();

  /// How many dives a divePackage covers; null for every other kind.
  IntColumn get diveCount => integer().nullable()();

  /// What [amount] is charged per, by `PriceUnit` name: perDive, perDay,
  /// perFill or each. A package's amount is the whole package's price.
  TextColumn get unit => text()();

  /// The price, in [currency].
  RealColumn get amount => real()();

  /// ISO 4217 code; null means the diver's default currency.
  TextColumn get currency => text().nullable()();
  TextColumn get notes => text().withDefault(const Constant(''))();

  /// Position in the centre's list, ascending.
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution.
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
  // coverage:ignore-end
}
