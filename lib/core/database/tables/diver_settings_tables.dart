/// Per-diver settings, split out of `diver_tables.dart` to keep each table
/// library under the 800-line guard.
library;

// Table classes are pure drift DSL. build_runner reads the column
// getter bodies to generate the `$<Table>Table` subclasses, whose
// fields override the getters, so the bodies never run and no test
// can cover them.
// coverage:ignore-file

import 'package:drift/drift.dart';

import 'package:submersion/core/database/tables/diver_settings_leading_columns.dart';
// drift_dev resolves the mixin's `references(Divers, #id)` in this library,
// so without this import it drops the foreign key without an error. The
// analyzer cannot see that use (diver_settings_leading_columns_test.dart).
// ignore: unused_import
import 'package:submersion/core/database/tables/diver_tables.dart';

/// Per-diver settings (v16)
class DiverSettings extends Table with DiverSettingsLeadingColumns {
  // Post-dive safety review (safety features phase 1, v123)
  BoolColumn get safetyReviewEnabled =>
      boolean().withDefault(const Constant(true))();
  // JSON array of SafetyRuleId.dbValue strings; null/absent = none disabled.
  TextColumn get safetyReviewDisabledRules => text().nullable()();
  // Flying-after-diving conservatism (NoFlyPreset.dbValue, v125).
  TextColumn get noFlyPreset =>
      text().withDefault(const Constant('standard'))();
  // v202: exposure thresholds for service clocks. Stored metric.
  RealColumn get coldWaterThresholdC =>
      real().withDefault(const Constant(10.0))();
  RealColumn get deepDiveThresholdM =>
      real().withDefault(const Constant(30.0))();
  RealColumn get highO2ThresholdPercent =>
      real().withDefault(const Constant(40.0))();
  // v206: condition engine master toggle and the disabled rule ids (JSON
  // list of ConditionRuleId.dbValue); null or absent = none disabled.
  BoolColumn get conditionEngineEnabled =>
      boolean().withDefault(const Constant(true))();
  TextColumn get conditionDisabledRules => text().nullable()();
  // Emergency card (v126): hidden bundled chamber ids (JSON list) and a
  // manual region override (ISO country code).
  TextColumn get hiddenChamberIds => text().nullable()();
  TextColumn get emergencyRegion => text().nullable()();

  /// v227: built-in tank presets the diver hid from the pickers (issue
  /// #2305), JSON list of preset slugs. Null or absent = none hidden.
  TextColumn get hiddenTankPresetIds => text().nullable()();

  /// v265: muted Insights observation rules (#2381), JSON list of
  /// ObservationRuleId.dbValue. Null or absent = none muted.
  TextColumn get insightsMutedObservationRules => text().nullable()();

  /// v269: built-in catalog entries the diver hid from the pickers (issue
  /// #401), a JSON object of catalog key to id list. Null or absent = none
  /// hidden.
  TextColumn get hiddenBuiltInIds => text().nullable()();
  // Appearance settings
  BoolColumn get showDepthColoredDiveCards =>
      boolean().withDefault(const Constant(false))();
  // Card coloring settings (v35)
  TextColumn get cardColorAttribute =>
      text().withDefault(const Constant('none'))();
  TextColumn get cardColorGradientPreset =>
      text().withDefault(const Constant('ocean'))();
  IntColumn get cardColorGradientStart => integer().nullable()();
  IntColumn get cardColorGradientEnd => integer().nullable()();
  // Tissue visualization settings
  TextColumn get tissueColorScheme =>
      text().withDefault(const Constant('classic'))();
  TextColumn get tissueVizMode =>
      text().withDefault(const Constant('heatMap'))();
  BoolColumn get showMapBackgroundOnDiveCards =>
      boolean().withDefault(const Constant(false))();

  /// Whether a dive card shows one of the dive's photos behind its text
  /// (v347). It takes precedence over the map; a dive with no usable photo
  /// falls back to the map or the attribute colour.
  BoolColumn get showPhotoBackgroundOnDiveCards =>
      boolean().withDefault(const Constant(false))();

  /// Opacity (0..1) of the black overlay over a dive card's photo on the
  /// dark theme (v347).
  RealColumn get cardPhotoOverlayDark =>
      real().withDefault(const Constant(0.6))();

  /// Opacity (0..1) of the white overlay over a dive card's photo on the
  /// light theme (v347).
  RealColumn get cardPhotoOverlayLight =>
      real().withDefault(const Constant(0.6))();
  BoolColumn get showMapBackgroundOnSiteCards =>
      boolean().withDefault(const Constant(false))();

  /// A small flag beside site locations (v360, issue #4426). Covered every
  /// flag until v396; now the Sites switch only (issue #5001).
  BoolColumn get showCountryFlags =>
      boolean().withDefault(const Constant(true))();

  /// A small flag beside each dive's site location (v396, issue #5001),
  /// seeded from [showCountryFlags] on upgrade.
  BoolColumn get showDiveCountryFlags =>
      boolean().withDefault(const Constant(true))();

  /// A small flag badge on each buddy's photo (v396, issue #5001), seeded
  /// from [showCountryFlags] on upgrade.
  BoolColumn get showBuddyCountryFlags =>
      boolean().withDefault(const Constant(true))();

  /// The flags of each trip's countries (v396, issue #5001), seeded from
  /// [showCountryFlags] on upgrade.
  BoolColumn get showTripCountryFlags =>
      boolean().withDefault(const Constant(true))();

  /// Whether a trip with no chosen cover shows one of its own photos at the
  /// top of its page (v513, issue #6062). Only this choice is stored, never
  /// the photo.
  BoolColumn get autoTripCover => boolean().withDefault(const Constant(true))();

  /// A small flag beside each dive center's location (v413, issue #5333),
  /// seeded from [showCountryFlags] on upgrade.
  BoolColumn get showDiveCenterCountryFlags =>
      boolean().withDefault(const Constant(true))();
  // Dive profile markers
  BoolColumn get showMaxDepthMarker =>
      boolean().withDefault(const Constant(true))();
  BoolColumn get showPressureThresholdMarkers =>
      boolean().withDefault(const Constant(false))();
  // Dive details pins a thin profile strip once the profile card scrolls
  // away (v359, issue #4423).
  BoolColumn get pinProfileOnScroll =>
      boolean().withDefault(const Constant(true))();
  // Dive list view mode (v51)
  TextColumn get diveListViewMode =>
      text().withDefault(const Constant('detailed'))();

  /// Fold consecutive same-trip dives under a trip header in the dive list
  /// (v204, issue #1193). Off by default: grouping changes the structure of
  /// the list, so existing divers opt in rather than being reorganised.
  BoolColumn get groupTripsInDiveList =>
      boolean().withDefault(const Constant(false))();

  /// Pre-populate every import with a "{source} Import {date}" tag (v211,
  /// issue #998). On by default, matching the wizard's long-standing
  /// behavior; divers who find the tags pile up too fast can turn this off
  /// from the tag management screen. This is only the starting point for a
  /// new import session -- the review step's Import Options sheet lets the
  /// diver override it for that one import without touching this default.
  BoolColumn get autoTagImports =>
      boolean().withDefault(const Constant(true))();

  /// Whether a dive computer download defaults to the computer's owner when
  /// that is another profile (v310, issue #2050). Only the review step's
  /// starting choice: the computer is recognised either way.
  BoolColumn get downloadsFollowComputerOwner =>
      boolean().withDefault(const Constant(true))();

  /// Whether a rebreather download leaves out an open-circuit gas that no
  /// transmitter read and the diver never breathed (v315, issue #3668). Off
  /// keeps every gas the computer reports.
  BoolColumn get omitUnusedOcGases =>
      boolean().withDefault(const Constant(false))();
  // List view modes for other features (v52)
  TextColumn get siteListViewMode =>
      text().withDefault(const Constant('detailed'))();
  TextColumn get tripListViewMode =>
      text().withDefault(const Constant('detailed'))();
  TextColumn get equipmentListViewMode =>
      text().withDefault(const Constant('detailed'))();
  TextColumn get buddyListViewMode =>
      text().withDefault(const Constant('detailed'))();
  TextColumn get diveCenterListViewMode =>
      text().withDefault(const Constant('detailed'))();

  /// v262 (issue #2948): the certification and course list view modes,
  /// which were in-memory only and reset on every restart.
  TextColumn get certificationListViewMode =>
      text().withDefault(const Constant('detailed'))();
  TextColumn get courseListViewMode =>
      text().withDefault(const Constant('detailed'))();

  /// v323 (issue #3748): how the diver left each list, so it comes back the
  /// same way. Null until the diver changes that list, which reads as the
  /// list's starting order. Sorts are `field:direction`, groupings enum
  /// names; an unknown value (from a newer build) is kept, not cleared.
  TextColumn get diveListSort => text().nullable()();
  TextColumn get divePlanListSort => text().nullable()();
  TextColumn get tripListSort => text().nullable()();
  TextColumn get courseListSort => text().nullable()();
  TextColumn get buddyListSort => text().nullable()();
  TextColumn get diveCenterListSort => text().nullable()();
  TextColumn get siteListSort => text().nullable()();
  TextColumn get certificationListSort => text().nullable()();
  TextColumn get equipmentListSort => text().nullable()();
  TextColumn get siteListGroupBy => text().nullable()();
  TextColumn get certificationListGroupBy => text().nullable()();

  /// v451: the Buddies list's grouping (none, group, tag; issue #5814).
  /// Null reads as none.
  TextColumn get buddyListGroupBy => text().nullable()();

  /// v491: the order the Select Buddies sheet lists buddies in (issue
  /// #6026), apart from the Buddies list's own sort. Null reads as dive count.
  TextColumn get buddyPickerSort => text().nullable()();

  /// v323: the gear arrangement as JSON, moved here from the app-wide
  /// `equipment_arrangement` settings key. Null falls back to that key.
  TextColumn get equipmentArrangement => text().nullable()();

  /// v323: the Equipment page's group-by-location switch, moved here from
  /// the app-wide `equipment_group_by_location` key. Null falls back to it.
  BoolColumn get equipmentGroupByLocation => boolean().nullable()();

  /// v351: the Equipment page's folded group keys, a JSON list (issue
  /// #4184). Null or empty means every group open.
  TextColumn get equipmentCollapsedGroups => text().nullable()();

  /// v365: the custom colours the diver picked for their gear, a JSON list,
  /// most recent first (issue #4537). Null or empty means none remembered.
  TextColumn get recentEquipmentColors => text().nullable()();

  /// v323: the clock the arrangement columns above, the list view modes and
  /// [groupTripsInDiveList] sync under (`SyncFactGroups`), so a sort tap
  /// never restamps [hlc] and republishes the diver's other settings.
  TextColumn get listArrangementHlc => text().nullable()();

  /// v262 (issue #2948): profile metric overlays follow the zoomed depth
  /// window, and the passive-SCR ratio. Both were device-local prefs.
  /// Nullable ON PURPOSE: null marks a row that has never held a value,
  /// which is what lets each device adopt its old pref into it (see
  /// SettingsNotifier). Null reads as off and 100.
  BoolColumn get profileMetricsFollowViewport => boolean().nullable()();
  RealColumn get pscrRatio => real().nullable()();

  /// v389 (issue #5069): the profile chart zooms time alone. Pairs with
  /// [profileMetricsFollowViewport] as one Zoom choice, so it has the same
  /// shape: nullable ON PURPOSE, null marking a row that has never held a
  /// value, adopted from this device's pref like the pair above. Null reads
  /// as off.
  BoolColumn get profileZoomTimeOnly => boolean().nullable()();

  /// v456 (issue #5844): how readily marine life identification suggests a
  /// species, a NamingLevel id. It was a per-device preference, so two synced
  /// devices named, and counted to review, different species. Nullable ON
  /// PURPOSE, like the columns above: null marks a row that has never held a
  /// value, which adopts this device's pref. Null reads as the default level.
  TextColumn get marineLifeNamingLevel => text().nullable()();

  /// v456 (issue #5844): the clock [marineLifeNamingLevel] syncs under, its
  /// own rather than the row's (SyncFactGroups.diverSettingsNamingLevel), so
  /// a device whose row is newer for another setting still takes a level
  /// chosen elsewhere. Null while the level has never been chosen.
  TextColumn get marineLifeNamingLevelHlc => text().nullable()();

  /// v456 (issue #5844): true when [marineLifeNamingLevel] was carried over
  /// from this device's old preference rather than chosen. A chosen level
  /// outranks a carried-over one whatever the clocks say, so a device that
  /// upgrades late never lets its old preference beat a level picked on
  /// another device. Syncs with the level, under its clock.
  BoolColumn get marineLifeNamingLevelAdopted => boolean().nullable()();
  // Map style (v67)
  TextColumn get mapStyle =>
      text().withDefault(const Constant('openStreetMap'))();
  // v415: whether maps draw OpenSeaMap seamarks (issue #5356).
  BoolColumn get mapSeamarks => boolean().withDefault(const Constant(false))();
  // v415: whether maps draw NOAA charts, US waters only (issue #5356).
  BoolColumn get mapNoaaCharts =>
      boolean().withDefault(const Constant(false))();
  // Auto site matching sensitivity (v76): strict | balanced | relaxed
  TextColumn get siteMatchSensitivity =>
      text().withDefault(const Constant('balanced'))();
  // Read cylinder end pressure at surfacing rather than at the end of the
  // recording (v165, issue #1092).
  BoolColumn get trimTankPressureAtSurfacing =>
      boolean().withDefault(const Constant(true))();
  // Dive profile chart defaults
  TextColumn get defaultRightAxisMetric =>
      text().withDefault(const Constant('temperature'))();
  BoolColumn get defaultShowTemperature =>
      boolean().withDefault(const Constant(true))();
  BoolColumn get defaultShowPressure =>
      boolean().withDefault(const Constant(true))();
  BoolColumn get defaultShowHeartRate =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get defaultShowSac =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get defaultShowEvents =>
      boolean().withDefault(const Constant(true))();
  BoolColumn get defaultShowPpO2 =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get defaultShowPpN2 =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get defaultShowPpHe =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get defaultShowGasDensity =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get defaultShowGf =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get defaultShowSurfaceGf =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get defaultShowMeanDepth =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get defaultShowTts =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get defaultShowGtr =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get defaultShowCns =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get defaultShowOtu =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get defaultShowGasSwitchMarkers =>
      boolean().withDefault(const Constant(true))();

  /// v264: shade late and missed deco gas switches on the profile (#2939).
  BoolColumn get defaultShowLateGasSwitches =>
      boolean().withDefault(const Constant(true))();
  BoolColumn get defaultShowGasTimeline =>
      boolean().withDefault(const Constant(false))();
  // v161: default visibility for the per-cell O2 mV traces (issue #1235).
  BoolColumn get defaultShowO2CellMv =>
      boolean().withDefault(const Constant(false))();
  // v366: default visibility for the isobaric counterdiffusion overlay on the
  // dive profile (issue #4530).
  BoolColumn get defaultShowCounterdiffusion =>
      boolean().withDefault(const Constant(false))();
  // v370: default visibility for the net buoyancy line on the dive profile
  // (issue #4593).
  BoolColumn get defaultShowBuoyancy =>
      boolean().withDefault(const Constant(false))();
  // v379: default visibility for the three Avelo lines on the dive profile
  // (issue #4664): the computer's buoyancy, gas remaining and RMV.
  BoolColumn get defaultShowAveloBuoyancy =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get defaultShowAveloGasRemaining =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get defaultShowComputerRmv =>
      boolean().withDefault(const Constant(false))();
  // v406: default visibility for the trim line on the dive profile, the
  // angle a computer such as the Halcyon Symbios logs (issue #5098).
  BoolColumn get defaultShowTrim =>
      boolean().withDefault(const Constant(false))();
  // v410: default visibility for the deco zone line on the dive profile
  // (issue #5275).
  BoolColumn get defaultShowDecoZone =>
      boolean().withDefault(const Constant(false))();
  // v371: the dive types this diver starred to list first in the pickers, a
  // sorted JSON list of ids (issue #4413). Null means none.
  TextColumn get favouriteDiveTypeIds => text().nullable()();
  // v420: this diver's own order of dive types, a JSON list of ids (issue
  // #5418). Null means alphabetical by the name shown on screen.
  TextColumn get diveTypeOrder => text().nullable()();
  // v452: this diver's own order of dive roles, a JSON list of ids (issue
  // #5581). Null means the default order: built-ins, then custom roles.
  TextColumn get diveRoleOrder => text().nullable()();
  // v163: whether synthesized ("(est.)") tank pressure lines are drawn on the
  // profile chart at all (issue #731). The default, true, is pinned by
  // migration_v163_estimated_tank_pressure_default_test. This and the next
  // two declarations are codegen inputs shadowed by the generated table at
  // runtime, so they are never executed; the migration and settings tests
  // verify their defaults.
  // coverage:ignore-start
  BoolColumn get defaultShowEstimatedTankPressure =>
      boolean().withDefault(const Constant(true))();
  BoolColumn get defaultShowAscentRateLine =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get defaultShowPhotoMarkers =>
      boolean().withDefault(const Constant(true))();
  // coverage:ignore-end
  // Notification settings (v26)
  BoolColumn get notificationsEnabled =>
      boolean().withDefault(const Constant(true))();
  TextColumn get serviceReminderDays =>
      text().withDefault(const Constant('[7, 14, 30]'))(); // JSON array
  TextColumn get reminderTime =>
      text().withDefault(const Constant('09:00'))(); // HH:mm format
  // v122: days before a trip to nag about gear due before trip end.
  IntColumn get tripServiceLeadDays =>
      integer().withDefault(const Constant(14))();
  // v281: calendar months a stretch with no dives must exceed before the
  // trend charts collapse it into a break (issue #3251); 0 is off. Any
  // other value reads as 12. Codegen input, never executed.
  // coverage:ignore-start
  IntColumn get trendGapCollapseMonths =>
      integer().withDefault(const Constant(12))();
  // coverage:ignore-end
  // v284: per-diver profile metric colours (issue #3012), ARGB ints; null is
  // the metric's default (or Auto). Codegen input, never executed.
  // coverage:ignore-start
  IntColumn get profileColorDepth => integer().nullable()();
  IntColumn get profileColorTemperature => integer().nullable()();
  IntColumn get profileColorPressure => integer().nullable()();
  IntColumn get profileColorHeartRate => integer().nullable()();
  IntColumn get profileColorSac => integer().nullable()();
  IntColumn get profileColorMaxDepth => integer().nullable()();
  IntColumn get profileColorCeiling => integer().nullable()();
  IntColumn get profileColorNdl => integer().nullable()();
  IntColumn get profileColorTts => integer().nullable()();
  IntColumn get profileColorGtr => integer().nullable()();
  IntColumn get profileColorCns => integer().nullable()();
  IntColumn get profileColorOtu => integer().nullable()();
  IntColumn get profileColorPpO2 => integer().nullable()();
  IntColumn get profileColorPpN2 => integer().nullable()();
  IntColumn get profileColorPpHe => integer().nullable()();
  IntColumn get profileColorMod => integer().nullable()();
  IntColumn get profileColorDensity => integer().nullable()();
  IntColumn get profileColorGf => integer().nullable()();
  IntColumn get profileColorSurfaceGf => integer().nullable()();
  IntColumn get profileColorMeanDepth => integer().nullable()();
  // v379: the three Avelo lines (issue #4664).
  IntColumn get profileColorAveloBuoyancy => integer().nullable()();
  IntColumn get profileColorAveloGasRemaining => integer().nullable()();
  IntColumn get profileColorComputerRmv => integer().nullable()();
  // v406: the trim line (issue #5098).
  IntColumn get profileColorTrim => integer().nullable()();
  // v410: the deco zone line (issue #5275).
  IntColumn get profileColorDecoZone => integer().nullable()();
  // coverage:ignore-end
  // Data source badge visibility (v55)
  BoolColumn get showDataSourceBadges =>
      boolean().withDefault(const Constant(true))();
  // v237: the diver figure in the dive detail equipment card (issue #2326),
  // on by default and turned on once for every stored diver (issue #3889,
  // v329).
  BoolColumn get showDiveFigure =>
      boolean().withDefault(const Constant(true))();
  // Dive detail section order and visibility (v56) — JSON array
  TextColumn get diveDetailSections => text().nullable()();
  // Dive detail page layout: detailed | list (v185). A stored "compact",
  // from before that layout was dropped, reads back as detailed.
  TextColumn get diveDetailLayout => text().nullable()();

  /// v458 (issue #5940): whether the diver arranged the Dive Details cards
  /// themselves. Set by a drag that changes the order, cleared by Reset to
  /// default. False also covers a diver from before the column, whose saved
  /// order counts as arranged unless it is one of the shipped defaults;
  /// untouched, the page follows the current default order.
  BoolColumn get diveDetailOrderCustomised =>
      boolean().withDefault(const Constant(false))();
  // Site detail page card order, visibility and fold state (v218): JSON
  // array in the dive_detail_sections format. Null reads as the defaults.
  TextColumn get siteDetailSections => text().nullable()();
  // Site detail page layout: detailed | list (v218). Null reads as detailed.
  TextColumn get siteDetailLayout => text().nullable()();
  // Gear item page card order and visibility (v408, issue #4975): JSON array
  // of {id, visible}. Null reads as the defaults.
  TextColumn get equipmentDetailSections => text().nullable()();
  // Where single gear types differ from equipment_detail_sections (v860, issue
  // #4185): JSON object of equipment type to {section id: visible}. Null or
  // absent = every type follows it.
  TextColumn get equipmentTypeSections => text().nullable()();
  // Table view profile panel default visibility (v61)
  BoolColumn get showProfilePanelInTableView =>
      boolean().withDefault(const Constant(true))();
  // Per-section details pane visibility in table view (v63)
  BoolColumn get showDetailsPaneDives =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get showDetailsPaneSites =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get showDetailsPaneBuddies =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get showDetailsPaneTrips =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get showDetailsPaneEquipment =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get showDetailsPaneDiveCenters =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get showDetailsPaneCertifications =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get showDetailsPaneCourses =>
      boolean().withDefault(const Constant(false))();
  // v274: one-time confirmation of the planning safety disclaimer (issue
  // #3120). Off by default; the app never resets it back to false.
  BoolColumn get hasAcceptedPlanningDisclaimer =>
      boolean().withDefault(const Constant(false))();
  // v286: the statuses the Equipment list's default view shows (issue
  // #2628), a JSON array of EquipmentStatus names. Null reads as the factory
  // default, everything but retired, sold and wanted gear.
  TextColumn get equipmentDefaultStatuses => text().nullable()();
  // v296: the automatic underwater colour correction (issue #3520). Off by
  // default, so existing divers' photos look the same after upgrading.
  // Codegen input, never executed.
  // coverage:ignore-start
  BoolColumn get autoColorCorrection =>
      boolean().withDefault(const Constant(false))();
  // coverage:ignore-end
  // v304: planner Setup-accordion global defaults (issue #3552). A new plan
  // resolves each of these when its own field is unset; existing fields
  // (gfLow/gfHigh, ccrSetpointLow/High, ppO2MaxWorking/Deco, o2Narcotic,
  // lastStopDepth) already cover part of the Setup accordion and are reused
  // as-is.
  RealColumn get plannerDescentRate =>
      real().withDefault(const Constant(18.0))();
  RealColumn get plannerAscentRate => real().withDefault(const Constant(9.0))();
  RealColumn get plannerIntermediateAscentRate =>
      real().withDefault(const Constant(6.0))();
  RealColumn get plannerShallowAscentRate =>
      real().withDefault(const Constant(3.0))();
  RealColumn get plannerFinalAscentRate =>
      real().withDefault(const Constant(1.0))();
  IntColumn get plannerGasSwitchStopSeconds =>
      integer().withDefault(const Constant(0))();
  RealColumn get plannerSacBottom => real().withDefault(const Constant(15.0))();
  RealColumn get plannerSacDeco => real().withDefault(const Constant(15.0))();
  // The multiplier on bottom SAC for the stressed/bailout rate
  // (sacStressedEffective), not an absolute rate - keeps "stressed is a
  // multiple of bottom" instead of two globals that can silently diverge.
  RealColumn get plannerSacStressedFactor =>
      real().withDefault(const Constant(2.5))();
  RealColumn get plannerBuddyFactor =>
      real().withDefault(const Constant(2.0))();
  // Hypercapnia-bailout phase (issue #3743): an elevated RMV for a
  // configurable duration at the start of an OC bailout, layered over
  // plannerSacStressedFactor rather than replacing it.
  BoolColumn get plannerHypercapniaEnabled =>
      boolean().withDefault(const Constant(false))();
  RealColumn get plannerHypercapniaFactor =>
      real().withDefault(const Constant(4.0))();
  IntColumn get plannerHypercapniaMinutes =>
      integer().withDefault(const Constant(5))();
  IntColumn get plannerProblemSolvingMinutes =>
      integer().withDefault(const Constant(2))();
  RealColumn get plannerBestMixEndMeters =>
      real().withDefault(const Constant(30.0))();
  RealColumn get plannerDeviationDepthDelta =>
      real().withDefault(const Constant(5.0))();
  IntColumn get plannerDeviationTimeMinutes =>
      integer().withDefault(const Constant(5))();
  RealColumn get plannerBatteryReserveFraction =>
      real().withDefault(const Constant(1.0 / 3.0))();
  RealColumn get plannerWalkSpeedMps =>
      real().withDefault(const Constant(0.8))();

  /// Planner default CMF supply injection rate, surface L/min (v374, issue
  /// #4660; each loop default is the figure every plan used before).
  RealColumn get plannerScrInjectionRate =>
      // Drift copies a default's expression verbatim into database.g.dart, so
      // these three are literals mirroring ScrCalculator's defaults.
      real().withDefault(const Constant(12.0))();

  /// Planner default diver VO2 on a CMF loop, surface L/min.
  RealColumn get plannerScrVo2 => real().withDefault(const Constant(1.3))();

  /// Planner default diver VO2 on a passive (pSCR) loop, surface L/min.
  RealColumn get plannerPscrVo2 => real().withDefault(const Constant(0.72))();
  // v307: planner air-break and turn-pressure global defaults (issue
  // #3552). Nullable, unlike the v304 columns above: null means "no
  // policy"/"no rule", matching today's behaviour for every diver who has
  // not opted in to a default.
  TextColumn get plannerTurnPressureRule => text().nullable()();
  RealColumn get plannerTurnPressureFraction => real().nullable()();
  IntColumn get plannerAirBreakO2Seconds => integer().nullable()();
  IntColumn get plannerAirBreakBreakSeconds => integer().nullable()();
  // v308: planner reserve-pressure default (issue #3552, follow-up to
  // v304-307). Backfilled in the migration from the diver's pressure unit
  // (50 bar / 500 psi), matching addSimplePlan's pre-existing convention.
  RealColumn get plannerReservePressure =>
      real().withDefault(const Constant(50.0))();
  // v480: checklist pause re-check, minutes; 0 is off (issue #6075).
  IntColumn get checklistRecheckMinutes =>
      integer().withDefault(const Constant(10))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// v700: a dive computer download links its new dives to the nearest own
  /// site (issue #5967).
  BoolColumn get autoAssignSiteOnDownload =>
      boolean().withDefault(const Constant(true))();

  /// v700: the automatic site link may use the phone's position (issue
  /// #5967).
  BoolColumn get usePhoneLocationForSite =>
      boolean().withDefault(const Constant(true))();

  /// v790: a dive's page shows the modeled buoyancy below its weights (issue
  /// #6320).
  BoolColumn get showModeledBuoyancy =>
      boolean().withDefault(const Constant(true))();

  /// Hybrid Logical Clock for cross-device conflict resolution
  /// (nullable: rows written before HLC rollout fall back to updatedAt).
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
