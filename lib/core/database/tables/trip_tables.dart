/// Trips, liveaboards, itineraries, trip cylinders and trip checklists.
library;

// Table classes are pure drift DSL. build_runner reads the column
// getter bodies to generate the `$<Table>Table` subclasses, whose
// fields override the getters, so the bodies never run and no test
// can cover them.
// coverage:ignore-file

import 'package:drift/drift.dart';

import 'package:submersion/core/database/tables/diver_tables.dart';
import 'package:submersion/core/database/tables/equipment_tables.dart';
import 'package:submersion/core/database/tables/site_tables.dart';

/// Dive trips (group of dives at a destination)
class Trips extends Table {
  TextColumn get id => text()();
  TextColumn get diverId => text().nullable().references(Divers, #id)();
  TextColumn get name => text()();

  /// The first day as local midnight epoch ms, or null for a trip not dated
  /// yet. Null only with end_date (v442, issue #5287).
  IntColumn get startDate => integer().nullable()();

  /// The last day as local midnight epoch ms, or null for a trip not dated
  /// yet. Null only with start_date.
  IntColumn get endDate => integer().nullable()();
  TextColumn get location => text().nullable()();
  TextColumn get resortName => text().nullable()();
  TextColumn get liveaboardName => text().nullable()();
  TextColumn get tripType => text().withDefault(const Constant('shore'))();
  TextColumn get notes => text().withDefault(const Constant(''))();
  BoolColumn get isShared => boolean().withDefault(const Constant(false))();

  /// Return flight departure, wall-clock-as-UTC epoch ms (v142). Drives the
  /// remaining-dive-window countdown; null when the trip has no flight set.
  IntColumn get returnFlightAt => integer().nullable()();

  /// v202: overrides for the scrubber trip-margin estimate (phase 4).
  IntColumn get expectedDives => integer().nullable()();
  IntColumn get expectedRuntimeMinutes => integer().nullable()();

  /// v249: the fill forecast's inputs (issue #2325): how many divers breathe
  /// from the trip's cylinders, and a dives-per-day target (null derives
  /// it).
  IntColumn get diversSharingCylinders =>
      integer().withDefault(const Constant(1))();
  IntColumn get divesPerDayTarget => integer().nullable()();

  /// v325: the larger trip this one is a side trip of (issue #3658). No
  /// foreign key on purpose: a sync can deliver a side trip whose parent was
  /// deleted on another device, and readers treat that as no parent.
  TextColumn get parentTripId => text().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution
  /// (nullable: rows written before HLC rollout fall back to updatedAt).
  TextColumn get hlc => text().nullable()();

  /// The photo or video the diver chose to stand for this trip (issue
  /// #2023): a soft reference to a media row, no foreign key. A reader treats
  /// an id that no longer names a qualifying photo or video as no cover.
  TextColumn get coverMediaId => text().nullable()();

  /// v440: the trip's own visibility scale (issue #5543), a
  /// `VisibilityScalePreset` name; null is "Use my default", the diver's
  /// scales. A side trip with none reads its valid parent's.
  TextColumn get visibilityScale => text().nullable()();

  /// v440: the trip's Custom Excellent threshold in metres, read only while
  /// [visibilityScale] is `custom` and kept when it moves off, as the
  /// diver's custom thresholds are.
  RealColumn get visibilityExcellentM => real().nullable()();

  /// v440: the trip's Custom Good threshold in metres, below the Excellent
  /// one; read only while [visibilityScale] is `custom`.
  RealColumn get visibilityGoodM => real().nullable()();

  /// v440: the trip's Custom Moderate threshold in metres, above 0 and
  /// below the Good one; read only while [visibilityScale] is `custom`.
  RealColumn get visibilityModerateM => real().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Liveaboard-specific details, 1:1 with trips
class LiveaboardDetailRecords extends Table {
  TextColumn get id => text()();
  TextColumn get tripId => text().references(Trips, #id)();
  TextColumn get vesselName => text()();
  TextColumn get operatorName => text().nullable()();
  TextColumn get vesselType => text().nullable()();
  TextColumn get cabinType => text().nullable()();
  IntColumn get capacity => integer().nullable()();
  TextColumn get embarkPort => text().nullable()();
  RealColumn get embarkLatitude => real().nullable()();
  RealColumn get embarkLongitude => real().nullable()();
  TextColumn get disembarkPort => text().nullable()();
  RealColumn get disembarkLatitude => real().nullable()();
  RealColumn get disembarkLongitude => real().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution
  /// (nullable: rows written before HLC rollout fall back to updatedAt).
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Itinerary days for trip planning
class TripItineraryDays extends Table {
  TextColumn get id => text()();
  TextColumn get tripId => text().references(Trips, #id)();
  IntColumn get dayNumber => integer()();
  IntColumn get date => integer()(); // Unix timestamp
  TextColumn get dayType => text().withDefault(const Constant('diveDay'))();
  TextColumn get portName => text().nullable()();
  RealColumn get latitude => real().nullable()();
  RealColumn get longitude => real().nullable()();
  TextColumn get notes => text().withDefault(const Constant(''))();

  /// v249: the day's planned dives for the fill forecast; null derives it.
  IntColumn get plannedDives => integer().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution
  /// (nullable: rows written before HLC rollout fall back to updatedAt).
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Fetched historical weather for one trip day, stored for days whose dives
/// supply no weather of their own (surface days and dive-free itinerary days).
///
/// A separate table rather than columns on `trips` or `trip_itinerary_days` on
/// purpose: HLC conflicts resolve per row, so parking an automatic, derived
/// write on a row the diver also edits by hand would let a weather write race
/// a trip rename or an itinerary note edit and lose it. Weather owns its own
/// row and its own clock.
///
/// Metric storage throughout (celsius, m/s, bar); conversion to the diver's
/// units happens at display time.
class TripDayWeather extends Table {
  // coverage:ignore-start
  TextColumn get id => text()();
  TextColumn get tripId => text().references(Trips, #id)();

  /// UTC midnight for the day, as epoch milliseconds (milliseconds being the
  /// convention TripItineraryDays.date is written with).
  ///
  /// UTC rather than local: this column is half the row identity, and it
  /// feeds the derived id. A local midnight epoch differs in every timezone,
  /// so two devices would key the same trip day differently and never
  /// converge. Write it through tripDayMillis.
  IntColumn get date => integer()();

  /// The coordinates the lookup actually used, so a row records what it was
  /// fetched for even if the trip's sites later move.
  RealColumn get latitude => real()();
  RealColumn get longitude => real()();

  RealColumn get airTemp => real().nullable()(); // celsius
  TextColumn get cloudCover => text().nullable()(); // enum: CloudCover.name
  TextColumn get precipitation =>
      text().nullable()(); // enum: Precipitation.name
  RealColumn get windSpeed => real().nullable()(); // m/s
  TextColumn get windDirection =>
      text().nullable()(); // enum: CurrentDirection.name
  RealColumn get humidity => real().nullable()(); // 0-100
  RealColumn get surfacePressure => real().nullable()(); // bar

  /// Raw WMO weather code, kept so the description renders in the diver's
  /// locale at display time rather than frozen as English prose at fetch time.
  IntColumn get weatherCode => integer().nullable()();

  TextColumn get weatherSource =>
      text().withDefault(const Constant('openMeteo'))();
  IntColumn get fetchedAt => integer()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution
  /// (nullable: rows written before HLC rollout fall back to updatedAt).
  TextColumn get hlc => text().nullable()();
  // coverage:ignore-end

  @override
  Set<Column> get primaryKey => {id};
}

/// A cylinder slot the diver holds on a trip (v232, issue #2325): one of the
/// N bottles in the truck, not a specific bottle. A rental slot stands
/// alone; an owned cylinder links through [equipmentId] and copies its
/// specs here at creation. The operator's number for the bottle currently
/// in the slot rides on each fill event (TripCylinderEvents.bottleLabel), so
/// a swap at the fill station is one event, never a new row.
///
/// A child of trips with its own updatedAt and hlc, synced like
/// TripDayWeather. Metric storage (liters, bar); conversion happens at
/// display time.
@DataClassName('TripCylinderRow')
class TripCylinders extends Table {
  TextColumn get id => text()();
  TextColumn get tripId => text().references(Trips, #id)();

  /// The owned cylinder in this slot, if any. Deleting the item clears the
  /// link; the slot keeps the specs it copied.
  TextColumn get equipmentId => text().nullable().references(
    Equipment,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// The slot's name, or the owned bottle's mark: "Truck 3", "My HP100".
  TextColumn get label => text().withDefault(const Constant(''))();
  RealColumn get volume => real().nullable()(); // liters
  RealColumn get workingPressure => real().nullable()(); // bar
  TextColumn get material => text().nullable()(); // TankMaterial.name
  TextColumn get presetName => text().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  TextColumn get notes => text().withDefault(const Constant(''))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution.
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// The ledger of a trip cylinder slot (v232, issue #2325): a fill (where,
/// when, pressure, the mix ordered, what the analyzer read, the operator's
/// bottle number, what it cost) or an adjustment (a corrected pressure, a
/// "mark empty"). A dive's consumption is not a row here: it is the
/// dive_tanks.trip_cylinder_id link. The slot's current state is derived
/// from the two and never stored.
@DataClassName('TripCylinderEventRow')
class TripCylinderEvents extends Table {
  TextColumn get id => text()();
  TextColumn get tripCylinderId =>
      text().references(TripCylinders, #id, onDelete: KeyAction.cascade)();

  /// TripCylinderEventKind.name: fill or adjustment.
  TextColumn get kind => text()();

  /// The diver's wall clock as UTC epoch milliseconds, the frame
  /// dives.dive_date_time uses, so fills and dives order on one timeline.
  IntColumn get occurredAt => integer()();

  /// The operator's number for the bottle now in the slot (fills).
  TextColumn get bottleLabel => text().nullable()();

  /// Fill pressure, or the corrected current pressure (bar).
  RealColumn get pressure => real().nullable()();
  RealColumn get o2Percent => real().nullable()(); // the mix ordered
  RealColumn get hePercent => real().nullable()();
  RealColumn get analyzedO2 => real().nullable()(); // what the analyzer read
  RealColumn get analyzedHe => real().nullable()();
  TextColumn get diveCenterId => text().nullable().references(
    DiveCenters,
    #id,
    onDelete: KeyAction.setNull,
  )();
  RealColumn get cost => real().nullable()();

  /// Null means the diver's default currency, as the service cost defaults
  /// do; a NOT NULL default would make every fill silently claim USD.
  TextColumn get currency => text().nullable()();
  BoolColumn get isPackage => boolean().withDefault(const Constant(false))();
  TextColumn get note => text().withDefault(const Constant(''))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution.
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Reusable checklist templates for trip planning (issue #164)
class ChecklistTemplates extends Table {
  // coverage:ignore-start
  // Drift column getters run at build time via drift_dev, not at runtime, so
  // lcov never records hits (true of every Table class in this file).
  TextColumn get id => text()();
  TextColumn get diverId => text().nullable().references(Divers, #id)();
  TextColumn get name => text()();
  TextColumn get description => text().withDefault(const Constant(''))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution
  /// (nullable: rows written before HLC rollout fall back to updatedAt).
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
  // coverage:ignore-end
}

/// A visual grouping header for a checklist template's items (issue #3360).
/// Replaces the free-text `category` items used to carry; see
/// `TripChecklistSections` for the rationale, shared across all four
/// checklist section tables.
@DataClassName('ChecklistTemplateSectionRow')
class ChecklistTemplateSections extends Table {
  // coverage:ignore-start
  TextColumn get id => text()();
  TextColumn get templateId => text().references(ChecklistTemplates, #id)();
  TextColumn get title => text()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution.
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
  // coverage:ignore-end
}

/// Items belonging to a checklist template
class ChecklistTemplateItems extends Table {
  // coverage:ignore-start
  TextColumn get id => text()();
  TextColumn get templateId => text().references(ChecklistTemplates, #id)();
  TextColumn get title => text()();

  /// The section this item is grouped under, if any (issue #3360). Replaces
  /// the free-text `category` column.
  TextColumn get sectionId => text().nullable().references(
    ChecklistTemplateSections,
    #id,
    onDelete: KeyAction.setNull,
  )();
  TextColumn get notes => text().withDefault(const Constant(''))();

  /// Days before trip start the item is due (14 = "two weeks out").
  IntColumn get dueOffsetDays => integer().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution
  /// (nullable: rows written before HLC rollout fall back to updatedAt).
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
  // coverage:ignore-end
}

/// One of a trip's named checklists (issue #3356), e.g. "Dive equipment",
/// "Clothing", "Beach vacation". Each owns its own sections and items.
@DataClassName('TripChecklistRow')
class TripChecklists extends Table {
  // coverage:ignore-start
  TextColumn get id => text()();
  TextColumn get tripId => text().references(Trips, #id)();
  TextColumn get name => text()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution.
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
  // coverage:ignore-end
}

/// A visual grouping header for one checklist's items (issue #3360, scoped
/// to a single checklist since issue #3356). Replaces the free-text
/// `category` items used to carry: a section is now a row with its own
/// identity, so it can be created empty, renamed once instead of per item,
/// and reordered independently of its items.
@DataClassName('TripChecklistSectionRow')
class TripChecklistSections extends Table {
  // coverage:ignore-start
  TextColumn get id => text()();
  TextColumn get checklistId => text().references(TripChecklists, #id)();
  TextColumn get title => text()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution.
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
  // coverage:ignore-end
}

/// Checklist items (copied from templates or added ad hoc), belonging to one
/// of a trip's checklists (issue #3356).
class TripChecklistItems extends Table {
  // coverage:ignore-start
  TextColumn get id => text()();
  TextColumn get checklistId => text().references(TripChecklists, #id)();
  TextColumn get title => text()();

  /// The equipment row a gear item plans, whose packing for the trip
  /// (trip_equipment) is the item's tick while the trip can pack it: it
  /// exists, is not on the wishlist, and the trip's diver may use it. A soft
  /// reference: otherwise the item reads as a plain one, ticked by is_done,
  /// so deleted or unusable gear never strands it.
  TextColumn get equipmentId => text().nullable()();

  /// The section this item is grouped under, if any (issue #3360). Replaces
  /// the free-text `category` column; deleting the section does not delete
  /// or hide the item, it falls back to "no section".
  TextColumn get sectionId => text().nullable().references(
    TripChecklistSections,
    #id,
    onDelete: KeyAction.setNull,
  )();
  TextColumn get notes => text().withDefault(const Constant(''))();

  /// Absolute due date, resolved from the template offset at apply time.
  IntColumn get dueDate => integer().nullable()();

  /// The template's offset, days before the trip start (v442, issue
  /// #5287). Kept so an item applied to an undated trip gets its due date
  /// once the trip is dated; null for an item made by hand or before v442.
  IntColumn get dueOffsetDays => integer().nullable()();

  /// The tick, ignored while equipment_id names gear the trip can pack,
  /// whose trip_equipment row says instead whether it is packed.
  BoolColumn get isDone => boolean().withDefault(const Constant(false))();
  IntColumn get completedAt => integer().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution
  /// (nullable: rows written before HLC rollout fall back to updatedAt).
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
  // coverage:ignore-end
}

/// Gear packed for a trip (v248, issue #2338). A parent-gated child of
/// `trips`, modelled on `equipment_shares`: no updated_at, its own clock,
/// exported through the trip's clock plus pending marks. Any equipment type
/// may be packed. Both parents cascade.
@DataClassName('TripEquipmentRow')
class TripEquipment extends Table {
  // coverage:ignore-start
  TextColumn get id => text()();
  TextColumn get tripId =>
      text().references(Trips, #id, onDelete: KeyAction.cascade)();
  TextColumn get equipmentId =>
      text().references(Equipment, #id, onDelete: KeyAction.cascade)();

  /// The inventory ID of the packed bag on this trip. A soft reference
  /// lets the bag and its contents arrive independently during sync.
  TextColumn get bagEquipmentId => text().nullable()();

  /// The clock of the last bag assignment, apart from [hlc] so a copy from
  /// a peer that does not know bags never outranks one. Null when the bag
  /// was never set.
  TextColumn get bagHlc => text().nullable()();
  IntColumn get createdAt => integer()();

  /// This child's own clock, stamped when it is marked pending
  /// (SyncDataSerializer.parentGatedChildEntities).
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
    {tripId, equipmentId},
  ];
  // coverage:ignore-end
}

/// A shared trip one diver profile has hidden from itself (v250, issue
/// #2594). The trip stays in its owner's log and in every other profile. A
/// parent-gated child of `trips`, like `trip_equipment`: no updated_at, its
/// own clock, exported through pending marks. Both parents cascade.
@DataClassName('TripHideRow')
class TripHides extends Table {
  // coverage:ignore-start
  TextColumn get id => text()();
  TextColumn get tripId =>
      text().references(Trips, #id, onDelete: KeyAction.cascade)();
  TextColumn get diverId =>
      text().references(Divers, #id, onDelete: KeyAction.cascade)();
  IntColumn get createdAt => integer()();

  /// This child's own clock, stamped when it is marked pending
  /// (SyncDataSerializer.parentGatedChildEntities).
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  /// Leads with the profile: every read is "this profile's hidden trips".
  @override
  List<Set<Column>> get uniqueKeys => [
    {diverId, tripId},
  ];
  // coverage:ignore-end
}

/// A profile a trip is shared with when it is not shared with everyone
/// (v311, issue #2151). "Everyone" stays `trips.is_shared`; the two forms
/// never hold together for long (a reader that meets both treats the trip as
/// shared with everyone). A parent-gated child of `trips`, like
/// `trip_hides`: no updated_at, its own clock, never updated in place (a
/// change of profile is a delete and a new row). Both parents cascade.
@DataClassName('TripShareRow')
class TripShares extends Table {
  // coverage:ignore-start
  TextColumn get id => text()();
  TextColumn get tripId =>
      text().references(Trips, #id, onDelete: KeyAction.cascade)();
  TextColumn get diverId =>
      text().references(Divers, #id, onDelete: KeyAction.cascade)();
  IntColumn get createdAt => integer()();

  /// This child's own clock, stamped when it is marked pending
  /// (SyncDataSerializer.parentGatedChildEntities).
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  /// Leads with the profile: every visibility read is "trips shared with
  /// this profile".
  @override
  List<Set<Column>> get uniqueKeys => [
    {diverId, tripId},
  ];
  // coverage:ignore-end
}
