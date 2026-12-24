// The courses a diver takes on a trip.
//
// Declared here rather than in database.dart so drift_dev resolves a small
// library per column during code generation (issue #2502).

import 'package:drift/drift.dart';

import 'package:submersion/core/database/tables/buddy_tables.dart';
import 'package:submersion/core/database/tables/trip_tables.dart';

/// A course the diver takes on a trip, and the days it runs there (v469,
/// issue #5913). A course is also on a trip through the dives logged for it
/// there, which is read from the dives and never stored here. Both parents
/// cascade: a link means nothing without its trip or its course. A course is
/// on a trip once, and its id is made from the two (`tripCourseLinkId`), so
/// two devices that put it there write one row.
@DataClassName('TripCourseRow')
class TripCourses extends Table {
  // coverage:ignore-start
  TextColumn get id => text()();
  TextColumn get tripId =>
      text().references(Trips, #id, onDelete: KeyAction.cascade)();
  TextColumn get courseId =>
      text().references(Courses, #id, onDelete: KeyAction.cascade)();

  /// The days the course runs, as a sorted JSON array of "YYYY-MM-DD" text;
  /// null while none is chosen. Dates rather than day numbers, so a trip
  /// that moves leaves them where they were, and text rather than a time, so
  /// no time zone can shift one.
  TextColumn get days => text().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution.
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  /// Leads with the trip: most reads are "this trip's courses".
  @override
  List<Set<Column>> get uniqueKeys => [
    {tripId, courseId},
  ];
  // coverage:ignore-end
}
