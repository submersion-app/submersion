/// Species and sightings.
library;

// Table classes are pure drift DSL. build_runner reads the column
// getter bodies to generate the `$<Table>Table` subclasses, whose
// fields override the getters, so the bodies never run and no test
// can cover them.
// coverage:ignore-file

import 'package:drift/drift.dart';

import 'package:submersion/core/database/tables/dive_tables.dart';

/// Marine life species catalog
class Species extends Table {
  TextColumn get id => text()();
  TextColumn get commonName => text()();
  TextColumn get scientificName => text().nullable()();
  TextColumn get category => text()(); // fish, coral, mammal, etc.
  TextColumn get taxonomyClass => text().nullable()(); // e.g. Actinopterygii
  TextColumn get description => text().nullable()();
  TextColumn get photoPath => text().nullable()();
  BoolColumn get isBuiltIn => boolean().withDefault(const Constant(false))();

  /// v470 (issue #5692): the entry stands for a kind of animal ("Turtle")
  /// rather than one species. A group has no scientific name and is left
  /// out of species counts.
  BoolColumn get isGroup => boolean().withDefault(const Constant(false))();
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Marine life sightings per dive
class Sightings extends Table {
  TextColumn get id => text()();
  TextColumn get diveId =>
      text().references(Dives, #id, onDelete: KeyAction.cascade)();
  TextColumn get speciesId => text().references(Species, #id)();
  IntColumn get count => integer().withDefault(const Constant(1))();
  TextColumn get notes => text().withDefault(const Constant(''))();

  /// v350 (issue #4337): NULL when count is exact, else seen, single, few,
  /// many or abundant with count 1. How many animals the diver recorded:
  /// every sighting from before v350 is NULL, an exact [count]; `seen`
  /// gives no number, and the four REEF groups give a range.
  TextColumn get abundance => text().nullable()();

  /// v402 (issue #5092): when in the dive the diver saw the species, in
  /// seconds from the dive start (the profile's time axis). Null means no
  /// time, which every sighting from before v402 has. Its depth is read
  /// from the profile, never stored.
  IntColumn get seenAtSeconds => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  /// v210: this child's own clock, stamped when it is marked pending. The
  /// merge refuses a remote copy strictly older than the local one, so a
  /// stale full row from a peer cannot overwrite a newer local edit
  /// (SyncDataSerializer.parentGatedChildEntities).
  TextColumn get hlc => text().nullable()();
}
