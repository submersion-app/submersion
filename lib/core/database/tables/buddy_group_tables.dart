// Buddy groups, their members, and buddy tags (v447, issue #5814).
//
// Declared here rather than in database.dart so drift_dev resolves a small
// library per column during code generation (issue #2502).

import 'package:drift/drift.dart';

import 'package:submersion/core/database/tables/buddy_tables.dart';
import 'package:submersion/core/database/tables/diver_tables.dart';
import 'package:submersion/core/database/tables/site_tables.dart';
import 'package:submersion/core/database/tables/tag_tables.dart';

/// A named circle of buddies (v447, issue #5814): a dive shop's staff, a
/// club, a trip crew. Always owned by one profile, so the grouping stays
/// private even around a buddy or centre every profile can see. A group may
/// link one dive centre, which makes it that shop's people; deleting the
/// centre leaves the group with none.
@DataClassName('BuddyGroupRow')
class BuddyGroups extends Table {
  TextColumn get id => text()();
  TextColumn get diverId => text().references(Divers, #id)();
  TextColumn get name => text()();
  TextColumn get diveCenterId => text().nullable().references(
    DiveCenters,
    #id,
    onDelete: KeyAction.setNull,
  )();
  TextColumn get notes => text().withDefault(const Constant(''))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// The row's sync clock.
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// One buddy in one group (v447, issue #5814). A clockless child of the
/// group (#1769): adding a member never re-stamps the group. Surrogate uuid
/// primary key, so a re-added pair never collides with its predecessor's
/// tombstone (#347); the (group_id, buddy_id) unique index lives in
/// tag_uniqueness.dart beside the tag junctions'.
@DataClassName('BuddyGroupMemberRow')
class BuddyGroupMembers extends Table {
  TextColumn get id => text()();
  TextColumn get groupId =>
      text().references(BuddyGroups, #id, onDelete: KeyAction.cascade)();
  TextColumn get buddyId =>
      text().references(Buddies, #id, onDelete: KeyAction.cascade)();
  IntColumn get createdAt => integer()();

  /// This child's own clock, stamped when it is marked pending
  /// (SyncDataSerializer.parentGatedChildEntities).
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Junction table for a buddy's tags (v447, issue #5814), the twin of
/// `DiveCenterTags`. A clockless child of the buddy.
@DataClassName('BuddyTagRow')
class BuddyTags extends Table {
  TextColumn get id => text()();
  TextColumn get buddyId =>
      text().references(Buddies, #id, onDelete: KeyAction.cascade)();
  TextColumn get tagId =>
      text().references(Tags, #id, onDelete: KeyAction.cascade)();
  IntColumn get createdAt => integer()();

  /// This child's own clock, stamped when it is marked pending
  /// (SyncDataSerializer.parentGatedChildEntities).
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
