/// Buddies, dive roles, certifications and training courses.
library;

// Table classes are pure drift DSL. build_runner reads the column
// getter bodies to generate the `$<Table>Table` subclasses, whose
// fields override the getters, so the bodies never run and no test
// can cover them.
// coverage:ignore-file

import 'package:drift/drift.dart';

import 'package:submersion/core/database/tables/dive_tables.dart';
import 'package:submersion/core/database/tables/diver_tables.dart';

/// Dive buddies contact list
class Buddies extends Table {
  TextColumn get id => text()();
  TextColumn get diverId => text().nullable().references(Divers, #id)();

  /// The local diver profile this buddy IS (issue #2002). Distinct from
  /// [diverId], which says whose contact list the buddy belongs to. Set NULL
  /// when that profile is deleted; repointed by the diver merge.
  TextColumn get linkedDiverId =>
      text().nullable().references(Divers, #id, onDelete: KeyAction.setNull)();
  TextColumn get name => text()();

  /// An optional label shown after the name to tell buddies with the same
  /// name apart (v447, issue #5795). Never part of the name.
  TextColumn get nameSuffix => text().nullable()();
  TextColumn get email => text().nullable()();
  TextColumn get phone => text().nullable()();

  /// Where the buddy is from (v372, issue #4457), as the diver wrote it.
  TextColumn get country => text().nullable()();

  /// The ISO 3166-1 alpha-2 code read from [country] (v372, issue #4457),
  /// kept in step with it the way a dive site's is.
  TextColumn get countryCode => text().nullable()();

  /// Deprecated, superseded by [photo]. Two readers disagreed about how to
  /// load it and nothing ever wrote it; kept so a database that predates v181
  /// still maps.
  TextColumn get photoPath => text().nullable()();

  /// Profile photo: a 512x512 square JPEG produced by
  /// `lib/core/services/images/profile_photo_codec.dart`. Stored on the row so
  /// it syncs with the buddy rather than depending on a device-local path.
  BlobColumn get photo => blob().nullable()();
  TextColumn get notes => text().withDefault(const Constant(''))();
  BoolColumn get isFavorite => boolean().withDefault(const Constant(false))();

  /// Keeps this buddy out of the buddy rankings (issue #3624), such as a
  /// placeholder for someone whose name the diver forgot. Their dives still
  /// count as buddy dives.
  BoolColumn get excludedFromRankings =>
      boolean().withDefault(const Constant(false))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution
  /// (nullable: rows written before HLC rollout fall back to updatedAt).
  TextColumn get hlc => text().nullable()();

  /// v324 buddy card swap (issue #3728). [cardId] is the id of the person
  /// whose card this buddy came from, so a later swap updates this buddy
  /// rather than adding another. The `card*` figures are what that card
  /// said, as of [cardReceivedAt]; only a card writes them.
  TextColumn get cardId => text().nullable()();
  TextColumn get socialHandle => text().nullable()();
  IntColumn get cardDiveCount => integer().nullable()();

  /// A year, like `divers.diving_since`.
  IntColumn get cardDivingSince => integer().nullable()();

  /// A calendar date: Unix ms of its midnight in wall-clock UTC, so every
  /// time zone reads the same day back.
  IntColumn get cardLastDive => integer().nullable()();
  IntColumn get cardReceivedAt => integer().nullable()(); // Unix ms

  @override
  Set<Column> get primaryKey => {id};
}

/// Junction table for buddies on each dive (many-to-many with role)
class DiveBuddies extends Table {
  TextColumn get id => text()();
  TextColumn get diveId =>
      text().references(Dives, #id, onDelete: KeyAction.cascade)();
  TextColumn get buddyId =>
      text().references(Buddies, #id, onDelete: KeyAction.cascade)();
  TextColumn get role => text().withDefault(const Constant('buddy'))();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};

  /// v210: this child's own clock, stamped when it is marked pending. The
  /// merge refuses a remote copy strictly older than the local one, so a
  /// stale full row from a peer cannot overwrite a newer local edit
  /// (SyncDataSerializer.parentGatedChildEntities).
  TextColumn get hlc => text().nullable()();
}

/// Diver certifications
class Certifications extends Table {
  TextColumn get id => text()();
  TextColumn get diverId => text().nullable().references(Divers, #id)();
  TextColumn get name => text()(); // e.g., "Open Water Diver"
  TextColumn get agency => text()(); // PADI, SSI, etc.
  TextColumn get level => text().nullable()(); // For more specific level info
  TextColumn get cardNumber => text().nullable()();
  IntColumn get issueDate => integer().nullable()();
  IntColumn get expiryDate => integer().nullable()(); // For certs that expire
  TextColumn get instructorName => text().nullable()();
  TextColumn get instructorNumber => text().nullable()();
  // Structured instructor link (issue #395). The text fields above remain
  // the historical snapshot and survive buddy deletion.
  TextColumn get instructorId =>
      text().nullable().references(Buddies, #id, onDelete: KeyAction.setNull)();
  // Owner when this certification belongs to a buddy instead of the diver
  // (issue #553). At most one of {diverId, buddyId} is set (ownerless rows are
  // allowed -- legacy + no-validated-diver). Cascade so a buddy delete removes
  // their certs (deletion tombstones are written explicitly in the repository
  // -- cascade alone does not tombstone).
  TextColumn get buddyId =>
      text().nullable().references(Buddies, #id, onDelete: KeyAction.cascade)();
  TextColumn get photoFrontPath => text()
      .nullable()(); // Front of cert card (deprecated, kept for migration)
  TextColumn get photoBackPath =>
      text().nullable()(); // Back of cert card (deprecated, kept for migration)
  BlobColumn get photoFront => blob().nullable()(); // Front of cert card (BLOB)
  BlobColumn get photoBack => blob().nullable()(); // Back of cert card (BLOB)
  // Link to training course (bidirectional, v1.5)
  TextColumn get courseId =>
      text().nullable().references(Courses, #id, onDelete: KeyAction.setNull)();
  TextColumn get notes => text().withDefault(const Constant(''))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Extra (agency, level) pairs the same physical card grants, as a JSON
  /// array like `[{"agency":"cmas","level":"cmas1StarDiver"}]` (issue: dual
  /// credentials). The row's own [agency]/[level] are the first credential;
  /// this holds the rest. Null / "[]" means a single-agency card.
  TextColumn get additionalCredentials => text().nullable()();

  /// v454: the card numbers of the extra credentials in
  /// [additionalCredentials], as a JSON object keyed by agency id, like
  /// `{"cmas":"GER/F00-123456"}` (issue #5734). The primary credential's
  /// number stays in [cardNumber]. Free text, no format check. A separate
  /// column, not a key inside [additionalCredentials], so a build that does
  /// not know it leaves it alone on save. A number for an agency the card no
  /// longer lists is ignored. Null / "{}" means no extra numbers.
  TextColumn get credentialCardNumbers => text().nullable()();

  /// Hybrid Logical Clock for cross-device conflict resolution
  /// (nullable: rows written before HLC rollout fall back to updatedAt).
  TextColumn get hlc => text().nullable()();

  /// v324: the buddy card that created this row (issue #3728). Null for a
  /// certification entered by hand, which a later card never touches.
  TextColumn get cardId => text().nullable()();

  /// v438: set when the diver keeps the card as a record that no longer
  /// warns or counts (issue #5601).
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();

  /// v521: whether the diver's passport shows this card. On by default.
  BoolColumn get showInPassport =>
      boolean().withDefault(const Constant(true))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Per-dive role vocabulary: built-in + custom (v103, issues #551/#547).
/// Built-in ids are the historical per-dive role names (buddy, diveGuide,
/// instructor, student, diveMaster, solo) plus later stable slugs
/// ([DiveRole.builtInIds]), so existing dive_buddies.role strings resolve
/// without data migration; custom ids are UUIDs so
/// renames never break references.
@DataClassName('DiveRoleRow')
class DiveRoles extends Table {
  TextColumn get id => text()();
  TextColumn get diverId =>
      text().nullable().references(Divers, #id)(); // null for built-in roles
  TextColumn get name => text()();
  BoolColumn get isBuiltIn => boolean().withDefault(const Constant(false))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution
  /// (nullable: rows written before HLC rollout fall back to updatedAt).
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// A diver's own certification agency (v267, issue #690). Built-in agencies
/// are code constants and never have a row; custom ids are UUIDs, stored in
/// the same agency text columns as the built-in enum names.
@DataClassName('CustomCertificationAgencyRow')
class CustomCertificationAgencies extends Table {
  TextColumn get id => text()();
  // No ON DELETE action: the diver deletion clears and tombstones these
  // rows itself (diver_owned_rows.dart), as it does dive_roles.
  TextColumn get diverId => text().references(Divers, #id)();
  TextColumn get name => text()();

  /// Primary e-card colour (ARGB). The gradient's second colour is derived.
  IntColumn get colorArgb => integer()();
  BoolColumn get isShared => boolean().withDefault(const Constant(false))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution.
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// A diver's own certification (level) under any agency, built-in or custom
/// (v267, issue #690). [agencyId] is a built-in enum name or a custom agency
/// UUID, so it carries no foreign key.
@DataClassName('CustomCertificationLevelRow')
class CustomCertificationLevels extends Table {
  TextColumn get id => text()();
  TextColumn get diverId => text().references(Divers, #id)();
  TextColumn get agencyId => text()();
  TextColumn get name => text()();

  /// A ranked rung (after the agency's built-in ladder) or a specialty.
  BoolColumn get isProgression => boolean()();

  /// Rank among this agency's custom progression rungs.
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  /// Used only under a built-in agency; under a custom agency the level
  /// follows its agency's visibility.
  BoolColumn get isShared => boolean().withDefault(const Constant(false))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution.
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Seeds the ten built-in dive roles. Mirrors [kSeedBuiltInDiveTypesSql]:
/// INSERT OR IGNORE keyed on stable slug ids keeps it idempotent, and the
/// seed is re-asserted in beforeOpen so replace-adopt flows that clear the
/// table cannot leave built-ins missing. The timestamp is computed once via
/// the trailing CROSS JOIN.
const String kSeedBuiltInDiveRolesSql = '''
  INSERT OR IGNORE INTO dive_roles
    (id, name, is_built_in, sort_order, created_at, updated_at)
  SELECT t.id, t.name, 1, t.sort_order, n.now_ms, n.now_ms
  FROM (
    SELECT 'buddy' AS id, 'Buddy' AS name, 0 AS sort_order
    UNION ALL SELECT 'diveGuide', 'Dive Guide', 1
    UNION ALL SELECT 'instructor', 'Instructor', 2
    UNION ALL SELECT 'student', 'Student', 3
    UNION ALL SELECT 'diveMaster', 'Divemaster', 4
    UNION ALL SELECT 'solo', 'Solo', 5
    UNION ALL SELECT 'rearGuard', 'Rear Guard', 6
    UNION ALL SELECT 'supportDiver', 'Support Diver', 7
    UNION ALL SELECT 'safetyDiver', 'Safety Diver', 8
    UNION ALL SELECT 'otherDiver', 'Other Diver', 9
  ) t
  CROSS JOIN (SELECT CAST(strftime('%s','now') AS INTEGER) * 1000 AS now_ms) n
''';

/// Training courses (e.g., "Advanced Open Water", "Rescue Diver")
class Courses extends Table {
  TextColumn get id => text()();
  TextColumn get diverId =>
      text().references(Divers, #id, onDelete: KeyAction.cascade)();
  TextColumn get name => text()(); // e.g., "Advanced Open Water Diver"
  TextColumn get agency => text()(); // CertificationAgency enum
  /// Null until the diver knows when the course will happen (v640). A Unix
  /// timestamp.
  IntColumn get startDate => integer().nullable()();
  IntColumn get completionDate => integer().nullable()(); // null = in progress
  // Instructor can be a buddy reference OR just text fields
  TextColumn get instructorId =>
      text().nullable().references(Buddies, #id, onDelete: KeyAction.setNull)();
  TextColumn get instructorName => text().nullable()(); // Text fallback
  TextColumn get instructorNumber =>
      text().nullable()(); // Instructor cert number
  // Link to earned certification (bidirectional, no FK to avoid circular ref)
  TextColumn get certificationId => text().nullable()();
  TextColumn get location => text().nullable()(); // Dive center/shop
  TextColumn get notes => text().withDefault(const Constant(''))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution
  /// (nullable: rows written before HLC rollout fall back to updatedAt).
  TextColumn get hlc => text().nullable()();

  /// v460: what the diver paid for the course (issue #5912), in
  /// [costCurrency]; null when not recorded. Not counted in Dive spending.
  RealColumn get cost => real().nullable()();

  /// v460: ISO 4217 code of [cost]; null means the diver's default currency.
  TextColumn get costCurrency => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// v610: everyone who taught a course (issue #5728), in order. Each entry is
/// a buddy and/or a typed name, an instructor number and a role. Since v610
/// this is the truth; courses.instructor_* only copy the first Instructor
/// entry for older versions. The id is random, except for the entry made
/// from a course's single-instructor columns, which is deterministic
/// (courseInstructorLegacyId) so every device makes the same row.
@DataClassName('CourseInstructorRow')
class CourseInstructors extends Table {
  TextColumn get id => text()();
  TextColumn get courseId =>
      text().references(Courses, #id, onDelete: KeyAction.cascade)();

  /// The buddy picked; cleared when the buddy is deleted, leaving [name].
  TextColumn get buddyId =>
      text().nullable().references(Buddies, #id, onDelete: KeyAction.setNull)();

  /// The name written down, the snapshot that survives a buddy delete.
  TextColumn get name => text().nullable()();

  /// The instructor's certification number.
  TextColumn get number => text().nullable()();

  /// A CourseInstructorRole name: instructor, assistantInstructor or
  /// diveMaster. An unknown value reads as instructor.
  TextColumn get role => text().withDefault(const Constant('instructor'))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution. Null on an
  /// entry the migration made and nobody edited since, which then resolves
  /// by updatedAt, so it cannot undo an edit made on another device.
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Countable requirements for a training course (requirement tracker spec,
/// docs/design/specs/2026-07-16-course-requirement-tracker-design.md).
/// kind is a RequirementKind enum name: 'dive' rows derive progress from
/// course_requirement_dives links; 'checklist' rows complete via completedAt.
/// 'ccrHours' rows (target_count in hours, optionally on equipment_id) and
/// 'diveQuery' rows (target_count dives matching query_json) derive progress
/// from the logbook itself; nothing is linked or ticked.
@DataClassName('CourseRequirementRow')
class CourseRequirements extends Table {
  TextColumn get id => text()();
  TextColumn get courseId =>
      text().references(Courses, #id, onDelete: KeyAction.cascade)();
  TextColumn get name => text()();
  TextColumn get kind => text()();
  IntColumn get targetCount => integer().withDefault(const Constant(1))();
  IntColumn get completedAt => integer().nullable()(); // Unix ms, checklist
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  TextColumn get notes => text().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution
  /// (nullable: rows written before HLC rollout fall back to updatedAt).
  TextColumn get hlc => text().nullable()();

  /// v386: the rebreather an hours-on-CCR requirement counts, null for any
  /// unit. Deliberately no foreign key: a removed item must leave the
  /// requirement unmet rather than silently widen it.
  TextColumn get equipmentId => text().nullable()();

  /// v386: the dive query of a dive-query requirement, as queryNodeToJson
  /// writes it.
  TextColumn get queryJson => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Junction crediting a logged dive toward a course requirement.
///
/// The id is a DETERMINISTIC UUIDv5 of (requirementId, diveId) -- see
/// CourseRequirementRepository.linkIdFor -- so the same link created on two
/// devices converges to a single row under sync upsert; no unique index is
/// needed. No hlc column: delta export is gated by the parent requirement's
/// hlc, which linkDive/unlinkDive bump (equipment_set_items pattern).
@DataClassName('CourseRequirementDiveRow')
class CourseRequirementDives extends Table {
  TextColumn get id => text()();
  TextColumn get requirementId =>
      text().references(CourseRequirements, #id, onDelete: KeyAction.cascade)();
  TextColumn get diveId =>
      text().references(Dives, #id, onDelete: KeyAction.cascade)();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};

  /// v210: this child's own clock, stamped when it is marked pending. The
  /// merge refuses a remote copy strictly older than the local one, so a
  /// stale full row from a peer cannot overwrite a newer local edit
  /// (SyncDataSerializer.parentGatedChildEntities).
  TextColumn get hlc => text().nullable()();
}

/// The courses a dive belongs to (v288, issue #2515). The source of truth for
/// a dive's courses; `dives.course_id` stays as a denormalized representative
/// for older app versions and single-value exports.
///
/// The id is a DETERMINISTIC UUIDv5 of (dive, course), see
/// `diveCourseLinkId`, and the pair is also uniquely indexed
/// (`idx_dive_courses_dive_course_unique`).
@DataClassName('DiveCourseRow')
class DiveCourses extends Table {
  TextColumn get id => text()();
  TextColumn get diveId =>
      text().references(Dives, #id, onDelete: KeyAction.cascade)();
  TextColumn get courseId =>
      text().references(Courses, #id, onDelete: KeyAction.cascade)();
  IntColumn get createdAt => integer()();

  /// This child's own clock, stamped when it is marked pending
  /// (SyncDataSerializer.parentGatedChildEntities).
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// The diver's own roles on a dive (v272, issue #1221). `dives.diver_role`
/// stays as the primary role for older app versions (see DiveRoleSet).
/// Surrogate uuid key, as `dive_dive_types`; `roleId` has no foreign key
/// because a custom role can arrive by sync after a row naming it.
@DataClassName('DiveDiverRole')
class DiveDiverRoles extends Table {
  TextColumn get id => text()();
  TextColumn get diveId =>
      text().references(Dives, #id, onDelete: KeyAction.cascade)();
  TextColumn get roleId => text()();
  IntColumn get createdAt => integer()();

  /// This child's own clock, stamped when it is marked pending
  /// (SyncDataSerializer.parentGatedChildEntities).
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Each buddy's roles on a dive (v272, issue #1221). Keyed on the
/// (dive, buddy) pair rather than on `dive_buddies.id`: older app versions
/// save a dive's buddies by deleting and re-inserting every `dive_buddies`
/// row under fresh ids, which would orphan rows hung off the row id.
/// `dive_buddies.role` stays as the primary role.
@DataClassName('DiveBuddyRole')
class DiveBuddyRoles extends Table {
  TextColumn get id => text()();
  TextColumn get diveId =>
      text().references(Dives, #id, onDelete: KeyAction.cascade)();
  TextColumn get buddyId =>
      text().references(Buddies, #id, onDelete: KeyAction.cascade)();
  TextColumn get roleId => text()();
  IntColumn get createdAt => integer()();

  /// This child's own clock (see [DiveDiverRoles.hlc]).
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
