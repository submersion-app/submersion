/// Documents: a diver's papers with optional expiry, and their pages.
library;

// Table classes are pure drift DSL. build_runner reads the column
// getter bodies to generate the `$<Table>Table` subclasses, whose
// fields override the getters, so the bodies never run and no test
// can cover them.
// coverage:ignore-file

import 'package:drift/drift.dart';

import 'package:submersion/core/database/tables/buddy_tables.dart';
import 'package:submersion/core/database/tables/dive_tables.dart';
import 'package:submersion/core/database/tables/diver_tables.dart';
import 'package:submersion/core/database/tables/equipment_tables.dart';
import 'package:submersion/core/database/tables/site_tables.dart';
import 'package:submersion/core/database/tables/tag_tables.dart';
import 'package:submersion/core/database/tables/trip_tables.dart';

/// One document (issue #2613). The records it is filed under live in
/// `document_owner_links` (v433, issue #5272); none means a personal
/// document. A document shared with a shared site library (issue #4713) has
/// [sharedLibraryId] set and no [diverId]: it belongs to the library, as a
/// library site does, and is filed under that one site.
///
/// The eight `legacy*` columns are the pre-v433 single owner. A trigger
/// folds whatever is written to them into links and clears them, as when a
/// peer below v433 sends them; their JSON keys keep the old names for that.
/// They are null but for an owner a sync has not brought yet, kept until it
/// arrives or is known deleted (issue #5719, see foldArrivedLegacyOwners).
@DataClassName('DocumentRow')
class Documents extends Table {
  TextColumn get id => text()();

  /// Null exactly when [sharedLibraryId] is set (v399).
  TextColumn get diverId => text().nullable().references(Divers, #id)();

  /// The shared site library this document belongs to; never on the
  /// personal-sync wire (v399, issue #4713).
  TextColumn get sharedLibraryId => text().nullable()();
  @JsonKey('diveId')
  TextColumn get legacyDiveId => text()
      .named('dive_id')
      .nullable()
      .references(Dives, #id, onDelete: KeyAction.setNull)();
  @JsonKey('siteId')
  TextColumn get legacySiteId => text()
      .named('site_id')
      .nullable()
      .references(DiveSites, #id, onDelete: KeyAction.setNull)();
  @JsonKey('tripId')
  TextColumn get legacyTripId => text()
      .named('trip_id')
      .nullable()
      .references(Trips, #id, onDelete: KeyAction.setNull)();
  @JsonKey('equipmentId')
  TextColumn get legacyEquipmentId => text()
      .named('equipment_id')
      .nullable()
      .references(Equipment, #id, onDelete: KeyAction.setNull)();
  @JsonKey('courseId')
  TextColumn get legacyCourseId => text()
      .named('course_id')
      .nullable()
      .references(Courses, #id, onDelete: KeyAction.setNull)();
  @JsonKey('certificationId')
  TextColumn get legacyCertificationId => text()
      .named('certification_id')
      .nullable()
      .references(Certifications, #id, onDelete: KeyAction.setNull)();
  @JsonKey('buddyId')
  TextColumn get legacyBuddyId => text()
      .named('buddy_id')
      .nullable()
      .references(Buddies, #id, onDelete: KeyAction.setNull)();
  @JsonKey('diveCenterId')
  TextColumn get legacyDiveCenterId => text()
      .named('dive_center_id')
      .nullable()
      .references(DiveCenters, #id, onDelete: KeyAction.setNull)();

  /// DocumentType storage name.
  TextColumn get type => text()();
  TextColumn get title => text().withDefault(const Constant(''))();
  TextColumn get issuer => text().nullable()();
  TextColumn get referenceNumber => text().nullable()();
  IntColumn get issueDate => integer().nullable()();
  IntColumn get expiryDate => integer().nullable()();
  IntColumn get reminderLeadDays => integer().nullable()();
  TextColumn get emergencyPhone => text().nullable()();
  TextColumn get phone => text().nullable()();
  BoolColumn get isPrimary => boolean().withDefault(const Constant(false))();
  TextColumn get notes => text().withDefault(const Constant(''))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution. Rows the
  /// v277 migration creates carry none, so any later edit wins.
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// One page of a document: an embedded file, synced with the row.
@DataClassName('DocumentPageRow')
class DocumentPages extends Table {
  TextColumn get id => text()();
  TextColumn get documentId =>
      text().references(Documents, #id, onDelete: KeyAction.cascade)();
  IntColumn get pageIndex => integer()();

  /// 'front' or 'back' for card types; null otherwise.
  TextColumn get side => text().nullable()();
  TextColumn get fileName => text()();
  TextColumn get mimeType => text()();
  IntColumn get sizeBytes => integer()();
  BlobColumn get bytes => blob()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// The `pages/<id>.bin` file of a shared library that holds these bytes
  /// (v399, issue #4713); cleared when the bytes change, so a new scan is
  /// uploaded as a new file. Device-local: never on the personal-sync wire.
  TextColumn get libraryFileId => text().nullable()();

  /// This page's own clock: exported on it, so a stale page from a peer
  /// cannot overwrite a newer one (the diveProfileSeries pattern).
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Junction table for a document's tags (many-to-many, v309, issue #1970),
/// the twin of [EquipmentTags]. Surrogate uuid primary key, so a re-inserted
/// pair never collides with its predecessor's tombstone (#347); the
/// (document_id, tag_id) unique index lives in tag_uniqueness.dart.
class DocumentTags extends Table {
  TextColumn get id => text()();
  TextColumn get documentId =>
      text().references(Documents, #id, onDelete: KeyAction.cascade)();
  TextColumn get tagId =>
      text().references(Tags, #id, onDelete: KeyAction.cascade)();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};

  /// This child's own clock, stamped when it is marked pending
  /// (SyncDataSerializer.parentGatedChildEntities).
  TextColumn get hlc => text().nullable()();
}
