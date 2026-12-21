/// Found divers the diver asked not to be asked about (issue #5887).
library;

// Table classes are pure drift DSL. build_runner reads the column
// getter bodies to generate the `$<Table>Table` subclasses, whose
// fields override the getters, so the bodies never run and no test
// can cover them.
// coverage:ignore-file

import 'package:drift/drift.dart';

import 'package:submersion/core/database/tables/media_tables.dart';

/// "Don't ask about this one" on a diver mark (v462): the dismissed mark's
/// box on its photo, normalised 0 to 1 against the full image. Marks are
/// worked out on each device and the two engines' boxes for one diver
/// differ slightly, so a device matches a dismissal to its own mark by
/// overlap, never by an id. Written once and never edited; it goes with its
/// photo. On a video (v463) it also keeps the moment: each device matches
/// it to the diver track whose box there overlaps it.
class MediaDiverDismissals extends Table {
  TextColumn get id => text()();
  TextColumn get mediaId =>
      text().references(Media, #id, onDelete: KeyAction.cascade)();
  RealColumn get boxX => real()();
  RealColumn get boxY => real()();
  RealColumn get boxWidth => real()();
  RealColumn get boxHeight => real()();

  /// The moment in a video it was made at, in milliseconds (v463); null on
  /// a photo.
  IntColumn get videoPositionMs => integer().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// This row's own clock, stamped when it is marked pending.
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
