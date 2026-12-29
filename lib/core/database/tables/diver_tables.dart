/// Diver profiles. Their settings live in `diver_settings_tables.dart`.
library;

// Table classes are pure drift DSL. build_runner reads the column
// getter bodies to generate the `$<Table>Table` subclasses, whose
// fields override the getters, so the bodies never run and no test
// can cover them.
// coverage:ignore-file

import 'package:drift/drift.dart';

/// Diver profiles (multi-account support)
class Divers extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get email => text().nullable()();
  TextColumn get phone => text().nullable()();

  /// Deprecated, superseded by [photo]. Never written for divers; kept so a
  /// database that predates v181 still maps.
  TextColumn get photoPath => text().nullable()();

  /// Profile photo: a 512x512 square JPEG produced by
  /// `lib/core/services/images/profile_photo_codec.dart`. Stored on the row so
  /// it syncs with the diver rather than depending on a device-local path.
  BlobColumn get photo => blob().nullable()();
  // Emergency contact
  TextColumn get emergencyContactName => text().nullable()();
  TextColumn get emergencyContactPhone => text().nullable()();
  TextColumn get emergencyContactRelation => text().nullable()();
  // Medical info
  TextColumn get medicalNotes => text().withDefault(const Constant(''))();
  TextColumn get bloodType => text().nullable()();
  TextColumn get allergies => text().nullable()();
  TextColumn get medications => text().nullable()();
  IntColumn get medicalClearanceExpiryDate =>
      integer().nullable()(); // Unix timestamp
  // Secondary emergency contact
  TextColumn get emergencyContact2Name => text().nullable()();
  TextColumn get emergencyContact2Phone => text().nullable()();
  TextColumn get emergencyContact2Relation => text().nullable()();
  // Insurance
  TextColumn get insuranceProvider => text().nullable()();
  TextColumn get insurancePolicyNumber => text().nullable()();
  IntColumn get insuranceExpiryDate => integer().nullable()(); // Unix timestamp

  /// The insurer's 24-hour dive emergency assistance line, and its general or
  /// office line (issue #1522). Without these the emergency card can only lead
  /// with the regional diver hotline, which is the wrong first call for a
  /// diver insured by anyone else.
  TextColumn get insuranceEmergencyPhone => text().nullable()();
  TextColumn get insurancePhone => text().nullable()();
  // General
  TextColumn get notes => text().withDefault(const Constant(''))();
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution
  /// (nullable: rows written before HLC rollout fall back to updatedAt).
  TextColumn get hlc => text().nullable()();

  // Prior dive experience (issue #331): per-diver lifetime offsets for dives
  // logged before the diver started using Submersion. Null = none.
  IntColumn get priorDiveCount => integer().nullable()();
  IntColumn get priorDiveTimeSeconds => integer().nullable()();
  IntColumn get divingSince => integer().nullable()(); // year, e.g. 1990

  /// v364 body composition inputs (issue #4525), used only to estimate
  /// body fat for the weight prediction. DiverSex.name, or null when not
  /// given.
  TextColumn get sex => text().nullable()();

  /// Year of birth, e.g. 1984, or null when not given.
  IntColumn get birthYear => integer().nullable()();

  /// v324 buddy card swap (issue #3728): a handle shared on the diver's
  /// card, and which fields the diver shares, as JSON (null = defaults).
  TextColumn get socialHandle => text().nullable()();
  TextColumn get buddyCardShare => text().nullable()();

  /// v404 emergency tag (issue #5060): what the diver puts on their
  /// emergency tag, as JSON (null = defaults).
  TextColumn get emergencyTagShare => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
