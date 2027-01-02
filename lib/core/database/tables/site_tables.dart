/// Dive sites, their classification, and dive centers.
library;

// Table classes are pure drift DSL. build_runner reads the column
// getter bodies to generate the `$<Table>Table` subclasses, whose
// fields override the getters, so the bodies never run and no test
// can cover them.
// coverage:ignore-file

import 'package:drift/drift.dart';

import 'package:submersion/core/database/tables/dive_tables.dart';
import 'package:submersion/core/database/tables/diver_tables.dart';
import 'package:submersion/core/database/tables/marine_life_tables.dart';
import 'package:submersion/core/database/tables/tag_tables.dart';

/// Dive sites/locations
class DiveSites extends Table {
  TextColumn get id => text()();
  TextColumn get diverId => text().nullable().references(Divers, #id)();
  TextColumn get name => text()();
  TextColumn get description => text().withDefault(const Constant(''))();
  RealColumn get latitude => real().nullable()();
  RealColumn get longitude => real().nullable()();
  RealColumn get minDepth => real().nullable()(); // Shallowest point
  RealColumn get maxDepth => real().nullable()(); // Deepest point
  TextColumn get difficulty =>
      text().nullable()(); // Beginner, Intermediate, Advanced, Technical
  // MacDive site metadata
  TextColumn get waterType => text().nullable()();
  TextColumn get bodyOfWater => text().nullable()();
  // Location hierarchy
  TextColumn get city => text().nullable()();
  TextColumn get island => text().nullable()();
  TextColumn get country => text().nullable()();

  /// The country's ISO 3166-1 alpha-2 code (v361, issue #4426): from the
  /// geocoder when the location is geocoded, else read from [country].
  TextColumn get countryCode => text().nullable()();

  /// The id of the built-in catalogue record this site was adopted from
  /// (v363). Null for a site the diver made by hand.
  TextColumn get catalogueId => text().nullable()();

  /// What the diver has settled about catalogue records for this site
  /// (v369), as JSON. It holds the records the site also stands for, the
  /// records that are a different place, and the details turned down.
  /// Null when there is nothing.
  TextColumn get catalogueAnswers => text().nullable()();
  TextColumn get region => text().nullable()();
  RealColumn get rating => real().nullable()();
  TextColumn get notes => text().withDefault(const Constant(''))();
  TextColumn get hazards =>
      text().nullable()(); // Currents, boats, marine life, etc.
  TextColumn get accessNotes =>
      text().nullable()(); // How to get there, entry points
  TextColumn get mooringNumber =>
      text().nullable()(); // Mooring buoy number for boats
  TextColumn get parkingInfo =>
      text().nullable()(); // Parking availability and tips
  TextColumn get address =>
      text().nullable()(); // Street address, free text (issue #5073)
  TextColumn get phone =>
      text().nullable()(); // Phone number for the site or its owner
  TextColumn get email => text().nullable()(); // Contact email address
  TextColumn get website =>
      text().nullable()(); // Website, as typed; https added when opened
  TextColumn get openingHours =>
      text().nullable()(); // Opening hours as versioned JSON (OpeningHours)
  RealColumn get altitude => real()
      .nullable()(); // Altitude above sea level in meters (for altitude diving)
  /// Typical entry and exit method at this site, stored as EntryMethod.name
  /// (issue #1104). Snapped onto a dive when the site is assigned.
  TextColumn get entryMethod => text().nullable()();
  TextColumn get exitMethod => text().nullable()();

  /// Compass bearing from the water back to shore, magnetic degrees
  /// 0-359, as read on a diver's compass (v850, issue #5686). Null when
  /// not set.
  RealColumn get shoreBearingDeg => real().nullable()();

  /// The dive types this site adds to a dive it is assigned to, as a JSON
  /// array of dive type ids (v422, issue #2026). Null follows the site's
  /// types; a list, even empty, replaces them.
  TextColumn get diveTypeIds => text().nullable()();
  BoolColumn get isShared => boolean().withDefault(const Constant(false))();

  /// The shared site library this site belongs to (issue #2567); null for a
  /// personal site. Set rows never enter the personal sync.
  TextColumn get sharedLibraryId => text().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution
  /// (nullable: rows written before HLC rollout fall back to updatedAt).
  TextColumn get hlc => text().nullable()();

  /// The photo or video the diver chose to stand for this site (issue
  /// #2023): a soft reference to a media row, no foreign key. A reader treats
  /// an id that no longer names a qualifying photo or video as no cover.
  TextColumn get coverMediaId => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Rental gear memory (v221, issue #2075): what a diver learned about a dive
/// center's rental gear, kept per center so it surfaces on a return visit.
/// The note is the diver's judgement; the numbers of the last dive at the
/// center (lead, feedback, tanks) are read off that dive, never copied here.
@DataClassName('DiveCenterGearNoteRow')
class DiveCenterGearNotes extends Table {
  TextColumn get id => text()();
  TextColumn get diveCenterId =>
      text().references(DiveCenters, #id, onDelete: KeyAction.cascade)();

  /// EquipmentType.name of the rental item.
  TextColumn get gearType => text()();

  /// The operator's mark for the item: "14", "AL80".
  TextColumn get label => text().nullable()();
  TextColumn get size => text().nullable()();

  /// RentalVerdict.name: worked or avoid.
  TextColumn get verdict => text()();

  /// Signed kg: lead needed beyond the diver's usual with this gear.
  RealColumn get leadAdjustmentKg => real().nullable()();

  /// The cylinder's true capacity, for tank notes.
  RealColumn get volumeLiters => real().nullable()();
  TextColumn get note => text().withDefault(const Constant(''))();

  /// The dive the note was written on, if any; the note outlives it.
  TextColumn get diveId =>
      text().nullable().references(Dives, #id, onDelete: KeyAction.setNull)();
  IntColumn get notedAt => integer()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};

  /// This child's own clock, stamped when it is marked pending, so the merge
  /// refuses a remote copy strictly older than the local one
  /// (SyncDataSerializer.parentGatedChildEntities).
  TextColumn get hlc => text().nullable()();
}

/// Dive centers/operators
class DiveCenters extends Table {
  TextColumn get id => text()();
  TextColumn get diverId => text().nullable().references(Divers, #id)();
  TextColumn get name => text()();
  TextColumn get street => text().nullable()(); // Street address
  TextColumn get city => text().nullable()();
  TextColumn get stateProvince =>
      text().nullable()(); // State, province, or region
  TextColumn get postalCode => text().nullable()();
  RealColumn get latitude => real().nullable()();
  RealColumn get longitude => real().nullable()();
  TextColumn get country => text().nullable()();
  TextColumn get phone => text().nullable()();
  TextColumn get email => text().nullable()();
  TextColumn get website => text().nullable()();
  TextColumn get affiliations =>
      text().nullable()(); // PADI, SSI, etc. comma-separated
  RealColumn get rating => real().nullable()();
  TextColumn get notes => text().withDefault(const Constant(''))();

  /// v249: fill hours for the trip fill forecast, minutes after local
  /// midnight; null when unknown.
  IntColumn get fillOpensAt => integer().nullable()();
  IntColumn get fillClosesAt => integer().nullable()();

  /// v313: the center is out of business (issue #3379). Kept for past dives
  /// and statistics; the picker leaves it out of nearby centers.
  BoolColumn get isPermanentlyClosed =>
      boolean().withDefault(const Constant(false))();

  /// v373: logo, a 512x512 square JPEG produced by
  /// `lib/core/services/images/profile_photo_codec.dart` (issue #4460).
  /// Stored on the row so it syncs with the center, as a buddy's photo does.
  BlobColumn get logo => blob().nullable()();

  /// v500: the center's stamp, a one-colour SVG document written by the
  /// stamp vectorizer, at most 64 KB (issue #6013). Stored on the row so it
  /// syncs with the center, as the logo does.
  TextColumn get stampSvg => text().nullable()();

  /// v414: when the diver last checked the centre's price list, epoch ms
  /// (issue #5286); null when never set.
  IntColumn get pricesAsOf => integer().nullable()();

  /// v570: when the center is open, as versioned JSON (OpeningHours, issue
  /// #4667); null when not recorded.
  TextColumn get openingHours => text().nullable()();

  /// v590: the number each agency gives the center (issue #5661), a JSON
  /// object from a name in [affiliations] to its number; null when none.
  TextColumn get affiliationNumbers => text().nullable()();

  /// v650: the center's WhatsApp number or link, as typed (issue #5660).
  TextColumn get whatsapp => text().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution
  /// (nullable: rows written before HLC rollout fall back to updatedAt).
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Junction table for a dive centre's tags (many-to-many, v414, issue
/// #5286), the twin of [SiteTags]. Surrogate uuid primary key, so a
/// re-inserted pair never collides with its predecessor's tombstone (#347);
/// the (dive_center_id, tag_id) unique index lives in tag_uniqueness.dart.
class DiveCenterTags extends Table {
  TextColumn get id => text()();
  TextColumn get diveCenterId =>
      text().references(DiveCenters, #id, onDelete: KeyAction.cascade)();
  TextColumn get tagId =>
      text().references(Tags, #id, onDelete: KeyAction.cascade)();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};

  /// This child's own clock, stamped when it is marked pending
  /// (SyncDataSerializer.parentGatedChildEntities).
  TextColumn get hlc => text().nullable()();
}

/// Dive site type vocabulary (v217, issue #1765). The twin of [DiveTypes]:
/// slug ids, built-ins (diverId null) seeded identically on every device by
/// `kSeedBuiltInSiteTypesSql` and never synced, custom types per diver.
class SiteTypes extends Table {
  TextColumn get id => text()(); // Unique identifier (slug)
  TextColumn get diverId =>
      text().nullable().references(Divers, #id)(); // null for built-ins
  TextColumn get name => text()();
  BoolColumn get isBuiltIn => boolean().withDefault(const Constant(false))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution.
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Junction table for a site's types (many-to-many, v217). Surrogate uuid
/// primary key, as [DiveDiveTypes]. `siteTypeId` has no foreign key for the
/// same reason as `DiveDiveTypes.diveTypeId`: a custom type can arrive by
/// sync after a junction row that references it.
class SiteSiteTypes extends Table {
  TextColumn get id => text()();
  TextColumn get siteId =>
      text().references(DiveSites, #id, onDelete: KeyAction.cascade)();
  TextColumn get siteTypeId => text()();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};

  /// This child's own clock, stamped when it is marked pending
  /// (SyncDataSerializer.parentGatedChildEntities).
  TextColumn get hlc => text().nullable()();
}

/// Junction table for a site's tags (many-to-many, v217), the twin of
/// [DiveTags].
class SiteTags extends Table {
  TextColumn get id => text()();
  TextColumn get siteId =>
      text().references(DiveSites, #id, onDelete: KeyAction.cascade)();
  TextColumn get tagId =>
      text().references(Tags, #id, onDelete: KeyAction.cascade)();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};

  /// This child's own clock, stamped when it is marked pending
  /// (SyncDataSerializer.parentGatedChildEntities).
  TextColumn get hlc => text().nullable()();
}

/// Junction table for expected species at dive sites (manual curation)
class SiteSpecies extends Table {
  TextColumn get id => text()();
  TextColumn get siteId =>
      text().references(DiveSites, #id, onDelete: KeyAction.cascade)();
  TextColumn get speciesId =>
      text().references(Species, #id, onDelete: KeyAction.cascade)();
  TextColumn get notes => text().withDefault(const Constant(''))();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};

  /// v210: this child's own clock, stamped when it is marked pending. The
  /// merge refuses a remote copy strictly older than the local one, so a
  /// stale full row from a peer cannot overwrite a newer local edit
  /// (SyncDataSerializer.parentGatedChildEntities).
  TextColumn get hlc => text().nullable()();
}

/// Diver-placed annotations on a dive site (slice 2 of the seascape
/// usefulness program): wrecks, moorings, entry/exit points,
/// swim-throughs, hazards, and typical-current arrows. Points only;
/// optional bearing (current direction, wreck orientation) and optional
/// depth (meters). Mutable LWW entity: carries its own hlc.
class SiteFeatures extends Table {
  TextColumn get id => text()();
  TextColumn get siteId =>
      text().references(DiveSites, #id, onDelete: KeyAction.cascade)();

  /// SiteFeatureType enum name. Plain text so rows from a newer build
  /// with unknown types survive; the UI renders a generic marker.
  TextColumn get type => text()();
  TextColumn get name => text().withDefault(const Constant(''))();
  RealColumn get latitude => real()();
  RealColumn get longitude => real()();

  /// 0-359 compass degrees; current direction or wreck orientation.
  RealColumn get bearingDeg => real().nullable()();

  /// Stored meters; displayed in the diver's unit.
  RealColumn get depthMeters => real().nullable()();
  TextColumn get notes => text().withDefault(const Constant(''))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution
  /// (nullable: rows written before HLC rollout fall back to updatedAt).
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// A shared dive site one diver profile has hidden from itself (v250, issue
/// #2594). The site stays in its owner's log and in every other profile. A
/// parent-gated child of `dive_sites`; both parents cascade.
@DataClassName('SiteHideRow')
class SiteHides extends Table {
  // coverage:ignore-start
  TextColumn get id => text()();
  TextColumn get siteId =>
      text().references(DiveSites, #id, onDelete: KeyAction.cascade)();
  TextColumn get diverId =>
      text().references(Divers, #id, onDelete: KeyAction.cascade)();
  IntColumn get createdAt => integer()();

  /// This child's own clock, stamped when it is marked pending
  /// (SyncDataSerializer.parentGatedChildEntities).
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  /// Leads with the profile: every read is "this profile's hidden sites".
  @override
  List<Set<Column>> get uniqueKeys => [
    {diverId, siteId},
  ];
  // coverage:ignore-end
}

/// A profile a site is shared with when it is not shared with everyone
/// (v311, issue #2151). "Everyone" stays `dive_sites.is_shared`; the two forms
/// never hold together for long (a reader that meets both treats the site as
/// shared with everyone). A parent-gated child of `dive_sites`, like
/// `site_hides`: no updated_at, its own clock, never updated in place (a
/// change of profile is a delete and a new row). Both parents cascade.
@DataClassName('SiteShareRow')
class SiteShares extends Table {
  // coverage:ignore-start
  TextColumn get id => text()();
  TextColumn get siteId =>
      text().references(DiveSites, #id, onDelete: KeyAction.cascade)();
  TextColumn get diverId =>
      text().references(Divers, #id, onDelete: KeyAction.cascade)();
  IntColumn get createdAt => integer()();

  /// This child's own clock, stamped when it is marked pending
  /// (SyncDataSerializer.parentGatedChildEntities).
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  /// Leads with the profile: every visibility read is "sites shared with
  /// this profile".
  @override
  List<Set<Column>> get uniqueKeys => [
    {diverId, siteId},
  ];
  // coverage:ignore-end
}
