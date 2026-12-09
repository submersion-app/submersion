/// The records a photo, video or document belongs to (issue #5272).
library;

// Table classes are pure drift DSL. build_runner reads the column
// getter bodies to generate the `$<Table>Table` subclasses, whose
// fields override the getters, so the bodies never run and no test
// can cover them.
// coverage:ignore-file

import 'package:drift/drift.dart';

import 'package:submersion/core/database/tables/buddy_tables.dart';
import 'package:submersion/core/database/tables/document_tables.dart';
import 'package:submersion/core/database/tables/dive_tables.dart';
import 'package:submersion/core/database/tables/equipment_tables.dart';
import 'package:submersion/core/database/tables/media_tables.dart';
import 'package:submersion/core/database/tables/site_tables.dart';
import 'package:submersion/core/database/tables/trip_tables.dart';

/// One record a photo or video is attached to (v433): "this lake map
/// belongs to that site". Exactly one owner column is set per row. Every
/// item's owners live here; the old single owner columns on `media` are
/// always null from v433.
///
/// The id is derived from the link (`mediaOwnerLinkId`), so the same link
/// made on two devices is one row and a tombstone matches it everywhere.
/// Rows are created and deleted, never edited, so there is no updated_at.
/// Deleting the item or the owner deletes the row (cascade); the delete
/// paths tombstone it first.
class MediaOwnerLinks extends Table {
  TextColumn get id => text()();
  TextColumn get mediaId =>
      text().references(Media, #id, onDelete: KeyAction.cascade)();
  TextColumn get diveId => text().nullable().references(
    Dives,
    #id,
    onDelete: KeyAction.cascade,
  )();
  TextColumn get siteId => text().nullable().references(
    DiveSites,
    #id,
    onDelete: KeyAction.cascade,
  )();
  TextColumn get tripId => text().nullable().references(
    Trips,
    #id,
    onDelete: KeyAction.cascade,
  )();
  TextColumn get equipmentId => text().nullable().references(
    Equipment,
    #id,
    onDelete: KeyAction.cascade,
  )();
  TextColumn get diveCenterId => text().nullable().references(
    DiveCenters,
    #id,
    onDelete: KeyAction.cascade,
  )();
  IntColumn get createdAt => integer()();

  /// This link's own clock. Null on a link the v433 fold made, which the
  /// next sync's HLC backfill stamps and publishes.
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  // SQLite treats NULLs as distinct, so each pair is unique only where its
  // owner column is set.
  @override
  List<Set<Column>> get uniqueKeys => [
    {mediaId, diveId},
    {mediaId, siteId},
    {mediaId, tripId},
    {mediaId, equipmentId},
    {mediaId, diveCenterId},
  ];
}

/// One record a document is filed under (v433). Same contract as
/// [MediaOwnerLinks], with the document owner kinds. A document with no row
/// here is Personal.
class DocumentOwnerLinks extends Table {
  TextColumn get id => text()();
  TextColumn get documentId =>
      text().references(Documents, #id, onDelete: KeyAction.cascade)();
  TextColumn get diveId => text().nullable().references(
    Dives,
    #id,
    onDelete: KeyAction.cascade,
  )();
  TextColumn get siteId => text().nullable().references(
    DiveSites,
    #id,
    onDelete: KeyAction.cascade,
  )();
  TextColumn get tripId => text().nullable().references(
    Trips,
    #id,
    onDelete: KeyAction.cascade,
  )();
  TextColumn get equipmentId => text().nullable().references(
    Equipment,
    #id,
    onDelete: KeyAction.cascade,
  )();
  TextColumn get courseId => text().nullable().references(
    Courses,
    #id,
    onDelete: KeyAction.cascade,
  )();
  TextColumn get certificationId => text().nullable().references(
    Certifications,
    #id,
    onDelete: KeyAction.cascade,
  )();
  TextColumn get buddyId => text().nullable().references(
    Buddies,
    #id,
    onDelete: KeyAction.cascade,
  )();
  TextColumn get diveCenterId => text().nullable().references(
    DiveCenters,
    #id,
    onDelete: KeyAction.cascade,
  )();
  IntColumn get createdAt => integer()();

  /// Same contract as [MediaOwnerLinks.hlc].
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
    {documentId, diveId},
    {documentId, siteId},
    {documentId, tripId},
    {documentId, equipmentId},
    {documentId, courseId},
    {documentId, certificationId},
    {documentId, buddyId},
    {documentId, diveCenterId},
  ];
}
