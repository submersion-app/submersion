import 'package:drift/drift.dart';

import 'package:submersion/core/database/raw_dive_data_codec.dart';
import 'package:submersion/core/database/tables/app_tables.dart';
import 'package:submersion/core/database/tables/buddy_tables.dart';
import 'package:submersion/core/database/tables/certification_currency_tables.dart';
import 'package:submersion/core/database/tables/change_log_tables.dart';
import 'package:submersion/core/database/tables/chart_preset_tables.dart';
import 'package:submersion/core/database/tables/cylinder_tables.dart';
import 'package:submersion/core/database/tables/dive_computer_connection_tables.dart';
import 'package:submersion/core/database/tables/dive_lab_tables.dart';
import 'package:submersion/core/database/tables/dive_plan_tables.dart';
import 'package:submersion/core/database/tables/dive_deco_status_tables.dart';
import 'package:submersion/core/database/tables/dive_derived_metrics_tables.dart';
import 'package:submersion/core/database/tables/dive_plan_mission_tables.dart';
import 'package:submersion/core/database/tables/dive_profile_tables.dart';
import 'package:submersion/core/database/tables/dive_health_tables.dart';
import 'package:submersion/core/database/tables/dive_energy_tables.dart';
import 'package:submersion/core/database/tables/dive_tables.dart';
import 'package:submersion/core/database/tables/diver_settings_tables.dart';
import 'package:submersion/core/database/tables/diver_tables.dart';
import 'package:submersion/core/database/tables/equipment_condition_tables.dart';
import 'package:submersion/core/database/tables/document_tables.dart';
import 'package:submersion/core/database/tables/equipment_location_tables.dart';
import 'package:submersion/core/database/tables/equipment_service_status_tables.dart';
import 'package:submersion/core/database/tables/equipment_set_bundle_tables.dart';
import 'package:submersion/core/database/tables/equipment_tables.dart';
import 'package:submersion/core/database/tables/identification_tables.dart';
import 'package:submersion/core/database/tables/insights_map_view_tables.dart';
import 'package:submersion/core/database/tables/marine_life_tables.dart';
import 'package:submersion/core/database/tables/media_equipment_tables.dart';
import 'package:submersion/core/database/tables/open_check_tables.dart';
import 'package:submersion/core/database/tables/owner_link_tables.dart';
import 'package:submersion/core/database/tables/media_diver_dismissal_tables.dart';
import 'package:submersion/core/database/tables/media_people_tables.dart';
import 'package:submersion/core/database/tables/media_tables.dart';
import 'package:submersion/core/database/tables/pre_dive_tables.dart';
import 'package:submersion/core/database/tables/quality_tables.dart';
import 'package:submersion/core/database/tables/insight_tables.dart';
import 'package:submersion/core/database/tables/species_revamp_tables.dart';
import 'package:submersion/core/database/tables/nearby_tables.dart';
import 'package:submersion/core/database/tables/held_media_tables.dart';
import 'package:submersion/core/database/tables/query_tables.dart';
import 'package:submersion/core/database/tables/rule_tables.dart';
import 'package:submersion/core/database/tables/safety_tables.dart';
import 'package:submersion/core/database/tables/service_tables.dart';
import 'package:submersion/core/database/tables/shared_library_tables.dart';
import 'package:submersion/core/database/tables/site_tables.dart';
import 'package:submersion/core/database/tables/sync_tables.dart';
import 'package:submersion/core/database/tables/tag_tables.dart';
import 'package:submersion/core/database/tables/track_tables.dart';
import 'package:submersion/core/database/tables/trip_course_tables.dart';
import 'package:submersion/core/database/tables/trip_site_wish_tables.dart';
import 'package:submersion/core/database/tables/site_type_dive_type_tables.dart';
import 'package:submersion/core/database/tables/dive_center_price_tables.dart';
import 'package:submersion/core/database/tables/buddy_group_tables.dart';
import 'package:submersion/core/database/tables/trip_cost_tables.dart';
import 'package:submersion/core/database/tables/trip_tables.dart';
import 'package:submersion/core/database/tables/weight_tables.dart';
import 'package:submersion/core/database/migrations/app_database_migrations.dart';

export 'package:submersion/core/database/tables/app_tables.dart';
export 'package:submersion/core/database/tables/buddy_tables.dart';
export 'package:submersion/core/database/tables/certification_currency_tables.dart';
export 'package:submersion/core/database/tables/chart_preset_tables.dart';
export 'package:submersion/core/database/tables/cylinder_tables.dart';
export 'package:submersion/core/database/tables/dive_health_tables.dart';
export 'package:submersion/core/database/tables/dive_energy_tables.dart';
export 'package:submersion/core/database/tables/dive_lab_tables.dart';
export 'package:submersion/core/database/tables/dive_plan_tables.dart';
export 'package:submersion/core/database/tables/dive_deco_status_tables.dart';
export 'package:submersion/core/database/tables/dive_derived_metrics_tables.dart';
export 'package:submersion/core/database/tables/dive_plan_mission_tables.dart';
export 'package:submersion/core/database/tables/dive_computer_connection_tables.dart';
export 'package:submersion/core/database/tables/dive_profile_tables.dart';
export 'package:submersion/core/database/tables/dive_tables.dart';
export 'package:submersion/core/database/tables/diver_tables.dart';
export 'package:submersion/core/database/tables/equipment_condition_tables.dart';
export 'package:submersion/core/database/tables/document_tables.dart';
export 'package:submersion/core/database/tables/equipment_location_tables.dart';
export 'package:submersion/core/database/tables/equipment_service_status_tables.dart';
export 'package:submersion/core/database/tables/equipment_set_bundle_tables.dart';
export 'package:submersion/core/database/tables/equipment_tables.dart';
export 'package:submersion/core/database/tables/identification_tables.dart';
export 'package:submersion/core/database/tables/insights_map_view_tables.dart';
export 'package:submersion/core/database/tables/marine_life_tables.dart';
export 'package:submersion/core/database/tables/media_equipment_tables.dart';
export 'package:submersion/core/database/tables/open_check_tables.dart';
export 'package:submersion/core/database/tables/owner_link_tables.dart';
export 'package:submersion/core/database/tables/media_diver_dismissal_tables.dart';
export 'package:submersion/core/database/tables/media_people_tables.dart';
export 'package:submersion/core/database/tables/media_tables.dart';
export 'package:submersion/core/database/tables/pre_dive_tables.dart';
export 'package:submersion/core/database/tables/quality_tables.dart';
export 'package:submersion/core/database/tables/insight_tables.dart';
export 'package:submersion/core/database/tables/species_revamp_tables.dart';
export 'package:submersion/core/database/tables/nearby_tables.dart';
export 'package:submersion/core/database/tables/held_media_tables.dart';
export 'package:submersion/core/database/tables/query_tables.dart';
export 'package:submersion/core/database/tables/rule_tables.dart';
export 'package:submersion/core/database/tables/safety_tables.dart';
export 'package:submersion/core/database/tables/service_tables.dart';
export 'package:submersion/core/database/tables/shared_library_tables.dart';
export 'package:submersion/core/database/tables/site_tables.dart';
export 'package:submersion/core/database/tables/sync_tables.dart';
export 'package:submersion/core/database/tables/tag_tables.dart';
export 'package:submersion/core/database/tables/track_tables.dart';
export 'package:submersion/core/database/tables/trip_course_tables.dart';
export 'package:submersion/core/database/tables/trip_site_wish_tables.dart';
export 'package:submersion/core/database/tables/site_type_dive_type_tables.dart';
export 'package:submersion/core/database/tables/dive_center_price_tables.dart';
export 'package:submersion/core/database/tables/buddy_group_tables.dart';
export 'package:submersion/core/database/tables/trip_cost_tables.dart';
export 'package:submersion/core/database/tables/trip_tables.dart';
export 'package:submersion/core/database/tables/weight_tables.dart';
export 'package:submersion/core/database/migrations/app_database_migrations.dart';

part 'database.g.dart';

// ============================================================================
// Database Class
// ============================================================================

/// Prefix of the deterministic id for a synthesized/backfilled primary data
/// source -- the row a dive gets when it has profile samples but no
/// dive_data_sources row (older file imports). Shared by the beforeOpen
/// backfill (`_backfillMissingDataSources`) and the read-time
/// synthesis ([DiveRepository.getProfilesByDataSource]) so the id a consumer
/// sees before the heal equals the id persisted afterward. Never change it:
/// existing databases already carry rows with this exact prefix.
const String kLegacyDataSourceIdPrefix = 'legacy-src-';

/// Full deterministic data-source id for [diveId]. See
/// [kLegacyDataSourceIdPrefix].
String legacyDataSourceId(String diveId) => '$kLegacyDataSourceIdPrefix$diveId';

@DriftDatabase(
  tables: [
    Divers,
    DiverSettings,
    Trips,
    Dives,
    DiveProfileSeries,
    DiveSites,
    DiveTanks,
    Equipment,
    DiveEquipment,
    DiveWeights,
    DiverWeightEntries,
    DivePlanEquipment,
    EquipmentSets,
    EquipmentSetItems,
    EquipmentSetGeofences,
    // What a set carries besides gear (v364, issue #4525)
    EquipmentSetIncludes,
    EquipmentSetWeightPresets,
    EquipmentSetCylinderConfigs,
    QualityFindings,
    EquipmentAttributes,
    EquipmentComponents,
    Species,
    Sightings,
    Media,
    MediaEnrichment,
    MediaSpecies,
    // Media tags (v309, issue #1970)
    MediaTags,
    // People tagged on photos and videos (v326, issue #1745)
    MediaPeople,
    // Found divers not to be asked about (v462, issue #5887)
    MediaDiverDismissals,
    // Gear linked to photos and videos (v395, issue #5046)
    MediaEquipment,
    // The records a photo, video or document belongs to (v433, issue #5272)
    MediaOwnerLinks,
    DocumentOwnerLinks,
    PendingPhotoSuggestions,
    MediaRepairLog,
    MediaIdentificationRuns,
    MediaIdentifications,
    MediaIdentificationCrops,
    MediaSmartAlbums,
    Settings,
    Buddies,
    DiveBuddies,
    Certifications,
    ServiceRecords,
    DiveCenters,
    Tags,
    DiveTags,
    DiveDiveTypes,
    DiveTypes,
    DiveRoles,
    // Several roles per person on a dive (v272, issue #1221)
    DiveDiverRoles,
    DiveBuddyRoles,
    // Custom certification agencies and levels (v261, issue #690)
    CustomCertificationAgencies,
    CustomCertificationLevels,
    TankPresets,
    WeightPresets,
    WeightPresetEntries,
    Transmitters,
    DiveComputers,
    DiveDataSources,
    ImportedFiles,
    DiveProfileEvents,
    DiveSafetyReviews,
    DiveSafetyFindings,
    EmergencyChambers,
    Incidents,
    DiveSensorSummaries,
    // Explore derived metrics (v247, issue #2195), local only
    DiveDerivedMetricsRows,
    DiveDecoStatus,
    EquipmentObservations,
    EquipmentFindings,
    EquipmentConditionReviews,
    GasSwitches,
    TankPressureSeries,
    TideRecords,
    // Apple Health readings per dive (v354, issue #637)
    DiveHealthRecords,
    // Active energy candidates and HealthKit export receipts.
    DiveEnergyRecords,
    DiveEnergyExports,
    // Site-species junction
    SiteSpecies,
    SiteFeatures,
    // Site classification (v217, issue #1765)
    SiteTypes,
    SiteSiteTypes,
    SiteTags,
    // Equipment tags (v219, issue #1942)
    EquipmentTags,
    // Equipment sharing and its event log (v234, issue #2046)
    EquipmentShares,
    EquipmentOwnershipEvents,
    // Equipment locations and their move log (v268)
    EquipmentLocations,
    EquipmentLocationMoves,
    // Equipment service cache for the query language (v242, issue
    // #2365), local only
    EquipmentServiceStatus,
    // Saved queries (v238, issue #2365)
    SavedQueries,
    // Dive Lab saved scenarios (v236)
    DiveScenarios,
    // Logbook rules and their run history (v301, issue #3513)
    Rules,
    RuleRuns,
    RuleRunChanges,
    // Training courses (v1.5)
    Courses,
    // Everyone who taught a course (v610, issue #5728)
    CourseInstructors,
    // Course requirement tracker (v121)
    CourseRequirements,
    CourseRequirementDives,
    // A dive's courses (v288, issue #2515)
    DiveCourses,
    // Sync tables
    SyncMetadata,
    SyncRecords,
    DeletionLog,
    SyncPeerCursors,
    LocalPublishStates,
    NearbyPeers,
    HeldMedia,
    // What launch remembers about the last full check (v465, issue #6053)
    OpenCheck,
    // Maps & Visualization
    CachedRegions,
    // Notifications
    ScheduledNotifications,
    // User-defined custom fields
    DiveCustomFields,
    // Liveaboard tracking (v2.0)
    LiveaboardDetailRecords,
    TripItineraryDays,
    TripDayWeather,
    // A trip's site wish list (v409)
    TripSiteWishes,
    // The courses taken on a trip (v520, issue #5913)
    TripCourses,
    // The diver's site type to dive type mapping (v422, issue #2026)
    SiteTypeDiveTypes,
    // Trip cost lines (v414, issue #5286)
    TripCosts,
    TripCostDives,
    ChecklistTemplates,
    // Multiple checklists per trip (v336, issue #3356)
    TripChecklists,
    // Checklist sections (v297-298, issue #3360)
    TripChecklistSections,
    TripChecklistItems,
    ChecklistTemplateSections,
    ChecklistTemplateItems,
    // Pre-dive checklists (spec 2026-07-16-pre-dive-checklist)
    PreDiveChecklistTemplates,
    // Checklist sections (v299, issue #3360)
    PreDiveChecklistTemplateSections,
    PreDiveChecklistTemplateItems,
    PreDiveSessions,
    PreDiveSessionSections,
    PreDiveSessionItems,
    // GPS surface track logging (discussion #289)
    GpsTracks,
    GpsTrackPointsLocal,
    // Measured underwater routes (spec 2026-09-10-underwater-nav-track-design.md,
    // issues #1195 and #1445)
    NavTracks,
    // Saved dive plans (planner redesign Phase 2)
    DivePlans,
    DivePlanTanks,
    DivePlanSegments,
    // Saved repetitive dive series (v341, issue #3565)
    DivePlanSeries,
    // DPV mission planner (v244, issue #2086)
    DivePlanMissions,
    DivePlanMissionLegs,
    DivePlanMissionMembers,
    // CSV import presets (local-only)
    CsvPresets,
    // Column view configuration
    ViewConfigs,
    FieldPresets,
    MediaSubscriptions,
    MediaSubscriptionState,
    NetworkCredentialHosts,
    MediaFetchDiagnostics,
    MediaStores,
    ConnectedAccounts,
    ServiceKinds,
    ServiceSchedules,
    CylinderConfigs,
    CylinderConfigItems,
    // Rental gear memory (v221, issue #2075)
    DiveCenterGearNotes,
    // Dive centre prices and tags (v414, issue #5286)
    DiveCenterPrices,
    DiveCenterTags,
    // Buddy groups, their members and buddy tags (v451, issue #5814)
    BuddyGroups,
    BuddyGroupMembers,
    BuddyTags,
    // Cylinder fill history (v228, issue #2334)
    CylinderFills,
    // Twin set pairings (v345, issue #4242)
    CylinderPairings,
    // Trip cylinder slots and their ledger (v232, issue #2325)
    TripCylinders,
    TripCylinderEvents,
    // Saved Connections maps (v235, issue #2322)
    ConnectionMaps,
    // Named dive profile chart presets (v620, issue #5504)
    ChartPresets,
    // Saved views of the Insights map (v880, issue #6431)
    InsightsMapViews,
    // Gear packed for a trip (v248, issue #2338)
    TripEquipment,
    // Download connections per dive computer (v279, issue #3106)
    DiveComputerConnections,
    // A profile's hidden shared trips and sites (v250, issue #2594)
    TripHides,
    SiteHides,
    TripShares,
    SiteShares,
    // Insight observation dismissals (v265)
    InsightObservationDismissals,
    // Species covers and ID practice (v383, issue #5027)
    SpeciesCovers,
    SpeciesPractice,
    // Certification currency (v271, issue #2267)
    CertificationCurrencyRules,
    CertificationCurrencyPrefs,
    CertificationCurrencyEvents,
    // Documents store (v277, issue #2613)
    Documents,
    DocumentPages,
    // Document tags (v309, issue #1970)
    DocumentTags,
    // Shared dive-site library (v289, issue #2567)
    SharedLibraries,
    SharedLibraryMembers,
    SharedLibraryMemberships,
    SharedSiteStates,
    // Shared library documents (v388, issue #4713)
    SharedDocumentStates,
    SharedSiteSuggestions,
    SharedLibraryBackups,
    LibrarySiteNotes,
    // Per-device change log (v332, issue #3922)
    ChangeLogContext,
    ChangeLogOperations,
    ChangeLogEvents,
    ChangeLogFields,
  ],
)
class AppDatabase extends _$AppDatabase {
  final void Function(int currentStep, int totalSteps)? onMigrationProgress;

  /// Whether this connection serves a background task. Its open repairs a
  /// structure it cannot read, and leaves everything else to the app.
  final bool headless;

  AppDatabase(super.e, {this.onMigrationProgress, this.headless = false});

  /// The current schema version as a static constant so that pre-open checks
  /// (e.g. version-mismatch guard) can reference it without an instance.
  static const int currentSchemaVersion = 880;

  /// The oldest schema whose reader can apply this build's sync payloads
  /// without loss or misinterpretation (the compatibility floor).
  ///
  /// Stamped into every published manifest's `schemaVersion` field, which
  /// shipped readers compare against their own schema to decide whether to
  /// hold a peer (changeset_reader.dart). Keeping the floor low lets older
  /// builds keep syncing across additive schema changes; the receiving-side
  /// overlay merge (issue #474) preserves columns an older peer omits, and
  /// test/core/services/sync/cross_version_roundtrip_test.dart locks that in.
  ///
  /// Raise this to the NEW schema version ONLY when a migration:
  ///  - drops, renames, or retypes an existing synced column,
  ///  - changes the meaning or units of an existing column's values,
  ///  - removes or folds a synced entity (the v147 buddyRoles case),
  ///  - tightens a constraint an old writer's payloads would violate.
  /// Do NOT raise it for new tables or synced entities, new nullable or
  /// defaulted columns, new indexes, dedupe passes, or data repairs that
  /// preserve meaning. When raising it, extend the round-trip test's
  /// projection so the new boundary stays covered.
  ///
  /// Raised 137 -> 160 by the service type unification: v160 renames the
  /// synced column service_records.service_type to service_category, which
  /// the first rule above classifies as breaking. Peers below 160 are held
  /// until they update. Note the gate is one-directional, so this does NOT
  /// protect us from THEIR payloads; SyncDataSerializer._withRenamedKeys
  /// carries the receiving-side tolerance.
  ///
  /// Raised 160 -> 170 by the SAC/RMV split: v170 renames the synced column
  /// diver_settings.sac_unit to gas_consumption_display and replaces its
  /// unit spellings with lane names, which the first two rules classify as
  /// breaking. Peers below 170 are held until they update. Their payloads
  /// still arrive here; _renamedWireKeys plus the value map in
  /// _applyDiverSettingDefaults carry the receiving-side tolerance.
  ///
  /// Raised 170 -> 183 by the packed profile series: v182 replaces the synced
  /// entities diveProfiles and tankPressureProfiles with diveProfileSeries and
  /// tankPressureSeries, which the first rule above classifies as breaking.
  /// Peers below 183 are held until they update. Their payloads still arrive
  /// here; SyncData keeps the two legacy keys inbound-only and
  /// SyncDataSerializer.packLegacySamples packs them into series on apply.
  ///
  /// 183 rather than 182, even though 182 is the rung that made the change:
  /// no released build was ever stamped 182. Shipped devices are at 180, the
  /// 181 rung shipped in PR #1390, and 182 and 183 land in the same release,
  /// so nothing in the fleet is held by 183 that 182 did not already hold.
  /// The extra step records that v183, not v182, is the rung that drops the
  /// legacy tables and purges their `deletion_log` rows. The floor is stamped
  /// on this device's own payloads and only holds readers below it; the gate
  /// is one-directional and does nothing to inbound payloads from an older
  /// peer. See `_purgeLegacySampleBookkeeping` in the migration library for
  /// why those inbound legacy rows stay safe without the purged tombstones.
  ///
  /// Raised 183 -> 210 by the cylinder gear link: v210 lets a gear item a
  /// cylinder is linked to be deleted (dive_tanks.equipment_id now sets null
  /// on delete), so this build publishes equipment tombstones an older
  /// reader cannot apply. Its code deletes the equipment row directly under
  /// the old NO ACTION link, the delete fails, the sync moves past it, and
  /// the item lingers there for good. That is an old reader misapplying our
  /// payload, which is what this floor exists to prevent. Peers below 210
  /// are held until they update. Their own payloads still arrive here, and
  /// a live tank row still pointing at an item deleted here has its link
  /// cleared by [SyncService.parentRefs].
  ///
  /// Raised 210 -> 224 by the media fact clocks: v224 splits a media row's
  /// device-stamped facts (the upload stamps and the verification pair) onto
  /// their own clocks, so this build publishes a media row whose ROW clock
  /// did not move when only its facts changed. An older reader knows nothing
  /// of the fact clocks and applies media as a blind upsert, so it would take
  /// the whole row and overwrite a caption it holds that is newer than ours.
  /// That is an old reader misapplying our payload, which is what this floor
  /// exists to prevent. Peers below 224 are held until they update; their own
  /// payloads still arrive here, and this build's merge reads a missing fact
  /// clock as the row clock, so an old peer's writes still order correctly
  /// (media sync program spec 5.1).
  ///
  /// Raised 224 -> 240 by scoped event tombstones (#1926): this build
  /// replaces the per-row tombstones a split, re-import or re-parse wrote for
  /// a dive's events with one tombstone for the whole set. An older reader
  /// knows nothing of the scope type and stores it as an inert unknown
  /// entity, so the events it names stay on that device for good. That is an
  /// old reader misapplying our payload, which is what this floor exists to
  /// prevent. Peers below 240 are held until they update; their own payloads
  /// still arrive here, and the merge's scope guard keeps their copies of
  /// deleted events from coming back.
  ///
  /// Raised 240 -> 275 by the decimal start pressure (#3091): v275 retypes
  /// the synced column diver_settings.default_start_pressure from INTEGER
  /// to REAL, which the first rule above classifies as breaking. An older
  /// reader decodes the field with a hard int cast in DiverSetting.fromJson,
  /// so a start pressure entered in psi (206.84 bar for 3000 psi) would
  /// throw there. Peers below 275 are held until they update. Their own
  /// payloads still arrive here and decode cleanly: drift's fromJson widens
  /// an int to a double.
  ///
  /// Raised 275 -> 280 by the WebDAV backend (#2361): AccountKind.webdav is
  /// a new value in the synced column connected_accounts.kind, and every
  /// build before 280 decodes that column with AccountKind.values.byName,
  /// which throws on a name it does not know. Schema 280 changes no data; it
  /// exists so the floor can rise past the 275 to 279 betas. From 280 on
  /// the accounts repository skips unknown kinds, so later kinds need no
  /// floor bump of their own.
  ///
  /// Raised 280 -> 297 by checklist sections (#3360): v297 drops the synced
  /// column trip_checklist_items.category, replacing it with a reference to
  /// a new trip_checklist_sections row, which the first rule above
  /// classifies as breaking (a dropped column, not a rename an older reader
  /// could still decode). Peers below 297 are held until they update. Their
  /// own payloads still arrive here, carrying `category` and no
  /// `sectionId`; the existing #474 overlay (see above) refills the omitted
  /// `sectionId` key from the local row before merging, so an old peer's
  /// edit cannot null out a section this device already backfilled. See
  /// cross_version_roundtrip_test.dart for the matching projection.
  /// (v292 is shared_libraries.removals_json from #3481, v294 clears
  /// duplicated certification photos, v295 is connected_accounts.nickname
  /// from #3522, and v296 is the media color-correction columns from #3520;
  /// all additive or non-synced, so none of them raise the floor on their
  /// own. v293 is claimed by the accounts work, #3482.)
  ///
  /// Raised 297 -> 298 by the same change applied to
  /// checklist_template_items.category (issue #3360), one rung later for
  /// the template side of the same concept. Same reasoning, same overlay
  /// protection, one rung per table group rather than one combined bump.
  ///
  /// Raised 298 -> 299 by the same change applied to
  /// pre_dive_checklist_template_items.section (issue #3360), one rung
  /// later for the pre-dive template side.
  ///
  /// Raised 299 -> 300 by the same change applied to
  /// pre_dive_session_items.section (issue #3360), the last of the four
  /// checklist-sections table groups.
  ///
  /// Raised 300 -> 308 by the planner Setup defaults (#3552): v305, v306
  /// and v308 drop NOT NULL from synced dive_plans and dive_plan_missions
  /// columns (rates, SAC, gradient factors, reserve, battery reserve, walk
  /// speed), and this build writes NULL there to mean "follow the diver's
  /// Settings". Every build before 305 decodes those columns with a
  /// non-nullable DivePlan.fromJson / DivePlanMission.fromJson, which
  /// throws on null, so the second rule above classifies the change as
  /// breaking. Peers below 308 are held until they update. Their own
  /// payloads still arrive here and decode cleanly: a concrete value is a
  /// valid override in the nullable columns.
  ///
  /// Raised 308 -> 336 by multiple checklists per trip (#3356): v336
  /// renames the synced columns trip_checklist_sections.trip_id and
  /// trip_checklist_items.trip_id to checklist_id (now a reference to the
  /// new trip_checklists row rather than the trip directly), which the
  /// first rule above classifies as breaking the same way the v160 and
  /// v170 column renames did. Peers below 336 are held until they update.
  /// Their own payloads still arrive here, along with every base published
  /// before the update: withCurrentWireKeys points a tripId-shaped row at
  /// its trip's default checklist, and the serializer creates that
  /// checklist when this device does not hold it yet.
  ///
  /// Raised 336 -> 350 by sighting abundance (#4337): v350 adds the synced
  /// column sightings.abundance, where null means the count is exact and
  /// `seen` or a REEF group means it is not. A peer below 350 stores a Seen
  /// or group sighting as its count alone (1). Once that peer upgrades, the
  /// new column is null there, and its next edit of the sighting publishes
  /// an explicit null, which the merge applies as a real value (only an
  /// omitted key is refilled from the local row), turning the sighting into
  /// an exact 1 on every device. Peers below 350 are held until they
  /// update. Their own payloads still arrive here and decode cleanly: a
  /// missing abundance is null, an exact count.
  ///
  /// Raised 350 -> 378 by the marks on a species tag the app applied
  /// (#4727): v378 adds the synced columns media_species.unconfirmed,
  /// created_sighting and created_species, where null is the diver's own
  /// tag. A peer below 378 stores an app-applied tag as a plain tag. Once
  /// that peer upgrades, the columns are null there, and its next full
  /// publish sends them as explicit nulls, which the merge applies as real
  /// values (only an omitted key is refilled from the local row), silently
  /// confirming the app's tags on every device. Peers below 378 are held
  /// until they update. Their own payloads still arrive here and decode
  /// cleanly: a missing column is null, the diver's own tag.
  ///
  /// Raised 378 -> 381 by syncing marine life results (#4876): v381 gives
  /// media_identification_runs and media_identifications their clocks and
  /// adds media_identification_crops. A peer below 381 drops those keys and
  /// moves its cursor past the changesets that carry them, so once it
  /// upgraded it would never receive the results published before (nothing
  /// triggers a full resync in normal use): the device that analysed
  /// usually updates first. Held below the floor, it reads them all once it
  /// updates. Its own payloads still arrive here and decode cleanly.
  ///
  /// Raised 381 -> 384 by gear on trip checklists (#4934): a v384 item with
  /// an equipment link is done when that gear is packed for the trip, and
  /// its own is_done column is ignored. A peer below 384 drops the link and
  /// reads the stale is_done, so it shows packed gear as not packed, and a
  /// tick there writes is_done without packing anything. Held below the
  /// floor until it updates. Its own payloads still arrive here and decode
  /// cleanly: a missing link is null, a plain item.
  ///
  /// Raised 384 -> 386 for derived course requirements: older readers treat
  /// the new kinds as manually credited dives and discard the conditions.
  /// Holding those readers also prevents them from publishing explicit nulls
  /// for the discarded conditions after they upgrade.
  ///
  /// Raised 386 -> 398 by site-derived dive values (#5040): from v398 a
  /// dive's altitude reads through to its site, so linking a site stores
  /// none on the dive and the rung clears the copies older builds made. A
  /// peer below 398 reads only the dive's own altitude, so it would show a
  /// dive linked here with no altitude and replay its deco at sea level.
  /// Held below the floor until it updates. Its own payloads still arrive
  /// here, and the copies they carry are cleared after the apply.
  ///
  /// Raised 398 -> 402 by the time on a sighting (#5092): v402 adds the
  /// synced column sightings.seen_at_seconds, where null is no time. A peer
  /// below 402 drops the time. Once that peer upgrades, the column is null
  /// there, and its next edit of the sighting publishes an explicit null,
  /// which the merge applies as a real value (only an omitted key is
  /// refilled from the local row), erasing the diver's time on every
  /// device. Peers below 402 are held until they update. Their own payloads
  /// still arrive here and decode cleanly: a missing time is null.
  ///
  /// Raised 402 -> 411 by the plan's printed runtime (#5240): v411 adds the
  /// synced column dive_plans.summary_printed_runtime_minutes, which must
  /// describe the plan's current summary_runtime_seconds. A reader below
  /// 411 that edits a plan would publish a new runtime without it. Peers
  /// below 411 are held until they update. Their own payloads still arrive
  /// here: overlayOntoLocal clears the printed runtime when such a payload
  /// changes the plan's runtime, so the lists round the total instead of
  /// showing the old plan's figure.
  ///
  /// Raised 411 -> 433 by owner links (#5272): from v433 a photo, video or
  /// document names its owners in media_owner_links and
  /// document_owner_links, and its old single owner columns are null (but
  /// for an owner a sync has not brought yet, #5719). A reader below 433
  /// would see every such item as having no owner, and its orphan sweep
  /// would delete them a day later and sync the deletions back. Peers below
  /// 433 are held until they update. Their own payloads still arrive here:
  /// the old columns keep their JSON keys, and a trigger turns what they
  /// write into links (assertLegacyOwnerTriggers).
  ///
  /// Raised 433 -> 442 by trips without dates (#5287): from v442 a trip may
  /// have no start or end date. A reader below 442 holds both columns as
  /// NOT NULL, so it would reject such a row or fail to map it. Peers below
  /// 442 are held until they update. Their own payloads still arrive here:
  /// they always carry both dates. The same rung adds the synced
  /// trip_checklist_items.due_offset_days, which older payloads omit.
  ///
  /// Raised 442 -> 540 by animal groups (#5692): v540 adds the synced column
  /// species.is_group, where false is one species. A peer below 540 drops
  /// the flag. Once that peer upgrades, the column is false there, and its
  /// next edit of the entry publishes an explicit false, which the merge
  /// applies as a real value (only an omitted key is refilled from the local
  /// row), turning the group into a species on every device. Peers below 540
  /// are held until they update. Their own payloads still arrive here and
  /// decode cleanly: a missing flag keeps this device's, or is false for an
  /// entry new here.
  ///
  /// Raised 540 -> 590 by the numbers agencies give a dive center (#5661):
  /// v590 adds the synced column dive_centers.affiliation_numbers, where
  /// null is no numbers. A peer below 590 drops them. Once that peer
  /// upgrades, the column is null there, and its next edit of the center
  /// publishes an explicit null, which the merge applies as a real value
  /// (only an omitted key is refilled from the local row), erasing the
  /// numbers on every device. Peers below 590 are held until they update.
  /// Their own payloads still arrive here and decode cleanly: a missing key
  /// keeps this device's numbers, or is none for a center new here.
  ///
  /// Raised 590 -> 640 by courses without dates (#5677): v640 makes the
  /// synced course start date nullable. A peer below 640 still requires it,
  /// so storing a planned course without a date fails there. Those peers are
  /// held until they update. Their own payloads still arrive here and decode
  /// cleanly: they always carry a date.
  ///
  /// Raised 640 -> 650 by a dive center's WhatsApp number (#5660): v650 adds
  /// the synced column dive_centers.whatsapp, where null is none. A peer
  /// below 650 would drop it and later erase it on every device, as with
  /// the affiliation numbers above, so it is held until it updates. Its own
  /// payloads still arrive here and decode cleanly: a missing key keeps this
  /// device's number.
  ///
  /// Raised 650 -> 690 by fill cards (#6093): v690 adds the synced columns
  /// dive_tanks.fill_card_id and fill_card_fills, where null is no card. A
  /// peer below 690 drops them. Once that peer upgrades, both are null
  /// there, and its next edit of the tank publishes explicit nulls, which
  /// the merge applies as real values (only an omitted key is refilled from
  /// the local row), taking the fills off the card on every device. Peers
  /// below 690 are held until they update. Their own payloads still arrive
  /// here and decode cleanly: a missing key keeps this device's link, or is
  /// none for a tank new here.
  ///
  /// Raised 690 -> 780 by gear sales (#6254): v780 adds the synced columns
  /// equipment.buyer_buddy_id, buyer_dive_center_id, sale_price and
  /// sale_currency, where null is no sale recorded. A peer below 780 would
  /// drop them and later erase them on every device, as with the fill cards
  /// above, so it is held until it updates. Its own payloads still arrive
  /// here and decode cleanly: a missing key keeps this device's sale.
  static const int minimumCompatibleSchemaVersion = 780;

  /// Every schema version that has a migration block in onUpgrade.
  /// Used to calculate progress step counts. When adding a new migration,
  /// append the new version number here.
  static const List<int> migrationVersions = [
    2,
    3,
    4,
    5,
    6,
    7,
    8,
    9,
    10,
    11,
    12,
    13,
    14,
    15,
    16,
    17,
    18,
    19,
    20,
    21,
    22,
    23,
    24,
    25,
    26,
    27,
    28,
    29,
    30,
    31,
    32,
    33,
    34,
    35,
    36,
    37,
    38,
    39,
    40,
    41,
    42,
    43,
    45,
    46,
    47,
    48,
    49,
    50,
    51,
    52,
    53,
    54,
    55,
    56,
    57,
    58,
    59,
    60,
    61,
    62,
    63,
    64,
    65,
    66,
    67,
    68,
    69,
    70,
    71,
    72,
    73,
    74,
    75,
    76,
    77,
    78,
    79,
    80,
    81,
    82,
    83,
    84,
    85,
    86,
    87,
    88,
    89,
    90,
    91,
    92,
    93,
    94,
    95,
    96,
    97,
    98,
    99,
    100,
    101,
    102,
    103,
    104,
    105,
    106,
    107,
    108,
    109,
    110,
    111,
    112,
    113,
    114,
    // v120 claimed in-worktree for the planner Subsurface-parity columns;
    // 115-119 belong to other branches and interleave at merge time.
    120,
    // v121: course requirement tracker tables (renumbered from v114 at merge
    // time; v114 became the tombstone-GC migration on main).
    121,
    // v122: gear service ledger (renumbered from v115 as main advanced past
    // it; see schema-version ladder).
    122,
    // v123: post-dive safety review tables + diver safety settings columns
    // (renumbered from v115 as main advanced past it at merge time).
    123,
    // v124: equipment type-specific attributes (renumbered from v115/v123 as
    // main advanced past it at merge time; see schema-version ladder).
    124,
    // v125: diver_settings.no_fly_preset column (safety phase 2, no-fly
    // countdown). Renumbered from v117/v124 as main advanced past it at merge
    // time.
    125,
    // v126: emergency_chambers table + emergency card settings columns
    // (renumbered from v118 as main advanced past it at merge time).
    126,
    // v127: incidents table (near-miss log, safety phase 4). Renumbered from
    // v119 as main advanced past it at merge time.
    127,
    // v128: pre-dive checklist tables + built-in template seeds (renumbered
    // from v117/v127 as main advanced past it at merge time).
    128,
    // v129: quality_findings table for the Data Quality Assistant (renumbered
    // from v118 as main advanced past it at merge time).
    129,
    // v130: media_enrichment.hlc so a photo's depth/time association syncs.
    130,
    // v131: reconcile legacy service intervals edited after the v122 backfill
    // into General service clocks (deletion-log guarded).
    131,
    // v132: backfill dives whose bottom_time was wrongly stored equal to
    // runtime by older imports, recomputing it from the primary profile.
    132,
    // v133: deco stop band columns on diver_settings (renumbered from v130 as
    // main advanced past it at merge time).
    133,
    // v134: media compressed-rendition columns (adjustable upload quality
    // Phase A). Renumbered from v130 as main advanced past it at merge time.
    134,
    // v135: color accent toggle columns on diver_settings.
    135,
    136,
    // v137: dives.weather_code, plus a one-time clear of the English weather
    // prose this app generated itself so it can be re-rendered localized.
    137,
    // v138 is reserved by the divelogs.de branch (connected_accounts.diver_id).
    // v139: cylinder_configs + cylinder_config_items (reusable diluent and
    // bailout setups).
    139,
    // v140: media.retain_in_library (Media section Phase 1).
    140,
    // v141: diver_settings.default_currency (default currency for priced
    // items). Renumbered from v138 and then v139 as those went to the
    // divelogs.de branch and the cylinder configs respectively.
    141,
    // v142: trips.return_flight_at (return-flight dive-window countdown).
    142,
    // v143: media_repair_log (per-device) + media_smart_albums (synced),
    // Media section Phase 5. Main reserved this number for PR #894 and
    // continued at v144, so it lands here without renumbering.
    143,
    // v144: dives.visibility_meters plus the diver_settings visibility scale
    // calibration columns (measured visibility replaces the tropical-biased
    // bucket enum).
    144,
    // v145: gps_tracks provenance, label, and non-destructive trim bounds.
    // Renumbered from v144 as main took that step for the visibility scale
    // work at merge time.
    145,
    // v146: recompute machine-derived bottom times that the retired
    // square-profile heuristic collapsed on multilevel dives.
    146,
    // v147: fold buddy_roles (professional credentials, issue #395) into
    // buddy-owned certifications rows and drop the table (spec
    // 2026-08-08-buddy-professional-roles-fold). Originally authored as v145;
    // renumbered when PR #908 reserved 145 and v146 landed first.
    147,
    // v148: site media attachments (issues #211/#627): media(site_id) query
    // index plus the site-side dedupe cleanup and partial unique index
    // mirroring the dive-side v38 pair.
    148,
    // v149: duplicate tags (issue #1032): collapse `tags` rows sharing a
    // (diver scope, case-folded name) and `dive_tags` rows sharing a
    // (dive, tag), then add the two unique indexes that stop them recurring.
    149,
    // v150: diver_settings.coordinate_format (issue #1041): the diver's GPS
    // coordinate notation. Presentational only -- coordinates stay decimal
    // degrees in storage.
    150,
    // v151: diver_settings.seascape_appearance (PR #1073): the seascape
    // terrain appearance knobs as one JSON blob, per-diver so they sync.
    // Nullable so pre-v151 rows can adopt the legacy device-local pref.
    151,
    // v152: site_features (seascape program slice 2): diver-placed
    // annotations on a site, synced LWW.
    152,
    // v153 (issue #810): raw O2 cell output in millivolts on dive_profiles.
    153,
    // v154 (issue #1104): dive_sites.entry_method / exit_method, the site's
    // typical way in and out of the water.
    154,
    // v155 (issue #828): gas model preference on diver_settings, selecting
    // ideal or real gas for every pressure-to-volume conversion. Renumbered
    // from 154, which #1104 claimed first on main.
    155,
    // v156: dive_plan_tanks.is_travel_gas: flags a cylinder as also
    // breathed on the descent, independent of its role, so the lost-gas
    // contingency can cover stage/deco/diluent/pony/etc. cylinders used
    // that way. Renumbered from 155, which #828 claimed first on main.
    156,
    // v157 (issue #829): default service price on service_kinds and
    // service_schedules, prefilled when a maintenance record is logged.
    // Renumbered from 154 and then 156, which #1104, #828 and #1127 claimed
    // first on main.
    157,
    // v158 (issue #1149): owning-source FK on dive_profiles. Renumbered
    // from 154 and then 156, which #1104, #1127 and #829 claimed first
    // on main.
    158,
    // v159 (issue #1177): dive_data_sources.time_offset_seconds, the shift
    // multi-computer consolidation applied to a folded-in source's timeline.
    // Without it a re-parse re-inserts the secondary strand on the raw
    // download's clock and it slides away from the primary's. Renumbered
    // from 158, which #1149 claimed first on main.
    159,
    // v160 (service type unification): service_kinds.default_category, the
    // category prefilled when a maintenance record is logged, plus the
    // service_records.service_type -> service_category rename. Renumbered
    // from 158 and then 159, which #1149 and #1177 claimed first on main.
    160,
    // v161: diver_settings.default_show_o2_cell_mv, a persisted default for
    // the per-cell O2 mV toggle on the profile chart (issue #1235).
    161,
    // v163: diver_settings.default_show_estimated_tank_pressure, the switch
    // that suppresses synthesized "(est.)" tank pressure lines on the profile
    // chart (issue #731). v162 is skipped rather than missing: main was at
    // v161 when that branch was cut, and this branch had already written 162.
    // Two branches writing the same scalar auto-merge with no conflict
    // marker, so #731 took 163 instead and 162 stays permanently unused.
    163,
    // v164: media.manual_elapsed_seconds, the diver's own placement of a
    // media item in the dive when its capture time is wrong (issue #1090).
    // Renumbered from 162, which #731 landed past while this branch was open.
    164,
    // v165: diver_settings.trim_tank_pressure_at_surfacing, which decides
    // whether an import reads cylinder end pressure at the moment of
    // surfacing rather than at the end of the recording (issue #1092).
    // Renumbered from 163, which #731 landed on main while this branch
    // was open. Main reserved this number while the branch was open, so it
    // lands here without renumbering.
    165,
    // v166: diver_settings.place_name_language, the synced language used for
    // reverse-geocoded country/region/town/body of water (issue #1187).
    // Renumbered from 162, which #731 landed past while this branch was open.
    166,
    // v167 is likewise absent: it is claimed by issue #1269 (PR #1276) on a
    // branch that is still open.
    // v168 (issue #638): buddies.is_favorite, so frequently-dived buddies can
    // be pinned to the top of the "Add buddy" picker regardless of sort.
    // Renumbered from 161, which #1235 landed on main while this branch was
    // open.
    168,
    // v170: diver_settings.sac_unit -> gas_consumption_display (a lane
    // choice: sac, rmv, both) plus the rewrite of saved dive-table layouts
    // that named the old sacRate column (discussions #354, #803). 167 and 169
    // are deliberately absent, not missing: 167 is permanently skipped (main
    // landed 168 past it, so PR #1276 moved its rung up), and 169 belongs to
    // PR #1320 (dive-computer gear twins).
    170,
    // v171: trip_day_weather, fetched historical weather for trip days whose
    // dives supply none. Renumbered from 168, which PR #1237 (issue #638,
    // buddies.is_favorite) had already claimed and pushed; that claim was
    // local and unpushed when this branch picked its number, so an open-PR
    // scan could not see it.
    // 165, 167 and 169 are deliberately absent, not missing: 165 is claimed by
    // PR #1290, while 167 and 169 are permanently skipped. main landed past
    // both while their branches were open, so PR #1276 moved to 173 and
    // PR #1320 to 175. This ladder is non-contiguous by design; the audit
    // asserts monotonic, unique, and scalar == max, never contiguous.
    171,
    // v173: dive_types.short_name, an optional diver-set abbreviation for
    // custom dive types (mirrors the fixed built-in abbreviations). Issue
    // #1269 (this PR). Renumbered up from 167, then 171, as main kept
    // landing past this branch's claim while it was open; main's own v171
    // comment above already reserves 173 for this PR, so that's the number
    // landed here directly.
    173,
    // v174: dive_types.show_in_detail_header and dive_types.show_in_list_view,
    // per-type toggles for which badge rows a diver's types appear in.
    // Issue #1269 follow-up.
    174,
    // v175 (gear twins): dive_computers.equipment_id, the equipment row that
    // represents a registered computer as gear, so a downloaded dive lists the
    // computer that logged it alongside the rest of the diver's kit. Issue
    // #1320. Renumbered from 169: main reserved 169 for this branch but landed
    // 170 past it, and a rung below the shipped version never runs its
    // onUpgrade step, so the gear-twin backfill would silently never execute.
    // 171, 173 and 174 then landed as well (trip_day_weather and the two
    // dive_types columns above), so this takes 175, which main's own v171
    // comment already reserves for it. 169 is now permanently skipped, as are
    // 162 and 167.
    175,
    // v177: GTR settings on diver_settings and the dive_profiles.rbt
    // minutes-to-seconds repair.
    177,
    // v178: one dive_dive_types row per (dive, type), collapsing the
    // duplicates the unguarded v92 seed minted on every device and the sync
    // merge then unioned by row id. Issue #1360. (That comment originally
    // recorded PR #1328 as holding 176; #1328 has since moved to 179, the
    // rung below.)
    178,
    // v179: dives.site_suggestion_dismissed_at, the synced per-dive dismissal
    // of the photo / dive-computer site suggestion. Renumbered twice while
    // this branch was open -- from 172 when main landed 173-175, then from
    // 176 when main landed 177 (GTR) -- because a rung below the shipped
    // version never runs its onUpgrade step: a database already at the
    // shipped version gains the column only through the beforeOpen backstop.
    // 178 shipped with the dive-type uniqueness work while this branch was
    // open, so this sits above it. 162, 167, 169 and 176 are skipped; the
    // ladder is non-contiguous by design.
    179,
    // v180 (statistics exclusion): dives.excluded_from_stats and
    // dives.excluded_from_gas_stats, letting a diver keep a dive in the
    // logbook while removing it from statistics. Issues #526 and #1272.
    // Renumbered from 178: main landed 178 (dive-type uniqueness) and 179
    // (site-suggestion dismissal) while this branch was open, and a rung
    // at or below the shipped version never runs its onUpgrade step.
    // Column-only rung with no backfill, so the beforeOpen backstop is
    // safe to re-run.
    180,
    // v181: divers.photo and buddies.photo, the profile photo blobs. Claimed
    // against origin/main at 180, having been renumbered from 180 when PR
    // #1374 (statistics exclusion) landed and took that rung while this
    // branch held only its design docs. A rung at or below the shipped
    // version merges with no conflict marker and its onUpgrade step then
    // never runs, so re-verify this number if this branch sits open while
    // main advances again.
    181,
    // v182 (packed profile series, spec 2026-08-28-profile-sample-storage):
    // dive_profile_series and tank_pressure_series, one zlib columnar blob
    // per (dive, computer, source, is_primary) group and per (dive, tank,
    // computer) group, packed from the row-per-sample tables by
    // packLegacyProfileRows with ids derived from the identity tuple so every
    // device converges (the #1360 lesson). The legacy tables stay until the
    // consumers move; the same PR retires them in a later plan. 176 remains
    // skipped; the ladder is non-contiguous by design. Numbered 182 because
    // PR #1390 (profile photos) took 181.
    182,
    // v183 (packed profile series, plan 2e): drop the row-per-sample
    // dive_profiles and tank_pressure_profiles tables and purge the sync
    // bookkeeping that named them. Every reader moved to the series tables
    // in plans 2b to 2d, so the rows have no consumer left. The rung packs
    // once more before it drops, because a device that reached 182 through
    // a parallel branch's rung never ran ours and the beforeOpen backstop
    // only runs AFTER onUpgrade: by then the rows would be gone.
    183,
    // v184 (issue #1451): dive_data_sources.merge_source_slot, the marker a
    // sequential Combine stamps on the provenance rows it carries so the
    // display can collapse the halves of one dive back into one source.
    // Backfilled for dives combined before this rung shipped.
    184,
    // v185 (issue #1476): diver_settings.dive_detail_layout, the dive detail
    // page's layout choice. Column-only rung, no backfill: a null reads back
    // as the detailed layout, which is what every existing diver was already
    // getting. Numbered 185 because PR #1451 took 184 while this branch was
    // open; the column is nullable and additive either way, so the
    // compatibility floor stays at 183.
    185,
    // v186: pre_dive_checklist_template_items.equipment_id, the remembered
    // single-equipment link for an 'equipment'-typed template item. Chosen
    // at session start (not in the template editor), mirroring the
    // equipmentSet flow. Issue #814. Column-only rung, no backfill, so the
    // beforeOpen backstop is safe to re-run. Renumbered from 181: main
    // landed 181 through 185 while this branch was open, and a rung at or
    // below the shipped version never runs its onUpgrade step.
    186,
    // v187: pre_dive_session_items.overdue_services, the frozen snapshot of
    // overdue-service entries for a resolved checklist item (issue #814
    // phase 2). Column-only rung, no backfill: every pre-existing row
    // correctly reads back as null (no frozen snapshot), which the UI
    // already treats as "nothing known" for a resolved legacy row.
    // Renumbered from 182 for the same reason as 186 above.
    187,
    // v188: divers.insurance_emergency_phone and divers.insurance_phone, the
    // insurer's 24h assistance line and office line (issue #1522). Column-only
    // rung, no backfill: nothing in an existing database can tell us an
    // insurer's hotline, so every pre-existing row correctly reads back as
    // "not recorded" and the card keeps leading with the regional hotline.
    188,
    // v189: media.equipment_id plus idx_media_equipment_id (issue #1517).
    // The link that files an invoice, receipt or warranty document against a
    // piece of gear. Column-and-index rung, no backfill, so the beforeOpen
    // backstop is safe to re-run. Renumbered from 188: main took that step
    // for the insurance phone columns while this branch was open, and a rung
    // at or below the shipped version never runs its onUpgrade step.
    189,
    // v190: recompress dive_data_sources.raw_data in place (issue #227).
    // No DDL; the column's SQL type is unchanged and only the stored bytes
    // move. Guarded per row: the self-describing header means a row this
    // rung skips keeps reading correctly forever, so a blob left
    // uncompressed costs space and nothing else. Numbered 190 because main
    // took 188 and 189 while this branch was open.
    190,
    // v191: per-band planner ascent rates (9/6/3/1 m/min TDI phases).
    // Renumbered from 188, which was itself renumbered from 185 and 184:
    // main landed the insurance-phone, media-equipment-link and raw-data
    // recompression rungs (188-190) while this branch was open, and a rung
    // at or below the shipped version never runs its onUpgrade step.
    191,
    194,
    // v195: media_species.hlc, so a species tag on a photo publishes in an
    // incremental changeset instead of waiting for a full base publish
    // (issue #1638). Additive nullable column; the one-time stamp of the
    // rows already on disk is SyncRepository.backfillMissingHlc, which runs
    // at the start of every sync. Renumbered from 192: main landed the
    // transmitter-serial rung at 194 while this branch was open, 192 and 193
    // are held by other open branches, and a rung at or below the shipped
    // version never runs its onUpgrade step.
    195,
    // v196: weight_presets + weight_preset_entries (issue #1609). Renumbered
    // from 192 then 195 -- main also landed the media-species-clock rung (195)
    // while this branch was open (192 and 193 are held by other branches).
    196,
    // v197: dive_plans.salinity_ppt, custom planner water salinity for deco.
    // Renumbered from 192: main landed the transmitter-serial, media-species
    // clock and weight-preset rungs (194 through 196) while this branch was
    // open, and a rung at or below the shipped version never runs its
    // onUpgrade step.
    197,
    // v198: diver_settings.default_planner_water_type (salt/fresh/custom).
    // Renumbered from 193 for the same reason as 197.
    198,
    // v199: certifications.additional_credentials -- extra (agency, level)
    // pairs the same physical card grants (e.g. an FFESSM N1 that is also a
    // CMAS 1-star). Additive nullable TEXT (a JSON array); no backfill, a
    // null reads back as "just the primary agency/level". Renumbered from
    // 197: main landed the planner salinity and water-type rungs (197, 198)
    // while this branch was open.
    199,
    // v200: transmitters registry table (issue #1365) and
    // dive_tanks.source_tank_index (issue #1314).
    200,
    // v201: the O2 cell linearity link (issue #986). Took 201 rather than
    // 200 because #1365 held 200 on its own branch while this one was open;
    // #1365 has since landed, so the two sit in order.
    201,
    202,
    // 203: equipment assemblies (issue #1487). Renumbered from 202, which
    // condition intelligence took while this branch was open.
    203,
    // v204: diver_settings.group_trips_in_dive_list -- inline collapsible
    // trip groups in the dive list (issue #1193). Additive defaulted boolean,
    // no backfill. Renumbered from 202 and then 201: the linearity link,
    // condition intelligence and assemblies all landed while this branch was
    // open, and a rung at or below the shipped version never runs its
    // onUpgrade step.
    204,
    // 206: condition engine toggles on diver_settings (condition phase 3b).
    // 205 is unused. v207 shipped in 1.7.8 while this branch was open, so
    // a device already at 207 skips this step; the beforeOpen backstop
    // adds the columns there instead.
    206,
    // v207: an updated_at on the three composite-natural-key gear junctions
    // (issue #1728). 204 landed on main while this branch was open and 205
    // and 206 are claimed by the condition-intelligence branches, so this
    // rung takes 207; the list only counts remaining steps for progress
    // reporting and is non-contiguous by design.
    207,
    // v208 (issue #478): the imported_files table plus
    // dive_data_sources.imported_file_id, the original logbook file a
    // file-imported dive can be re-parsed from. Table-and-column rung, no
    // backfill, so the beforeOpen backstop is safe to re-run. Renumbered from
    // 185: main landed 185 through 207 while this branch was open, and a rung
    // at or below the shipped version never runs its onUpgrade step.
    208,
    // v210: dive_tanks.equipment_id ON DELETE SET NULL. The link was NO
    // ACTION from the initial schema, so deleting a gear item a cylinder
    // was linked to failed. Rebuilds the table from its stored definition.
    // Also an hlc column on the 19 child tables exported through their
    // parent, so a stale copy from a peer cannot overwrite a newer edit.
    210,
    // v211: diver_settings.auto_tag_imports (issue #998). Additive defaulted
    // boolean, no backfill. Renumbered from 208: main's own v208 (issue
    // #478) and v210 (#1769) landed while this branch was open, and a rung
    // at or below the shipped version never runs its onUpgrade step.
    211,
    // v213: service_schedules.anchor_set_at, so a baseline date the diver
    // sets outranks the service records logged before it. Column-only, no
    // backfill.
    213,
    // v214: dive_plans.stop_minimums_json (replan-this-dive minimum stop
    // durations). Additive nullable column, no backfill. Renumbered from 201,
    // then 209, then 211: main shipped 211 and 213 while this branch was open,
    // and a rung at or below the shipped version never runs its onUpgrade
    // step. The 212 main reserved for this branch is below 213 and so is dead
    // for the same reason.
    214,
    // v215: dive_plans gas-options columns (sac_factor, problem_solving_
    // minutes, pp_o2_bottom, pp_o2_deco, best_mix_end_meters, o2_narcotic).
    // Renumbered from 202, then 212, for the same collisions; stop-minimums
    // took 214.
    215,
    // v217: dive site types and tags (issue #1765). Three new tables
    // (site_types, site_site_types, site_tags), the built-in site type seed,
    // both junction unique indexes, and tags.applies_to_dives /
    // applies_to_sites. Additive only, so the compatibility floor stays.
    // Renumbered from 212, then 214: main shipped 213, 214 and 215 while
    // this branch was open, and 216 is claimed by the site detail sections
    // work.
    217,
    // v218: diver_settings.site_detail_sections and site_detail_layout, the
    // Site Details page's card order, visibility, fold state and layout
    // (issue #1884). Additive nullable columns, no backfill. Takes 218, not
    // 216: open PR #1860 holds 216 (metric-source defaults) and 217 (site
    // types and tags) shipped first, and a rung at or below the shipped
    // version never runs its onUpgrade step, so this one sits above both.
    218,
    // v219: equipment tags (issue #1942). tags.applies_to_equipment (off for
    // every existing tag) and the equipment_tags junction with its
    // (equipment_id, tag_id) unique index. Additive only, so the
    // compatibility floor stays.
    219,
    // v220: equipment_sets.auto_apply_on_computer_import (issue #1020).
    // Additive column, default off. Renumbered from 219: #1964 (equipment
    // tags) shipped first and claimed it.
    220,
    // v221: rental gear memory (issue #2075). dive_center_gear_notes, a
    // child of dive_centers. Table-only rung, no backfill, so the
    // compatibility floor stays. Sits above v220 (#1980), which shipped
    // while this was in review.
    221,
    // v222: diver_settings.seascape_vertical_exaggeration_overrides (issue
    // #2141 follow-up). Additive column, default null. Compatibility floor
    // stays: an older reader simply never sees the per-site overrides.
    222,
    // v223: buddies.linked_diver_id (a buddy that IS a local profile) and
    // dives.outing_id (sibling dives mirrored from one save), issue #2002.
    // Additive nullable columns, no backfill, so the floor stays at 210.
    // Renumbered four times: equipment tags took 219, the computer-set
    // auto-apply column took 220, rental gear memory took 221 and the
    // per-site vertical exaggeration overrides took 222 while this branch
    // was open, and a rung at or below the shipped version never runs.
    223,
    // v224: media.upload_facts_hlc and verify_facts_hlc, the two fact
    // clocks (media sync program spec 5.1). Columns plus a backfill from
    // the row clock, and the one rung on this ladder that DOES move the
    // compatibility floor: a reader without them cannot order fact writes.
    // Renumbered from 223, which buddy profile links took while this was
    // in review.
    224,
    // v226: media.cloud_asset_id, the PhotoKit cloud identifier (media sync
    // program spec 6.2). Column only; the one-time backfill runs after a
    // sync, not here. Additive and nullable, so the floor stays at 224.
    // 225 is held by PR #1978 (tissue loading import).
    226,
    // v227: diver_settings.hidden_tank_preset_ids (issue #2305). Additive
    // nullable column, no backfill. The floor stays: an older reader simply
    // shows every built-in preset. Renumbered from 225, which is held by PR
    // #1978, after v226 landed while this was in review.
    227,
    // v228: cylinder_fills, the fill history keyed by passport id (issue
    // #2334). Table-only rung, no backfill, floor stays at 224. Renumbered
    // from 227, which hidden tank presets (#2305) took while this was in
    // review.
    228,
    // v229: equipment_sets.show_figure, the per-set diver figure switch
    // (issue #2326). Additive, no backfill, so the floor stays.
    // Kept below v230, which main shipped first with 229 reserved for this
    // rung: a database already at 230 skips this step, and the beforeOpen
    // backstop adds the column there.
    229,
    // v230: nav_tracks -- measured underwater routes from Seacraft ENC
    // navigation consoles and similar IMU-equipped computers (issues #1195,
    // #1445). Table-only rung, additive, so the floor stays at 224.
    // Renumbered from 209, then 228: main shipped cylinder fills (#2364) as
    // 228 while this branch was open, and 229 is claimed by the diver
    // figure branch (#2372). A rung at or below the shipped version never
    // runs its onUpgrade step.
    230,
    // v231: diver_settings CCR ppO2 limits (issue #2342): setpoint low,
    // setpoint high and the diluent's flush ppO2. Additive defaulted
    // columns, no backfill, so the floor stays at 224. Renumbered from 228,
    // then 230: main shipped cylinder fills (#2364) as 228 and nav tracks
    // (#1772) as 230 while this was open, and 229 is claimed by #2372,
    // #2331 and #2407.
    231,
    // v232: trip-scale gas logistics, phase 1 (issue #2325). trip_cylinders
    // and trip_cylinder_events, two children of trips, and the nullable
    // dive_tanks.trip_cylinder_id link. Tables and one column, no backfill,
    // so the floor stays at 224. Renumbered from 228 while in review: main
    // shipped cylinder fills (#2364) as 228, nav tracks (#1772) as 230 and
    // CCR ppO2 limits (#2387) as 231, and 229 is held by #2372.
    232,
    // v233: dive_data_sources.source_diver_key (issue #1921), so a resync
    // replays the importing diver's copy of a shared MacDive dive. Additive
    // nullable column, no backfill (only a re-parse of each stored file
    // could recover it), so the floor stays at 224. Taken while 232 was
    // claimed by several open branches; trip cylinders (#2331) shipped it.
    233,
    // v234: equipment sharing (issue #2046). Two tables, equipment_shares
    // with its (equipment_id, diver_id) unique index and
    // equipment_ownership_events, plus two lookup indexes. Additive only, so
    // the compatibility floor stays. Renumbered from 228, 229, 232 and 233:
    // cylinder fills (#2364) took 228, 229 is claimed by the diver figure
    // branch (#2372), nav tracks (#1772) took 230, CCR ppO2 limits (#2342)
    // took 231, trip cylinders (#2325) took 232 and the dive source diver
    // key (#1921) took 233 while this was open.
    234,
    // v235: connection_maps, saved Connections maps per diver, plus the
    // idx_sightings_dive_id index the species maps join on (issue #2322).
    // Table-and-index rung, no backfill, so it does not move the floor.
    // Renumbered from 232 and 234: trip cylinders (#2331) shipped 232, the
    // MacDive source diver key (#1921) 233 and equipment sharing (#2046) 234.
    235,
    // v236 (Dive Lab): dive_scenarios, saved what-if scenarios on a logged
    // dive (branch point, mode, interventions), synced with an hlc column.
    // Renumbered from 161, 228, 229, 231 and 232 as main shipped rungs while
    // this branch was open; 236 was held for it when main took 237 to 240,
    // so a database already past it gets the table from the beforeOpen
    // backstop.
    236,
    // v237: diver_settings.show_dive_figure, the diver-wide switch for the
    // figure in the dive detail equipment card (issue #2326). Additive, no
    // backfill, so the floor it needs stays at 224. Taken
    // above 235 and 236, which open branches claimed when this was cut,
    // and kept below v239, which main shipped first: a database already
    // past it skips this step, and the beforeOpen backstop adds the column.
    237,
    // v238: saved_queries, a diver's named query trees (issue #2365, spec
    // Unit 7). Table-only rung, additive, floor stays at 224. Renumbered
    // from 234 when equipment sharing (#2411) shipped it. Kept below
    // v239, which main shipped with 238 left for this rung: a database
    // already at 239 skips this step, and the beforeOpen backstop creates
    // the table there.
    238,
    // v239: the built-in regulator service and O2 clean kinds also apply to
    // first and second stages (issue #2275). A one-time UPDATE of two
    // built-in rows, which sync never exports, so the floor stays. 235 to
    // 238 were claimed by open branches when this was taken.
    239,
    // v240: idx_dive_profile_events_dive_id for scoped event tombstones
    // (#1926), which delete and match events by dive; also raises the floor
    // to 240. Renumbered from 233 and then 235: main shipped 233 (#1921),
    // 234 (#2046) and 239 (#2275) while this was open.
    240,
    // v241: tank_pressure_series.source_id (issue #2440), backfilled where
    // the source is unambiguous. Additive nullable column, so the floor
    // stays at 240. Renumbered from 232 and then 240 while in review: main
    // shipped 232 to 234, 239 (#2275) and 240 (#1926) while this was open.
    // Kept below v242, which main shipped with 241 left for this rung: a
    // database already at 242 skips this step, the beforeOpen backstop
    // adds the column there, and its series stay unattributed, which every
    // reader already handles.
    241,
    // v242: equipment_service_status, the local service-due cache the
    // query language's serviceDue field reads (issue #2365, PR 3). A table
    // with no hlc, never synced, so the floor does not move. 241 was held
    // by #2493 when this was taken.
    242,
    // v244: DPV mission planner (issue #2086). dive_plan_missions,
    // dive_plan_mission_legs and dive_plan_mission_members, children of
    // dive_plans. Table-only rung, no backfill; an older reader keeps the
    // new entity types as inert unknowns, so the floor stays at 240.
    // Renumbered from 241: #2493 took it, main shipped 242 (#2541) and
    // an open branch claims 243 (#2409).
    244,
    // v245: idx_certifications_buddy_id (issue #2365, PR 4). Index-only;
    // the floor does not move. 243 was held by #2409 and 244 went to
    // #2086 when this was taken.
    245,
    // v247: dive_derived_metrics, the Explore derived metrics the dive query
    // fields read (issue #2195, phase 2). A table with no hlc, never synced,
    // so the floor does not move. 246 is held by #2409 (open).
    247,
    // v248: trip_equipment, gear packed for a trip (issue #2338).
    // Table-only rung, no backfill; the floor does not move. 246 is held by
    // #2409 and 247 went to #2195 (Explore derived metrics).
    248,
    // v249: the trip fill forecast's inputs (issue #2325, PR 4): trips
    // divers sharing and dives per day, itinerary planned dives, dive
    // center fill hours. Additive columns, so the floor does not move. 248
    // is trip_equipment (#2338).
    249,
    // v250: trip_hides and site_hides, the shared trips and sites a profile
    // has hidden from itself (issue #2594). Table-only rung, no backfill;
    // an older peer keeps the new entity types as inert unknowns, so the
    // floor does not move. #2562 and #2409 held stale claims below 249
    // when this was taken.
    250,
    // v251: dive_tanks.source_id (issue #2716), the data source a tank row
    // came from, so two computer-less sources' copies of one cylinder come
    // apart; backfilled where unambiguous. Additive nullable column, so the
    // floor stays at 240. 250 is trip_hides and site_hides (#2594).
    251,
    // v252: nav_tracks.diver_id, the route's owner, backfilled from each
    // linked route's dive (issue #2691 follow-up). Additive nullable column,
    // so the floor does not move. 251 is dive_tanks.source_id (#2716).
    252,
    // v253: dive_safety_reviews.inputs_hash, the settings a review was
    // computed from (issue #2592). An additive nullable column, so the floor
    // does not move: the receiving overlay keeps it when an older peer's
    // payload omits it. Merged after v254 (#2595): a database already at 254
    // never runs this rung, and the beforeOpen backstop adds the column.
    253,
    // v254: dive_tanks.role_source, where a cylinder's role came from
    // (issue #2595). An additive nullable column, so the floor does not
    // move. 251 is dive_tanks.source_id (#2716) and 252
    // nav_tracks.diver_id (#2703); 253 is
    // dive_safety_reviews.inputs_hash (#2592).
    254,
    // v255: drops the ceilings safety stop samples carried from every
    // stored profile series (issue #2550): a safety stop is no deco
    // obligation, and its depth drew a deco stop band. Rewrites blobs in
    // place without moving their sync stamp; an older peer's copy still
    // reads as a safety stop, so the floor does not move. 254 is
    // dive_tanks.role_source (#2595), 253 safety review inputs (#2592).
    255,
    // v256: dives.computer_tissue_json, the tissue state a dive computer
    // reports for the dive (import of Garmin, Shearwater, Suunto, Ratio and
    // UDDF tissue data, issue #1977). Additive nullable column, no
    // backfill, so the floor stays. Renumbered from 220 and then 241: main
    // shipped 220 to 255 while this was open.
    256,
    // v257: metadata-only profile revision history over existing
    // dive_profile_series rows (#1197). No profile samples are copied:
    // history rows point at existing series ids and track parent/branch
    // relations. Local-only table, so the floor stays. Renumbered from 246
    // and then 256: main shipped 247 through 256 while this branch was open.
    257,
    // v258: gas_switches.computer_id, the computer whose reading a switch
    // came from (issue #2582), backfilled from the switch's cylinder.
    // Additive nullable column, so the floor stays. Sits below 259, which
    // main shipped first; a database already at 259 gains the column and
    // its backfill through the beforeOpen backstop.
    258,
    // v259: dive_tanks.usage_duration, how long a cylinder was breathed as
    // the source log recorded it (issue #1496). An additive nullable
    // column, so the floor does not move: an older peer's payload omits it
    // and the row keeps null. 258 is held by an open branch (#2828).
    259,
    // v260: dive_tanks.shared_computer_ids, the other computers on a
    // consolidated dive that logged the same cylinder, so each computer is
    // analysed on its own gas plan (issue #2560). Additive nullable column
    // plus a local, deterministic backfill, so the floor stays. Renumbered
    // from 241, 248, 250 and 251 while this was open; gas_switches.computer_id,
    // which the analysis also reads, is v258 (#2582).
    260,
    // v261: drops diver_settings.default_ceiling_source (issue #767), unread
    // since the ceiling line lost its source toggle at v137 (#755). Dropping
    // a synced column normally raises the floor, but every reader the floor
    // admits (240 and up) ignores the value and fills a missing key from its
    // column default, so nothing it applies is lost or misread and the floor
    // stays. Inbound, the generated fromJson ignores the legacy key.
    261,
    // v262: diver_settings certification/course list view modes and the
    // formerly device-local profile "metrics follow viewport" and pSCR
    // ratio (issue #2948). Additive columns, so the floor stays.
    262,
    263,
    // v264: diver_settings.default_show_late_gas_switches (issue #2939).
    // Additive column with a default, so the floor stays.
    264,
    // v265: insight_observation_dismissals (synced) and
    // diver_settings.insights_muted_observation_rules (#2381). Additive, so
    // the floor stays. Renumbered several times while this was open (262 is
    // held by #2991; 261, 263 and 264 landed first).
    265,
    // v266: media.site_category and media.display_size, a site attachment's
    // category and size override (issue #1039). Additive nullable columns,
    // so the floor stays. Renumbered from 263, which main shipped first
    // (#2030); 262 is claimed by an open branch.
    266,
    // v267: custom certification agencies and levels (issue #690). Two new
    // synced tables and an index, no data migration, so the floor stays.
    // Renumbered from 265 and 266, which main shipped first.
    267,
    // v268: equipment locations and their move log (issue #3037). Two new
    // tables, so the floor stays.
    268,
    // v269: diver_settings.hidden_built_in_ids, the built-in dive types,
    // roles, site types, service types and pre-dive templates each diver hid
    // from the pickers (issue #401). Additive nullable column, no backfill,
    // so the floor stays. Renumbered several times while this was open.
    269,
    // v270: dive_weights.label and weight_preset_entries.label, a diver's own
    // name for a weight (issue #956). Additive defaulted columns, so the
    // floor stays: an older peer's payload omits the key and the row keeps
    // its local value or the '' default. Renumbered as other rungs shipped
    // first (261 through 269).
    270,
    // v271: certification currency (issue #2267): the rule catalog with its
    // built-in seed, per certification overrides and the event ledger. New
    // synced tables only, so the floor stays. Built-in rules are reference
    // data, re-seeded by INSERT OR IGNORE from onCreate, the rung and
    // beforeOpen. Renumbered from 261, 262, 266, 267 and 269 as main shipped
    // those first (and then 270); 268 is held by an open branch.
    271,
    // v272: dive_diver_roles and dive_buddy_roles, several roles per person
    // on a dive (issue #1221). New synced child tables, no backfill: an
    // older peer ignores them and its scalar role writes still resolve, so
    // the floor stays. Renumbered from 262, 264, 267, 270 and 271 as main
    // shipped those; 268 is held by an open branch (#3043).
    272,
    273,
    // v274: diver_settings.has_accepted_planning_disclaimer (issue #3120).
    274,
    // v275: diver_settings.default_start_pressure retyped INTEGER to REAL
    // (issue #3091), so a start pressure entered in psi is kept exactly.
    // Retyping a synced column raises the floor to 275; see
    // minimumCompatibleSchemaVersion.
    275,
    // v276: diver_settings.icd_warnings_enabled (issue #3121).
    276,
    // v277: documents and document_pages; insurance, medical clearance and
    // certification card photos copied in (issue #2613).
    277,
    // v278: dives.visibility_min_meters / visibility_max_meters (issue #3226).
    278,
    // v279: dive_computer_connections (issue #3106). Table-only rung, no
    // backfill; the floor does not move.
    279,
    // v280: no data change (issue #2361). AccountKind.webdav is a new value
    // in the synced connected_accounts.kind column, which builds before this
    // one decode with a throwing AccountKind.values.byName. Raising the
    // floor to 280 holds them until they update; see
    // minimumCompatibleSchemaVersion. Renumbered from 277, 278 and 279 as
    // main shipped those first.
    280,
    // v281: diver_settings.trend_gap_collapse_months (issue #3251). Additive
    // defaulted column, so the floor stays at 280. Renumbered from 278, 279
    // and 280, which #3226, #3106 and #2361 shipped first.
    281,
    // v283: dive_profile_series.activated_at (issue #3189), backfilled from
    // the primary flags and the local revision history. Additive nullable
    // column, so the floor stays at 280. 282 is held by PR #3133.
    283,
    // v284: diver_settings.profile_color_* (issue #3012). Additive nullable
    // columns, so the floor stays at 280. Renumbered from 282, which PR #3133
    // holds, after #3296 shipped 283.
    284,
    // v285: nav_tracks.source_metadata (issue #3047). Additive nullable
    // column, so the floor stays at 280. Renumbered from 282, which PR
    // #3133 holds; 283 and 284 shipped first.
    285,
    // v286: diver_settings.equipment_default_statuses (issue #2628).
    // Additive nullable column, so the floor stays at 280.
    286,
    // v287: dive_tanks.passport_id (issue #2650). Additive nullable column,
    // so the floor stays at 280. Renumbered from 285 and 286, which #3306
    // and #3319 shipped first.
    287,
    // v288: the dive_courses junction and the certification-side course link
    // (issue #2515). A new table plus meaning-preserving backfills, so the
    // floor stays at 280. Renumbered from 286 and 287, which #2628 and #2650
    // shipped first.
    288,
    // v289: shared dive-site library tables and dive_sites.shared_library_id
    // (issue #2567). New tables and a nullable column, so the floor stays
    // at 280. Renumbered from 288 after #2515 shipped 288.
    289,
    // v290: dive_plan_segments.split_at_configured_rate (issue #3264).
    // Additive defaulted column, so the floor stays at 280. Renumbered from
    // 277, 282 then 286, as #2613's documents store, #3189, #3012, #3047,
    // #2628, #2650, #2515 and #3324 shipped or claimed earlier rungs.
    290,
    // v291: shared_libraries.description (issue #3389). Additive nullable
    // column, so the floor stays at 280.
    291,
    // v292: shared_libraries.removals_json (issue #3481). Additive nullable
    // column, so the floor stays at 280.
    292,
    // v293: connected_accounts.location (issue #3482). Additive nullable
    // column, so the floor stays at 280.
    293,
    294,
    // v295: connected_accounts.nickname (issue #3522). Additive nullable
    // column, so the floor stays at 280.
    295,
    // v296: media.color_adjustment and diver_settings.auto_color_correction
    // (issue #3520). Additive nullable/defaulted columns, so the floor stays
    // at 280. Renumbered from 292, claimed first by #3481.
    296,
    // v297: trip_checklist_sections table + trip_checklist_items.section_id,
    // backfilled from category, which is then dropped (issue #3360). Raises
    // the floor to 297. (v293 is claimed by the accounts work, #3482.)
    297,
    // v298: checklist_template_sections table +
    // checklist_template_items.section_id, backfilled from category, which
    // is then dropped (issue #3360). Raises the floor to 298.
    298,
    // v299: pre_dive_checklist_template_sections table +
    // pre_dive_checklist_template_items.section_id, backfilled from
    // section, which is then dropped (issue #3360). Raises the floor to
    // 299.
    299,
    // v300: pre_dive_session_sections table +
    // pre_dive_session_items.section_id, backfilled from section, which
    // is then dropped (issue #3360). Raises the floor to 300.
    300,
    // v301: logbook rules, rule_runs and rule_run_changes (issue #3513).
    // Additive tables, so the floor stays at 300. Renumbered from 292 as
    // #3481 and #3502 shipped 292 and 294, #3482 holds 293, #3522 shipped
    // 295, #3520 shipped 296 and #3360 shipped 297 to 300.
    301,
    // v302: media_stores.account_id (issue #3482). Additive, nullable and
    // never cleared by a peer's null, so the floor stays at 300.
    302,
    // v303: media.remote_store_id (issue #3482). Additive and nullable, and
    // an older peer omits it, so the floor stays at 300.
    303,
    // v304: diver_settings planner Setup-accordion global defaults (issue
    // #3552). Additive columns only; does not move the compatibility floor.
    // Renumbered from 302 as #3482 shipped 302-303 first.
    304,
    // v305: dive_plans Setup-accordion columns made nullable (issue #3552).
    // Table rebuild; NULL now means "follow Settings", which an older
    // reader cannot decode, so the floor moves (to 308, with v306/v308).
    // Renumbered from 303.
    305,
    // v306: dive_plan_missions battery_reserve_fraction/walk_speed_mps made
    // nullable (issue #3552). Table rebuild, same as 305 and part of the
    // same floor move. Renumbered from 304.
    306,
    // v307: diver_settings air-break/turn-pressure defaults and
    // dive_plans.air_breaks_explicitly_off (issue #3552). Additive only;
    // does not move the compatibility floor. Renumbered from 305.
    307,
    // v308: dive_plans.reserve_pressure/gf_low/gf_high made nullable,
    // diver_settings.planner_reserve_pressure added (issue #3552). Table
    // rebuild for dive_plans; raises the compatibility floor to 308 for
    // the whole v305-v308 nullability change. Renumbered from 306.
    308,
    // v309: media and document tags (issue #1970). tags.applies_to_media and
    // tags.applies_to_documents (off for every existing tag), and the
    // media_tags and document_tags junctions with their unique indexes.
    // Additive only, so the compatibility floor stays.
    309,
    // v310: diver_settings.downloads_follow_computer_owner (issue #2050).
    // Additive, on by default; the floor does not move. Renumbered from 309
    // as #3605 shipped 309 first.
    310,
    // v311: trip_shares and site_shares, the profiles a trip or site is
    // shared with when it is not shared with everyone (issue #2151).
    // Table-only rung, no backfill; an older peer keeps the new entity types
    // as inert unknowns and sees such an item as private, so the floor does
    // not move. Renumbered from 309 and 310, which #1970 and #2050 took.
    311,
    // v312: dive_tanks.extra_regulator_ids, the regulators on a cylinder
    // after the first (issue #3375). An additive nullable column, so the
    // floor stays: an older peer's payload omits it and the row keeps null.
    // Renumbered from 310 and 311 as #3611 and #2151 shipped them first.
    312,
    // v313: dive_centers.is_permanently_closed (issue #3379). Additive synced
    // column, no backfill: an older peer ignores the field, so the floor
    // stays. Renumbered from 310 and 312, which #2050 and #3375 took.
    313,
    // v314: cylinder_config_items.deco_switch_depth (issue #3567). Additive
    // and nullable, and an older peer omits it, so the floor stays.
    // Renumbered from 304, which #3552 took.
    314,
    // v315: diver_settings.omit_unused_oc_gases (issue #3668). Additive, off
    // by default; the floor does not move.
    315,
    // v316: transmitters.is_configured (issue #3676). Additive with a default
    // of 1, and an older peer omits it, so the floor stays. The known cost: a
    // peer still on v315 ignores the column, so it treats an entry this
    // build created from a download as the diver's own configuration and
    // names its tanks after it until it updates; and an edit it publishes on
    // such an entry drops the column, which then arrives here as configured.
    // Renumbered from 315, which #3668 took.
    316,
    // v317: the tank inspection dates become VIP and hydro clock baselines
    // (issue #3662). Data only and unsynced, so the floor does not move. 316
    // is held by PR #3685.
    317,
    // v318: moves the CNS, OTU and deco model stored computer tissue
    // snapshots held into their own dive and source columns (issue #2555).
    // Data only, so the floor does not move: an older peer reads the slimmer
    // snapshot as one that reported less, and a dive it still sends in the
    // old shape gets the same move once applied here (SyncService). 317 is
    // #3662 (tank inspection baselines); 316 is held by PR #3685.
    318,
    // v319: per-O2-band deco ppO2 limits and the explicit MOD for 100% O2
    // (issue #3580). Column only, both off by default, so the floor does
    // not move. Sits below 320; the beforeOpen backstop covers a database
    // already at 320.
    319,
    // v320: the device-local nearby_peers table and the publish state's
    // relay floor for nearby Bluetooth sync (issue #3731). Never synced, so
    // the floor does not move. 319 is held
    // by PR #3726.
    320,
    // v321: per-plan "explicitly off" flags for the bands and the
    // explicit-depth override (issue #3580). Column only, both off by
    // default, so the floor does not move.
    321,
    // v322: hypercapnia-bailout phase for OC bailout during a CCR/SCR dive
    // (issue #3743). Column only, both off by default, so the floor does
    // not move.
    322,
    // v323: diver_settings list arrangement columns and their sync clock
    // (issue #3748). Additive and nullable, and an older peer omits them,
    // so the floor does not move. 321 and 322 are held by PR #3726.
    323,
    // v324: buddy card swap columns on buddies, certifications and divers
    // (issue #3728). Additive and nullable: an older peer drops the keys it
    // does not know, so the floor does not move.
    324,
    // v325: trips.parent_trip_id, the larger trip a side trip is part of
    // (issue #3658). Additive and nullable with no backfill: an older peer
    // omits it and sees a side trip as a trip of its own, so the floor
    // stays. Renumbered from 323, which #3748 shipped first; #3728 then
    // shipped 324.
    325,
    // v326: the synced media_people table, buddies and the diver tagged on
    // photos and videos (issue #1745). Additive only, so the floor does not
    // move: an older peer ignores the new payload key. Renumbered from 323
    // and 324, which #3748 and #3728 took; 325 is #3786's; 319, 321 and 322
    // are held by PR #3726.
    326,
    // v327: drops the deco band columns v319 and v321 first added spelled
    // `ppo2_*`, beside which Drift's `pp_o2_*` columns were missing on an
    // upgraded database (issue #3809). Drift never read or wrote them, and
    // sync never carried them, so the floor does not move.
    327,
    // v329: turns the diver figure on for every stored set and diver, now it
    // is on by default (issue #3889). A one-time UPDATE that stamps no row,
    // so nothing new crosses sync and the floor does not move.
    329,
    // v330: buddies.excluded_from_rankings keeps a buddy out of the buddy
    // rankings (issue #3624). A defaulted column an older peer omits, so the
    // floor does not move.
    330,
    // v331: equipment_locations.dive_center_id, the saved center a Dive
    // center place stands for (issue #3623).
    331,
    // v332: the per-device change log tables (issue #3922). Local only and
    // never synced, so the floor does not move.
    332,
    // v333: dives.gas_switches_edited (issue #32). A defaulted column an
    // older peer omits, so the compatibility floor does not move.
    333,
    // v334: equipment_locations.buddy_id, the buddy a Person place stands
    // for (issue #3790).
    334,
    // v335: nav_tracks.scale_factor, a track's size against the map
    // (issue #3823). A new defaulted column, so the floor does not move.
    335,
    // v336: trip_checklists, splitting one trip's single flat checklist
    // into several named ones (issue #3356).
    336,
    // v337: dives.weather_fetched_at back to seconds where the bulk conditions
    // fill wrote milliseconds (issue #4119). Data only, so the floor does not
    // move.
    337,
    // v338: incidents.observation_id, the gear check-in behind a near-miss
    // (issue #3062).
    338,
    // v339: dive_computers.auto_download_disabled, the per-device opt-out
    // for passive auto-connect/auto-download (issue #3361). Renumbered from
    // 333, which upstream claimed first for issue #32, then from 338, which
    // upstream claimed first for issue #3062.
    339,
    // v340: a combined dive's water temperature, CNS at the end and OTU
    // recomputed from its segments (issue #4136). Data only, so the floor does
    // not move.
    340,
    // v341: dive_plan_series, a saved repetitive dive series, and the
    // dive_plans / dive_plan_tanks columns that place a plan in one (issue
    // #3565). A new synced table plus nullable or defaulted columns an older
    // peer omits, with no backfill, so the floor does not move. Renumbered
    // from 339 and then 340, which upstream claimed first for issues #3361
    // and #4136.
    341,
    // v342: dive_plans.fixed_start, whether a planned dive's start was set
    // by the diver, and dive_plans.setting_overrides, the setting groups a
    // dive keeps its own (issue #3565, phase 2). Defaulted columns an older
    // peer omits, so the floor does not move.
    342,
    // v343: diver_settings.first_day_of_week, the day a week starts on
    // (issue #4232). A defaulted column an older peer omits, so the floor
    // does not move.
    343,
    // v344: nav_tracks.source_file, the original file a route was imported
    // from (issue #4231). A nullable column an older peer omits, so the floor
    // does not move.
    344,
    // v345: cylinder_pairings, twin set pairings of two cylinders, plus
    // cylinder_fills.filled_together_id and dive_tanks.twin_passport_id
    // (issue #4242). A new synced table and nullable columns an older peer
    // omits, with no backfill, so the floor does not move.
    345,
    // v346: equipment.last_service_date moves forward to the item's newest
    // service record where logging an older record had moved it back (issue
    // #4201). Data only, a value every reader already holds, so the floor
    // does not move. Numbered 346 so an open PR can take 345.
    346,
    // v347: diver_settings.show_photo_background_on_dive_cards, whether a
    // dive card shows one of the dive's photos behind its text, and the
    // overlay opacity over it per theme. Additive and defaulted; the floor
    // does not move.
    347,
    // v348: dive_derived_metrics.gas_use_s and gas_use_avg_depth_m, a dive's
    // underwater time and depth for SAC and RMV, and where surface breathing
    // stretched them (issue #2930): a device-local cache the sweep refills.
    // Plus dive_tanks.surface_breathing_duration, a nullable synced column an
    // older peer omits, with no backfill. The floor does not move.
    348,
    // v349: an empty dives.water_temp takes the temperature its source rows
    // measured, which a download kept on the source row only (issue #4333).
    // Data only, filling a column every reader already holds, so the floor
    // does not move. Numbered 349 so open PR #4327, which claimed 347, can
    // take 348.
    349,
    // v350: sightings.abundance, Seen, a REEF group, or (null) an exact
    // count (issue #4337). Nullable, no backfill; raises the sync floor to
    // 350. Numbered 350: main holds 349 and open PR #4327 is to take 348.
    350,
    // v351: diver_settings.equipment_collapsed_groups, the Equipment page's
    // folded group keys (issue #4184). A nullable column an older peer
    // omits, so the floor does not move.
    351,
    // v352: media.observation_id and equipment.cover_media_id, gear photos
    // and an item's cover photo (issue #3355). Nullable columns an older
    // peer omits, with no backfill, so the floor does not move.
    352,
    // v354: dives.is_draft, a dive marked at the site that waits for its
    // dive computer readings, and dive_health_records, heart rate, recovery
    // and sleep from Apple Health per dive (issue #637). Additive and
    // defaulted; the floor does not move. Numbered 354 because main holds
    // 351 and open work claims 352 and 353.
    354,
    // v356: a merge slot on the source rows of a dive with no primary row and
    // none yet, so a combine the v184 rung could not classify keeps a
    // re-parse off its rows once it gains a primary (issue #4367). Data
    // only; the floor does not move. Numbered 356 because main holds 354 and
    // open work claims 352, 353 and 355.
    356,
    // v357: dive_profile_series.is_edit, the synced mark that a series is
    // the diver's manual edit (issue #4386). A nullable column an older peer
    // omits, with no backfill, so the floor does not move. Numbered 357
    // because main holds 356; renumbered from 353, then 355.
    357,
    // v358: a dive's rating back on the 1 to 5 star scale where a UDDF
    // import stored the file's 1 to 10 value, or 0 for an unrated dive
    // (issue #4415). Data only; the floor does not move.
    358,
    // v359: diver_settings.pin_profile_on_scroll, whether dive details pins
    // a thin profile strip once the profile card scrolls away (issue #4423).
    // Additive and defaulted; the floor does not move. Numbered 359 because
    // main holds 358.
    359,
    // v360: diver_settings.show_country_flags, the switch for the flags
    // beside site locations and trips (issue #4426). Defaulted on, so the
    // floor does not move. Renumbered from 359, which main took for #4423.
    360,
    // v361: dive_sites.country_code, the site's ISO country code (issue
    // #4426), backfilled offline from each site's country text. Nullable,
    // so the floor does not move. Renumbered from 360.
    361,
    // v362: dive_deco_status, the computed deco verdicts the query
    // language's deco field reads (issue #4461). A table with no hlc, never
    // synced, so the floor does not move.
    362,
    // v363: dive_sites.catalogue_id, the built-in catalogue record a site
    // was adopted from. Nullable, nothing to backfill, so the floor does
    // not move. Renumbered from 362, which main took for #4461.
    363,
    // v364: the three equipment-set junction tables and the nullable body
    // composition columns on divers and their weight entries (issue #4525).
    // New tables and nullable columns, so the floor does not move.
    // Renumbered from 363, which main took for the site catalogue id.
    364,
    // v365: diver_settings.recent_equipment_colors, the custom colours the
    // diver picked for their gear (issue #4537). A nullable column an older
    // peer omits, so the floor does not move. Renumbered from 364, which
    // main took for #4525.
    365,
    // v366: diver_settings.default_show_counterdiffusion, the default
    // visibility of the isobaric counterdiffusion overlay on the dive profile
    // (issue #4530). Additive and defaulted off; the floor does not move.
    // Renumbered from 365, which main took for #4537.
    366,
    // v367: dives.media_time_offset_seconds, the correction for a camera
    // whose clock disagrees with the dive computer's (issue #4539). A
    // defaulted column an older peer omits, so the floor does not move.
    // Renumbered from 366, which main took for #4530.
    367,
    // v368: equipment_attributes.value_unit, the unit an item's own number
    // reads in, and the repair of cylinder volumes saved as water cubic feet
    // (issue #4534). Nullable column plus a data repair, so the floor does
    // not move. Renumbered from 366 and 367, which main took.
    368,
    // v369: dive_sites.catalogue_answers and the catalogue link and answers
    // a profile keeps for a shared library site. Nullable, nothing to
    // backfill, so the floor does not move. Renumbered three times: main took
    // 365 for #4537, 367 for #4539 and 368 for #4544.
    369,
    // v370: diver_settings.default_show_buoyancy, the default visibility of
    // the net buoyancy line on the dive profile (issue #4593). Additive and
    // defaulted off; the floor does not move.
    370,
    // v371: diver_settings.favourite_dive_type_ids, the dive types a diver
    // starred to list first in the pickers (issue #4413). Nullable, no
    // backfill; the floor does not move.
    371,
    // v372: buddies.country and buddies.country_code (issue #4457).
    // Nullable, nothing to backfill; the floor does not move. Renumbered
    // from 371, which main took for #4413.
    372,
    // v373: dive_centers.logo, a dive center's logo (issue #4460). Nullable,
    // no backfill; the floor does not move. Renumbered twice: main took 371
    // for #4413 and 372 for #4457.
    373,
    // v374: dive_plans.scr_injection_rate/scr_vo2/pscr_vo2 and the diver's
    // planner_scr_injection_rate/planner_scr_vo2/planner_pscr_vo2 defaults
    // (issue #4660). Columns only, no backfill; the floor does not move.
    374,
    // v375: media_identification_runs and media_identifications, what the
    // on-device model found on each photo (issue #4668). Tables with no
    // hlc then, not synced until v381, so the floor did not move.
    // Renumbered from 374, which main took for #4660.
    375,
    // v376: video columns on media_identification_runs and
    // media_identifications (issue #4675). Columns on tables not synced
    // until v381, no backfill; the floor did not move.
    376,
    // v377: media_identification_runs.scanned_ranges, the stretches of a
    // video scanned (issue #4709). A column on a table not synced until
    // v381, no backfill; the floor did not move.
    377,
    // v378: media_species.unconfirmed, created_sighting and created_species,
    // the marks on a tag the app applied (issue #4727). Synced columns, no
    // backfill; the floor rises to 378.
    378,
    // v379: diver_settings visibility and colour of the three Avelo profile
    // lines (issue #4664). Additive and defaulted; the floor does not move.
    379,
    // v380: a lone download stamped as combined gets its source back as
    // primary, and a live series duplicating its source's own under another
    // computer's label is demoted (issue #4847). Data only; the floor does
    // not move.
    380,
    // v381: marine life results sync (issue #4876): clocks on both
    // identification tables, a run's maker, run id and naming bars, the
    // decision clock, and media_identification_crops. The floor rises to
    // 381 (see minimumCompatibleSchemaVersion).
    381,
    // v382: dives.hand_set_fields, the computer-written values the diver set
    // by hand, which a re-parse and a resync keep (issue #4909). Nullable,
    // no backfill; the floor does not move.
    382,
    // v383: species_covers and species_practice, a diver's cover crop and
    // ID practice boxes per species (issue #5027). Additive; the floor does
    // not move.
    383,
    // v384: optional inventory link on trip checklist items (issue #4934).
    // The floor rises to 384 (see minimumCompatibleSchemaVersion).
    384,
    // v385: optional bag assignment on packed trip gear, with its own clock
    // (issue #4945). Nullable, no backfill; the floor does not move.
    385,
    // v386: the equipment and dive query for derived course requirements.
    // New kinds require the sync floor to rise to 386.
    386,
    // v387: diver_settings.ccr_setpoint_switch_depth and
    // dive_plans.setpoint_switch_off, the diver-wide CCR setpoint switch
    // depth and a plan's no-switch flag (issue #3793). Additive and
    // defaulted; the floor does not move.
    387,
    // v388: a dive site's address, contact details and opening hours
    // (issue #5073). Nullable, no backfill; the floor does not move.
    388,
    // v389: diver_settings.profile_zoom_time_only, the profile chart's Time
    // only zoom choice (issue #5069). Nullable, no backfill; the floor does
    // not move. Numbered 389 because open work claims 388.
    389,
    // v393: the built-in BCD/wing inspection kind applies to wings (issue
    // #5110). Built-in reference data never syncs; the floor does not move.
    393,
    // v394: tank_presets.rated_capacity_cuft, the rated capacity a copy of a
    // built-in preset keeps (issue #800). Nullable; the floor does not move.
    394,
    // v395: media_equipment, gear items linked to photos and videos (issue
    // #5046). A new synced table; the floor does not move.
    395,
    // v396: diver_settings.show_dive_country_flags, show_buddy_country_flags
    // and show_trip_country_flags, seeded from show_country_flags (issue
    // #5001). The floor does not move.
    396,
    // v397: equipment.seller_buddy_id and equipment.seller_dive_center_id,
    // who sold a gear item (issue #5140). Nullable, no backfill; the floor
    // does not move. Numbered 397 because open work claims 395.
    397,
    // v398 (issue #5040): a dive reads its site's altitude and water type;
    // the copies linking a site made are cleared and an empty entry or exit
    // method is filled from a site listing one. The floor rises to 398 (see
    // minimumCompatibleSchemaVersion). Numbered 398 because main and open
    // work hold 388 to 397.
    398,
    // v399: documents shared through a shared site library (issue #4713):
    // documents.diver_id nullable (table rebuild), documents.
    // shared_library_id, document_pages.library_file_id and the device-local
    // shared_document_states. Library rows never travel by personal sync,
    // so the floor does not move. Numbered 399 because main and open work
    // hold 388 to 398.
    399,
    // v400: service_records.firmware_version, the version a firmware update
    // installed (issue #5104). Nullable, no backfill; the floor does not
    // move. Numbered 400 because main and open work hold 388 to 399.
    400,
    // v401: the device-local held_media table, for keeping media with no
    // place away from older devices (issue #5122). Never synced, so the
    // floor does not move. A build below it deletes such media. Numbered
    // 401 because open work claims 397 to 400.
    401,
    // v402: sightings.seen_at_seconds, when in the dive a species was seen
    // (issue #5092). Nullable, no backfill; the floor rises to 402.
    // Numbered 402 when main held 400 and open work claimed up to 401;
    // main has since landed 401 and 403 on either side of it.
    402,
    // v403: diver_settings.preferred_currency_codes, the currencies a diver
    // lists first in the pickers (issue #4997). Nullable, no backfill; the
    // floor does not move. Numbered 403 because main and open work hold 388
    // to 402.
    403,
    // v404: divers.emergency_tag_share, the diver's emergency tag choices
    // as JSON (issue #5060). Nullable, no backfill; the floor does not move.
    404,
    // v405: equipment.catalogue_id and equipment.catalogue_answers, an
    // item's equipment catalogue link and answers (issue #5118). Nullable,
    // no backfill; the floor does not move. Numbered 405: main holds 399 to
    // 403 and open work claims 402 and 404.
    405,
    // v406: diver_settings visibility and colour of the trim profile line
    // (issue #5098). Additive and defaulted; the floor does not move.
    406,
    // v407: dive_weights.side and weight_preset_entries.side, the side a
    // weight is carried on, for the trim figure's roll (issue #5028).
    // Nullable, null meaning both sides; no backfill, the floor does not move.
    407,
    // v408: diver_settings.equipment_detail_sections, the gear item page's
    // card order and visibility (issue #4975). Additive nullable column, no
    // backfill; the floor does not move. Numbered 408: main holds up to 406
    // and open work claims 407.
    408,
    // v409: trip_site_wishes, the dive sites a diver wants to dive on a
    // trip. A new synced entity; the floor does not move. Numbered 409:
    // main holds 397 to 408 and open work claims 404.
    409,
    410,
    // v411: dive_plans.summary_printed_runtime_minutes, the runtime a plan's
    // own table prints, for the saved plans lists (issue #5240). Nullable,
    // no backfill; the floor rises to 411. Numbered 411: main holds up to
    // 409 and open work (#5291) claims 410.
    411,
    // v412: cylinder_config_items.transmitter_equipment_id, the Transmitter
    // gear item on a saved cylinder (issue #5323). Nullable, no backfill; the
    // floor does not move.
    412,
    // v413: diver_settings.show_dive_center_country_flags, seeded from
    // show_country_flags (issue #5333). The floor does not move. Numbered
    // 413 because open work (#5326) claims 412.
    413,
    // v414: dive centre prices, trip cost lines, dives.cost and
    // cost_currency, dive_centers.prices_as_of, and centre tags (issue
    // #5286). New tables and nullable or defaulted columns; the floor does
    // not move. Numbered 414: open work claims 412 (#5326) and 413 (#5342).
    414,
    // v415: diver_settings.map_seamarks and map_noaa_charts, the chart
    // overlay switches (issue #5356). Defaulted off, no backfill; the floor
    // does not move. Numbered 415: main holds 413 and 414, and open work
    // (#5326) claims 412.
    415,
    // v416: equipment_service_status.soonest_due_date, each item's earliest
    // dated service clock, for the "due within N days" filter (issue #1713).
    // A local cache column, nullable, no backfill; the floor does not move.
    416,
    // v417: media.dive_center_id and its index, a dive center's own photos
    // (issue #1744). Nullable, no backfill; the floor does not move.
    // Numbered 417: main holds 416.
    417,
    // v418: dive_tanks.hand_set_fields (issue #5057), cylinder values the
    // diver set by hand. Nullable, no backfill; the floor does not move.
    418,
    // v419: a source's duration that still holds a bottom time becomes the
    // runtime its entry and exit span (issue #5325). Data only; the floor
    // does not move. Numbered 419: open work (#5403, #5417) claims 418.
    419,
    // v420: diver_settings.dive_type_order, each diver's own order of dive
    // types (issue #5418). Additive nullable column, no backfill; the floor
    // does not move. Numbered 420: main holds 419 and open work claims 418.
    420,
    // v421: media.trip_id, a photo's home on a trip when it belongs to no
    // dive (issue #1746). Nullable, no backfill; the floor does not move.
    // Numbered 421: main holds 418 to 420.
    421,
    // v422 (issue #2026): site_type_dive_types, the diver's edits to which
    // dive types a site type adds, and dive_sites.dive_type_ids, a site's
    // own list. A new synced table and a nullable column, no backfill; the
    // floor does not move. Numbered 422: main holds 421.
    422,
    // v423: cover_media_id on dive_sites, dives and trips, the photo a diver
    // chose to stand for the record (issue #2023). Nullable, no backfill;
    // the floor does not move. Numbered 423: main holds 422.
    423,
    // v424: diver_settings gains a fresh and a brackish visibility scale
    // (issue #5212). Nullable columns, no backfill; the floor does not move.
    // Numbered 424: main holds 423.
    424,
    // v425: dives.swell_min_meters / swell_max_meters, a swell band picked
    // instead of a height (issue #5197). Nullable, no backfill; the floor
    // does not move. Numbered 425: main holds 424.
    425,
    // v426: dive_computers' sidemount stand-in setting (issue #5484).
    // Additive columns defaulting to off, no backfill; the floor does not
    // move. Numbered 426: main holds 422 to 425.
    426,
    // v427: dive_plan_tanks.diluent_also_bailout, a plan's diluent cylinder
    // that is also the bailout (issue #5499). Additive, defaulting to off, no
    // backfill; the floor does not move. Numbered 427: main holds 426.
    427,
    // v428: dive_plans.annotations_json, notes pinned to points of a plan's
    // profile (issue #3533). Additive and nullable, no backfill; the floor
    // does not move. Numbered 428: main holds 426.
    428,
    // v429: saved searches the old Refine gas chips made become the dive's
    // gas class (issue #5510). Data only; the floor does not move. Numbered
    // 429: open work claims 427 and 428.
    429,
    // v430: a cylinder name that is only its transmitter's label is cleared
    // (issue #5353). Data only, repeated after each inbound sync apply; the
    // floor does not move. Numbered 430: main holds 429, and open work
    // (#5419, #5506) claims 427 and 428.
    430,
    // v432: dives.removed_cylinders, the cylinders the diver removed, so a
    // resync or re-parse does not add them back (issue #5520). Nullable, no
    // backfill; the floor does not move. Numbered 432: open work (#5419,
    // #5536) claims 431.
    432,
    // v433: media_owner_links and document_owner_links; every single owner
    // column on media and documents moves into them (issue #5272). The
    // floor rises to 433. Numbered 433: open work claimed 430 to 432; main left 433 for it.
    433,
    // v434: diver_settings.suggest_regulator_from_last_dive, whether a
    // chosen cylinder size fills in its last regulator (issue #5569).
    // Defaulted on, no backfill; the floor does not move. Numbered 434: open
    // work claims 431 (#5419, #5536) and 433 (#5570).
    434,
    // v436: the switches that only declare the gas a dive starts on, which
    // a file import stored at the first sample, are removed (issue #5582).
    // Data only, so the floor does not move. Numbered 436: open work claims
    // 431 (#5419) and 435 (#5536).
    436,
    // v437: dives.exposure_protection (issue #5144). A nullable column an
    // older peer omits, so the floor does not move. Numbered 437: main
    // holds 436 and open work (#5536) claims 435.
    437,
    // v438: certifications.is_archived, a card kept as a record that no
    // longer warns or counts (issue #5601). Defaulted off, no backfill; the
    // floor does not move. Numbered 438: main holds 437 and 439
    // and left 438 for this change.
    438,
    // v439: dive_derived_metrics.in_water_temp_c, the water temperature a
    // dive was spent in, which the Warmest dive record ranks by (issue
    // #5579), and profile_min_temp_c, which the Coldest dive record falls
    // back to (issue #5663). A device-local cache the sweep refills, so the floor does not
    // move. Numbered 439: open work claims 437 (#5639) and 438 (#5647).
    439,
    // v440: a trip's own visibility scale (issue #5543). Nullable columns an
    // older peer omits, so the floor does not move. Numbered 440: main holds
    // 439 and open work claims 438 (#5647).
    440,
    // v441: dives.weather_conditions (issue #5578). A nullable column an
    // older peer omits, so the floor does not move. Numbered 441: main holds
    // 440 and open work claims 438 (#5647).
    441,
    // v442: trips without dates (issue #5287): nullable trip dates (a
    // rebuild) and trip_checklist_items.due_offset_days. Raises the floor.
    // Numbered 442: main holds 441 (#5578) and open work (#5647) claims 438.
    442,
    // v443: a logged dive starts at its entry time where the two disagreed
    // on the same day (issue #5702). Data only, rewritten alike by every
    // device, so the floor does not move. Numbered 443: main holds 442
    // (#5677).
    443,
    // v445: notes a Diving Log import stored as RTF become plain text
    // (issue #5754), each published as an edit. Data only; the floor does
    // not move. Numbered 445: open work (#5737, #5738) claims 444.
    445,
    // v446: dive_plans.overhead_json, the overhead (cave) settings of an
    // open-circuit plan (issue #5534). Additive and nullable, no backfill;
    // the floor does not move. Renumbered from 444, which main passed while
    // this was open: a database at 445 would never run a rung below it.
    // Numbered 446: main holds 445 (#5754).
    446,
    // v447: buddies.name_suffix, an optional label shown after a buddy's
    // name to tell same-named buddies apart (issue #5795). Additive and
    // nullable, no backfill; the floor does not move.
    447,
    // v451: buddy groups, their members, buddy tags, tags.applies_to_buddies
    // and diver_settings.buddy_list_group_by (issue #5814). New tables and
    // nullable or defaulted columns; the floor does not move. Numbered 451:
    // main holds 447 (#5795), and open #5738, #5846 and #5850 claim 448 to
    // 450.
    451,
    // v452: diver_settings.dive_role_order, each diver's own order of dive
    // roles (issue #5581). Additive nullable column, no backfill; the floor
    // does not move. Renumbered from 437 and then 448 as main moved past
    // them while this was open: a database past a rung never runs it.
    // Numbered 452: main holds 451 (#5814), and open #5738, #5846 and
    // #5850 claim 448 to 450.
    452,
    // v453: service_records.service_time_minutes, a service's optional
    // wall-clock time of day (issue #5851). Additive and nullable, no
    // backfill; the floor does not move. Renumbered from 452 when main took
    // it (#5581): a database past a rung never runs it.
    453,
    // v454: certifications.credential_card_numbers (issue #5734). A nullable
    // column an older peer omits, so the floor does not move. Renumbered
    // from 444, 447, 448 and 452 as main passed them; 454 was held for it
    // while main took 456 and 457, so a database already at 456 or 457 gets
    // the column from the beforeOpen backstop.
    454,
    // v456: diver_settings.marine_life_naming_level, its own sync clock and
    // the mark of a level carried over from an old preference (issue #5844).
    // Nullable, no backfill; the floor does not move. Numbered 456: main
    // holds 453 (#5851), and open #5737 claims 454 and #5738 and #5850 455.
    456,
    // v457: connected_accounts.provider_account_id, the provider's own id
    // for the account a row signed in to (a Dropbox account_id). Additive
    // and nullable, so the floor does not move. Renumbered from 450, 453 and
    // then 455 as main passed them (#5836, #5853, #5844) while this was
    // open; numbered 457: open #5737 claims 454 and #5738 455.
    457,
    // v458: diver_settings.dive_detail_order_customised, whether the diver
    // arranged the Dive Details cards (issue #5940). Not null, default
    // false, no backfill; the floor does not move. Numbered 458: main holds
    // 457, and open #5737 claims 454 and #5738 455.
    458,
    // v459: VDST's own course list (issue #5735). more_agencies_refresher
    // loses 'vdst', which has its own vdst_refresher now, and the specialty
    // currency rules gain VDST's rebreather, cavern and decompression
    // courses. Built-in rules' scopes, rewritten alike by every device, so
    // the floor does not move. Renumbered from 455 and then 458 as main
    // passed them (#5844, #5850, #5940): a database past a rung never runs
    // it.
    459,
    // v460: courses.cost and courses.cost_currency (issue #5912). Nullable
    // columns an older peer omits, so the floor does not move.
    460,
    // v462: media_diver_dismissals, found divers not to be asked about
    // (issue #5887). A new synced table; the floor does not move.
    // Renumbered from 458 and then 460 as main passed 458 and 459 (#5940,
    // #5735); numbered 462: open #5962 claims 460 and #5975 461.
    462,
    // v465: the device-local open_check table, what launch remembers about
    // the last full check (issue #6053). Never synced, so the floor does not
    // move. Numbered 465: main reached it before the queued changes below.
    465,
    // v468: media_diver_dismissals.video_position_ms, a dismissed diver's
    // moment in a video (issue #5887). A nullable column; the floor does
    // not move. Numbered 468: open #6014, #6043, #6045, #6048 and #6065
    // claim 463, #6018 464, #6064 466 and #6070 467.
    468,
    // v477: trip_costs.dives_each and course_id, and trip_cost_dives, the
    // dives that used a cost line (issue #5959). Nullable columns and a new
    // synced table; the floor does not move. Renumbered from 467 as main
    // passed it (#6066); numbered 477: open PRs claim 469 to 476.
    477,
    // v480: pre_dive_session_items.reconfirmed_at and recheck_failed_at,
    // and diver_settings.checklist_recheck_minutes (issue #6075). Additive,
    // so the floor does not move. Renumbered from 471 as main passed
    // it (#6070); numbered 480: open PRs claim up to 477, and two of them
    // must move past it.
    480,
    // v491: diver_settings.buddy_picker_sort, the order the diver left the
    // Select Buddies sheet in (issue #6026). A nullable column an older peer
    // omits, no backfill; the floor does not move. Numbered 491: main is at
    // 480, open PRs that must pass it will take the next few, and open #6110
    // claims 492.
    491,
    // v500: dive_centers.stamp_svg, a dive center's stamp as a one-colour
    // SVG (issue #6013). Nullable, no backfill; the floor does not move.
    // Renumbered five times as main passed it, last from 485 (#6065);
    // numbered 500: open pull requests claim 492 to 495, and others that
    // main has passed will take the next few.
    500,
    // v513: diver_settings.auto_trip_cover, whether a trip with no chosen
    // cover shows one of its own photos (issue #6062). Not null, default
    // true; the floor does not move. Numbered 513: main holds 500, and open
    // PRs that main has passed will take the next few.
    513,
    // v520: trip_courses, the courses a diver takes on a trip and the days
    // they run (issue #5913). A new synced table; the floor does not move.
    // Renumbered from 493 as main passed it (#6014); numbered 520: PRs
    // that main has passed will take the numbers before it.
    520,
    // v533: transmitters.on_rental_cylinders, a transmitter moved between
    // rented cylinders (issue #5838). Additive with a default, so the floor
    // does not move. Renumbered from 475 and then 492 as main passed them
    // (#6070, #6014); numbered 533: main holds 520, and 521 to 532 are
    // left for the ten open PRs that main has passed.
    533,
    // v540: species.is_group, whether an entry is a group (issue #5692). A
    // synced column, and the floor moves to it. Numbered 540: main is at 533,
    // and open PRs it has passed will take the numbers before it.
    540,
    // v570: dive_centers.opening_hours (issue #4667). A nullable column an
    // older peer omits, no backfill; the floor does not move. Renumbered
    // from 474 as main passed it, last by #6110; numbered 570: main holds
    // 540, and open PRs have taken the numbers up to 560.
    570,
    // v590: dive_centers.affiliation_numbers (issue #5661). A synced column,
    // and the floor moves to it. Renumbered from 550 when #6087 passed it;
    // numbered 590: main is at 570, and open PRs claim up to 580.
    590,
    // v610: course_instructors, everyone who taught a course (issue #5728).
    // A new synced table, seeded from each course's single instructor; the
    // floor does not move. Renumbered from 476, 478, 540 and then 580 as
    // main passed them (#6070, #6077, #6111, #6102): a database past a rung
    // never runs it. Numbered 610: main holds 590, and an open PR claims 600.
    610,
    // v620: chart_presets, a diver's named dive profile chart presets
    // (issue #5504). A new synced table; the floor does not move.
    // Renumbered from 477, 494, 560 and then 600 as main passed them
    // (#5959, #5913, #6087, #6118); numbered 620: main holds 610, and no
    // open work claims a number above it.
    620,
    // v640: courses may be planned before their start date is known
    // (issue #5677). The start date becomes nullable, and the floor moves to
    // it. The captured main commit owns this rung and floor.
    640,
    // v650: dive_centers.whatsapp, a center's WhatsApp number (issue #5660).
    // A synced column, and the floor moves to it. Numbered 650: main holds
    // 640, and open #5975 claims 630.
    650,
    // v670: diver_settings.ccr_ascent_setpoint_stages and
    // dive_plans.ascent_setpoint_stages, CCR ascent setpoint stages (issue
    // #5923). Nullable columns an older peer omits, so the floor does not
    // move. Renumbered from 464 as main passed it; numbered 670: main holds
    // 650, and open pull requests claim up to 660.
    670,
    // v690: dive_tanks.fill_card_id and fill_card_fills, the fill card a tank
    // was filled from (issue #6093). Synced columns, and the floor moves to
    // it. Numbered 690: main holds 670, and open #6045 claims 680.
    690,
    // v700: diver_settings.auto_assign_site_on_download and
    // use_phone_location_for_site, the switches for linking a downloaded
    // dive to the nearest own site (issue #5967). Defaulted on, no
    // backfill; the floor does not move. Renumbered from 461, 496, 551, 630
    // and then 670 as main passed them; numbered 700: main holds 690, and
    // open #6048 claims it too.
    700,
    // v780: equipment.buyer_buddy_id, buyer_dive_center_id, sale_price and
    // sale_currency, what a gear item sold for and to whom (issue #6254).
    // Synced columns, and the floor moves to it. Numbered 780: main holds
    // 700, and open pull requests claim up to 760.
    780,
    // v790: diver_settings.show_modeled_buoyancy, whether a dive's page shows
    // the modeled buoyancy below its weights (issue #6320). Defaulted on, no
    // backfill; the floor does not move. Numbered 790: main holds 700, and
    // open PRs claim 701 to 780.
    790,
    // v791: Local dive energy candidates and export receipts.
    // #6048 takes v791 and #6045 follows at v792. The floor stays at v780.
    791,
    // v820: diver_settings.planner_bailout_gf_enabled/low/high and
    // dive_plans.bailout_gf_low/high, the gradient factors of a loop plan's
    // open-circuit bailout (issue #5924). Off by default, no backfill; the
    // floor does not move. Numbered 820: main holds 791, and open
    // PRs claim up to 810.
    820,
    // v830: pre_dive_checklist_template_items.value_optional and
    // pre_dive_session_items.value_optional, a required step that may be done
    // without its reading (issue #6271). Defaulted off, no backfill; the
    // floor does not move. Numbered 830: main holds 820, and open
    // PRs claim up to 810.
    830,
    // v840: dive_computers.is_backup, whether a computer is only carried as a
    // backup, so a merge leaves out the cylinders only it lists (issue
    // #6410). Defaulted off, no backfill; the floor does not move. Numbered
    // 840: main holds 830, and open PRs claim up to 837 and 850.
    840,
    // v880: insights_map_views, a diver's saved views of the Insights map
    // (issue #6431). A new synced table; the floor does not move. Numbered
    // 880: main holds 840, and open pull requests claim up to 860.
    880,
  ];

  /// Returns the number of migration steps that will execute when upgrading
  /// from [fromVersion] to [currentSchemaVersion].
  static int migrationStepCount(int fromVersion) {
    return migrationVersions.where((v) => v > fromVersion).length;
  }

  @override
  int get schemaVersion => currentSchemaVersion;

  /// The upgrade ladder, the helpers its rungs call and the backstops
  /// that run on a full pass live in `migrations/`, outside this library.
  /// drift_dev resolves all of this library while it generates code, so
  /// what is declared here is paid for on every build (issue #2502).
  @override
  MigrationStrategy get migration => buildMigrationStrategy();
}
