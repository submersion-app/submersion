/// Cylinder configurations, tank presets, transmitters and fills.
library;

// Table classes are pure drift DSL. build_runner reads the column
// getter bodies to generate the `$<Table>Table` subclasses, whose
// fields override the getters, so the bodies never run and no test
// can cover them.
// coverage:ignore-file

import 'package:drift/drift.dart';

import 'package:submersion/core/database/tables/dive_profile_tables.dart';
import 'package:submersion/core/database/tables/diver_tables.dart';
import 'package:submersion/core/database/tables/equipment_tables.dart';

/// A named, reusable set of cylinders. equipment_id set means "a config for
/// this rebreather"; null means a generic gas plan usable on any dive.
/// ON DELETE SET NULL demotes a config when its unit is deleted rather than
/// destroying a painstakingly entered bailout plan.
class CylinderConfigs extends Table {
  TextColumn get id => text()();
  TextColumn get diverId => text().nullable().references(Divers, #id)();
  TextColumn get equipmentId => text().nullable().references(
    Equipment,
    #id,
    onDelete: KeyAction.setNull,
  )();
  TextColumn get name => text()();
  TextColumn get description => text().withDefault(const Constant(''))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution
  /// (nullable: rows written before HLC rollout fall back to updatedAt).
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// One cylinder in a configuration. The spec columns are a SNAPSHOT: a tank
/// preset may populate them at edit time, but there is deliberately no FK to
/// tank_presets. A config records what the diver actually dives, so a later
/// edit to a preset must not rewrite the meaning of a saved config.
class CylinderConfigItems extends Table {
  TextColumn get id => text()();
  TextColumn get configId =>
      text().references(CylinderConfigs, #id, onDelete: KeyAction.cascade)();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  TextColumn get label => text().nullable()();
  TextColumn get tankRole => text()(); // TankRole.name
  RealColumn get volumeL => real().nullable()();
  RealColumn get workingPressureBar => real().nullable()();
  TextColumn get tankMaterial => text().nullable()(); // TankMaterial.name
  RealColumn get o2Percent => real().withDefault(const Constant(21.0))();
  RealColumn get hePercent => real().withDefault(const Constant(0.0))();
  RealColumn get defaultStartPressureBar => real().nullable()();

  /// MOD in metres set by hand (v314, issue #3567); null means the default
  /// for the cylinder's role. Named after dive_plan_tanks.deco_switch_depth,
  /// where a plan tank picked from it carries it.
  RealColumn get decoSwitchDepth => real().nullable()();

  /// The Transmitter gear item on this cylinder when the diver dives this
  /// configuration (v412, issue #5323). A download that reports exactly a
  /// configuration's transmitters, in a mode that fits it, takes this
  /// cylinder's role, label and size for that transmitter's tank.
  TextColumn get transmitterEquipmentId => text().nullable().references(
    Equipment,
    #id,
    onDelete: KeyAction.setNull,
  )();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution
  /// (nullable: rows written before HLC rollout fall back to updatedAt).
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Custom tank presets (user-defined tank configurations)
class TankPresets extends Table {
  TextColumn get id => text()();
  TextColumn get diverId =>
      text().nullable().references(Divers, #id)(); // Owner of preset
  TextColumn get name => text()(); // Internal name/identifier
  TextColumn get displayName => text()(); // User-friendly display name
  RealColumn get volumeLiters => real()(); // Water volume in liters
  RealColumn get workingPressureBar => real()(); // Rated working pressure
  TextColumn get material => text()(); // aluminum, steel, carbonFiber
  TextColumn get description =>
      text().withDefault(const Constant(''))(); // Optional description
  // Manufacturer's rated capacity in cubic feet, kept by a copy of a built-in
  // preset; null means the capacity is worked out from volume and pressure.
  RealColumn get ratedCapacityCuft => real().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution
  /// (nullable: rows written before HLC rollout fall back to updatedAt).
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Air-integration transmitter registry (issue #1365, v200). One row per
/// physical transmitter the diver owns or regularly rents, keyed on the serial
/// the computer reports, or on (dive computer, channel index) for parsers that
/// report no serial. The spec columns are a SNAPSHOT, like
/// [CylinderConfigItems]: picking a preset or a gear cylinder in the editor
/// copies its values here, and there is deliberately no FK to tank_presets.
/// Synced entity with its own hlc.
@DataClassName('TransmitterRow')
class Transmitters extends Table {
  TextColumn get id => text()();
  TextColumn get diverId => text().nullable().references(Divers, #id)();
  // Normalized through normalizeTransmitterSerial before every write.
  TextColumn get transmitterSerial => text().nullable()();
  TextColumn get diveComputerId => text().nullable().references(
    DiveComputers,
    #id,
    onDelete: KeyAction.setNull,
  )();
  IntColumn get channelIndex => integer().nullable()();
  TextColumn get label => text()();
  TextColumn get tankRole => text()(); // TankRole.name
  RealColumn get volumeL => real().nullable()();
  RealColumn get workingPressureBar => real().nullable()();
  TextColumn get tankMaterial => text().nullable()(); // TankMaterial.name
  TextColumn get presetName => text().nullable()();
  TextColumn get equipmentId => text().nullable().references(
    Equipment,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// The transmitter gear item this entry is (condition phase 3b, v206),
  /// beside [equipmentId], the cylinder it feeds. The dropout rules read an
  /// item's serials through it.
  TextColumn get transmitterEquipmentId => text().nullable().references(
    Equipment,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// Whether the diver configured this entry (v316, issue #3676). An entry
  /// the app creates for a serial it saw in a download starts false, and the
  /// registry matcher ignores it until the diver saves it, so its placeholder
  /// name and guessed role never reach a tank.
  BoolColumn get isConfigured => boolean().withDefault(const Constant(true))();

  /// Whether the diver moves this transmitter between rented cylinders
  /// (v533, issue #5838). Such an entry is set up without naming a
  /// cylinder, and a reader ignores equipment_id while this is set
  BoolColumn get onRentalCylinders =>
      boolean().withDefault(const Constant(false))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution
  /// (nullable: rows written before HLC rollout fall back to updatedAt).
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Cylinder fill history (issue #2334, v228). One row per fill of one
/// physical cylinder, keyed by the cylinder's passport id (an equipment
/// attribute, not a foreign key) so the history survives a deleted and
/// re-created item and can belong to a cylinder the diver does not own.
/// [equipmentId] is a convenience link resolved from the passport id at write
/// time and re-resolved by "Link an existing tag". Synced entity with its own
/// hlc, registered like [Transmitters].
@DataClassName('CylinderFillRow')
class CylinderFills extends Table {
  TextColumn get id => text()();
  TextColumn get diverId => text().nullable().references(Divers, #id)();
  TextColumn get passportId => text()();
  TextColumn get equipmentId => text().nullable().references(
    Equipment,
    #id,
    onDelete: KeyAction.setNull,
  )();
  IntColumn get filledAt => integer()();
  RealColumn get o2Percent => real()();
  RealColumn get hePercent => real().withDefault(const Constant(0.0))();
  RealColumn get pressureBar => real().nullable()();
  RealColumn get temperatureC => real().nullable()();
  TextColumn get analyzer => text().nullable()();
  TextColumn get stationName => text().nullable()();
  // base64url Ed25519 public key from a signed record (PR 3); null for a
  // manual fill.
  TextColumn get stationKey => text().nullable()();
  // The JWS token verbatim (PR 3); the truth for every analysis column.
  TextColumn get signedRecord => text().nullable()();
  // FillSource.name: manual, qr, nfc, file, link, issued.
  TextColumn get source => text().withDefault(const Constant('manual'))();
  TextColumn get notes => text().withDefault(const Constant(''))();

  /// v345: the id the two fills of one twin set fill share (issue #4242), so
  /// an edit or delete of one can offer to follow on the other. Null for a
  /// fill recorded on one cylinder.
  TextColumn get filledTogetherId => text().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution.
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// v345: two cylinders manifolded as a twin set over a range of whole days
/// (issue #4242). [pairedOn] and [unpairedOn] are calendar days stored as
/// epoch milliseconds of UTC midnight of that date; the range covers
/// [pairedOn] up to the day before [unpairedOn] and is open while it is
/// null. A pairing belongs to its two cylinders, not to a diver profile, and
/// goes when either cylinder is deleted.
@DataClassName('CylinderPairingRow')
class CylinderPairings extends Table {
  TextColumn get id => text()();
  TextColumn get cylinderAId =>
      text().references(Equipment, #id, onDelete: KeyAction.cascade)();
  TextColumn get cylinderBId =>
      text().references(Equipment, #id, onDelete: KeyAction.cascade)();
  IntColumn get pairedOn => integer()();
  IntColumn get unpairedOn => integer().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution.
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
