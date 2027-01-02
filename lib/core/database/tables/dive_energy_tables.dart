/// Active energy candidates and HealthKit export receipts for dives.
library;

// Table classes are pure drift DSL. build_runner reads the column getter
// bodies to generate the `$<Table>Table` subclasses, whose fields override the
// getters, so the bodies never run and no test can cover them.
// coverage:ignore-file

import 'package:drift/drift.dart';

import 'package:submersion/core/database/tables/dive_tables.dart';

/// Energy candidates are local records. They deliberately retain imported and
/// manual candidates beside estimates so recalculation never overwrites them.
@DataClassName('DiveEnergyRecordRow')
class DiveEnergyRecords extends Table {
  TextColumn get id => text()();
  TextColumn get diveId =>
      text().references(Dives, #id, onDelete: KeyAction.cascade)();
  TextColumn get candidateKey => text()();
  RealColumn get activeKilocalories => real()();
  TextColumn get provenance => text()();
  TextColumn get method => text().nullable()();
  TextColumn get algorithmVersion => text().nullable()();
  TextColumn get inputsJson => text().withDefault(const Constant('{}'))();
  TextColumn get parametersJson => text().withDefault(const Constant('{}'))();
  TextColumn get sourceId => text().nullable()();
  TextColumn get sourceName => text().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
    {diveId, candidateKey},
  ];
}

/// A local receipt for a HealthKit workout written by Submersion.
///
/// HealthKit does not expose a stable caller-supplied workout UUID through the
/// Flutter API. The fingerprint and returned UUID together make retries and
/// updated-estimate reconciliation idempotent without touching a workout
/// whose UUID was not returned by this app.
@DataClassName('DiveEnergyExportRow')
class DiveEnergyExports extends Table {
  TextColumn get id => text()();
  TextColumn get diveId =>
      text().references(Dives, #id, onDelete: KeyAction.cascade)();
  TextColumn get destination => text()();
  TextColumn get fingerprint => text()();
  TextColumn get externalRecordId => text().nullable()();
  RealColumn get activeKilocalories => real()();
  IntColumn get exportedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
    {diveId, destination},
  ];
}
