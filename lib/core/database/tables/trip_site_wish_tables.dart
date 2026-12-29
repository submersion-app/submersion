// The site wish list of a trip.
//
// Declared here rather than in database.dart so drift_dev resolves a small
// library per column during code generation (issue #2502).

import 'package:drift/drift.dart';

import 'package:submersion/core/database/tables/site_tables.dart';
import 'package:submersion/core/database/tables/trip_tables.dart';

/// A dive site the diver wants to dive on a trip, before any dive there is
/// planned (v409). Whether it is planned or dived is read from the trip's
/// dives at that site; [checkedOffAt] is the diver's own tick, for a wish
/// met some other way. Both parents cascade: a wish means nothing without
/// its trip or its site. A site is wished for once per trip, under an id made
/// from the pair (`tripSiteWishId`); rows from before that id have a random
/// one, and sync settles two devices' copies of such a pair on the lowest id.
@DataClassName('TripSiteWishRow')
class TripSiteWishes extends Table {
  // coverage:ignore-start
  TextColumn get id => text()();
  TextColumn get tripId =>
      text().references(Trips, #id, onDelete: KeyAction.cascade)();
  TextColumn get siteId =>
      text().references(DiveSites, #id, onDelete: KeyAction.cascade)();

  /// When the diver ticked the wish off by hand; null while it stands.
  IntColumn get checkedOffAt => integer().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution.
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  /// Leads with the trip: every read is "this trip's wishes".
  @override
  List<Set<Column>> get uniqueKeys => [
    {tripId, siteId},
  ];
  // coverage:ignore-end
}
