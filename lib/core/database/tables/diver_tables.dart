/// Diver profiles and their settings.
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

/// Per-diver settings (v16)
class DiverSettings extends Table {
  TextColumn get id => text()();
  TextColumn get diverId => text().references(Divers, #id)();
  // Unit settings
  TextColumn get depthUnit => text().withDefault(const Constant('meters'))();
  TextColumn get temperatureUnit =>
      text().withDefault(const Constant('celsius'))();
  TextColumn get pressureUnit => text().withDefault(const Constant('bar'))();
  TextColumn get volumeUnit => text().withDefault(const Constant('liters'))();
  TextColumn get weightUnit =>
      text().withDefault(const Constant('kilograms'))();
  TextColumn get altitudeUnit => text().withDefault(const Constant('meters'))();

  /// v263: geographic distance unit, a DistanceUnit name (issue #2030).
  /// Backfilled from depth_unit as the column is added.
  TextColumn get distanceUnit =>
      text().withDefault(const Constant('kilometers'))();

  /// v170: renamed from sacUnit. Holds a GasConsumptionDisplay name (sac,
  /// rmv, both). The Drift getter name is also the sync wire key, so this
  /// rename raises minimumCompatibleSchemaVersion; see
  /// SyncDataSerializer._renamedWireKeys for the receiving-side tolerance.
  TextColumn get gasConsumptionDisplay =>
      text().withDefault(const Constant('both'))();

  /// v155: which equation of state converts cylinder pressure to gas volume.
  ///
  /// 'real' reproduces the compressibility-corrected math the app used
  /// unconditionally before the preference existed, so upgrading changes
  /// nobody's numbers; 'ideal' matches hand calculation (issue #828).
  TextColumn get gasModel => text().withDefault(const Constant('real'))();

  /// v193: default water type for a new dive plan (salt, fresh, custom).
  TextColumn get defaultPlannerWaterType =>
      text().withDefault(const Constant('salt'))();
  TextColumn get defaultCurrency => text().withDefault(const Constant('USD'))();

  /// v403: the currencies this diver lists first in every currency picker, a
  /// JSON list of ISO 4217 codes in the diver's order (issue #4997). Null
  /// means the built-in defaults; an empty list means none.
  TextColumn get preferredCurrencyCodes => text().nullable()();

  /// v144: per-diver calibration deciding which measured distances count as
  /// excellent/good/moderate/poor visibility.
  ///
  /// Presentational only -- dives always store the measured distance, so
  /// changing this re-labels a logbook without altering any dive. Defaults to
  /// 'tropical', which reproduces the thresholds hardcoded before v144 so
  /// upgrading re-labels nobody's existing dives.
  TextColumn get visibilityScalePreset =>
      text().withDefault(const Constant('tropical'))();

  /// Custom calibration thresholds in meters, used only when
  /// [visibilityScalePreset] is 'custom'.
  RealColumn get visibilityScaleExcellentM => real().nullable()();
  RealColumn get visibilityScaleGoodM => real().nullable()();
  RealColumn get visibilityScaleModerateM => real().nullable()();

  /// v422: the fresh water visibility scale (issue #5212). The four columns
  /// above are the salt scale, which also labels dives of unknown water
  /// type. A null preset means "Same as salt"; it is never a copy of salt's
  /// values, so a later change to the salt scale carries through.
  TextColumn get visibilityScaleFreshPreset => text().nullable()();

  /// Custom fresh water thresholds in meters, used only when
  /// [visibilityScaleFreshPreset] is 'custom'. Kept while another preset is
  /// active, so switching back to Custom restores them.
  RealColumn get visibilityScaleFreshExcellentM => real().nullable()();

  /// Custom fresh water threshold for Good, in meters (v422).
  RealColumn get visibilityScaleFreshGoodM => real().nullable()();

  /// Custom fresh water threshold for Moderate, in meters (v422).
  RealColumn get visibilityScaleFreshModerateM => real().nullable()();

  /// v422: the brackish water visibility scale (issue #5212). As the fresh
  /// columns: a null preset means "Same as salt".
  TextColumn get visibilityScaleBrackishPreset => text().nullable()();

  /// Custom brackish water threshold for Excellent, in meters (v422), used
  /// only when [visibilityScaleBrackishPreset] is 'custom'.
  RealColumn get visibilityScaleBrackishExcellentM => real().nullable()();

  /// Custom brackish water threshold for Good, in meters (v422).
  RealColumn get visibilityScaleBrackishGoodM => real().nullable()();

  /// Custom brackish water threshold for Moderate, in meters (v422).
  RealColumn get visibilityScaleBrackishModerateM => real().nullable()();

  /// v150: how GPS coordinates are rendered and entered (issue #1041).
  ///
  /// Presentational only -- coordinates are always stored as decimal-degree
  /// doubles, so changing this re-renders every site without altering a
  /// single stored value. Defaults to 'decimalDegrees', which is what the app
  /// showed before v150.
  TextColumn get coordinateFormat =>
      text().withDefault(const Constant('decimalDegrees'))();

  /// v151: seascape terrain appearance (ramp range/banding, contour mode
  /// and custom levels, steep-wall angle) as one JSON blob, per-diver so
  /// it syncs. Nullable ON PURPOSE: null marks a row that predates v151
  /// and has never held a value, which is what lets a device adopt its
  /// legacy device-local pref exactly once (see SettingsNotifier).
  TextColumn get seascapeAppearance => text().nullable()();

  /// v222: per-site manual override of the site terrain's vertical
  /// exaggeration (issue #2141 follow-up), keyed by dive site id, JSON
  /// object of `siteId` to `factor`. Per-diver so it syncs, like
  /// [seascapeAppearance]. Null/missing key means "use the automatic
  /// value" for that site.
  TextColumn get seascapeVerticalExaggerationOverrides => text().nullable()();
  // Time/Date format settings
  TextColumn get timeFormat =>
      text().withDefault(const Constant('twelveHour'))();
  TextColumn get dateFormat => text().withDefault(const Constant('mmmDYYYY'))();

  /// v343: the day a week starts on, a FirstDayOfWeek name (issue #4232).
  /// 'auto' follows the device's region.
  TextColumn get firstDayOfWeek => text().withDefault(const Constant('auto'))();
  // Theme
  TextColumn get themeMode => text().withDefault(const Constant('system'))();
  TextColumn get themePreset =>
      text().withDefault(const Constant('submersion'))();
  // Color accents (optional per-surface icon tinting; all default off)
  BoolColumn get accentNavIcons =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get accentSectionHeaders =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get accentListIcons =>
      boolean().withDefault(const Constant(false))();
  // Locale (language preference: 'system', 'en', 'es', 'fr', etc.)
  TextColumn get locale => text().withDefault(const Constant('system'))();
  // Language for reverse-geocoded place names, ISO 639-1 (issue #1187, v166)
  TextColumn get placeNameLanguage =>
      text().withDefault(const Constant('en'))();
  // Defaults
  TextColumn get defaultDiveType =>
      text().withDefault(const Constant('recreational'))();
  RealColumn get defaultTankVolume =>
      real().withDefault(const Constant(12.0))();

  /// Bar. REAL since v275 so a pressure entered in psi keeps its value
  /// (issue #3091); whole bar before that.
  RealColumn get defaultStartPressure =>
      real().withDefault(const Constant(200.0))();
  TextColumn get defaultTankPreset =>
      text().nullable().withDefault(const Constant('al80'))();
  BoolColumn get applyDefaultTankToImports =>
      boolean().withDefault(const Constant(false))();
  // Decompression settings
  // The app's default (AppSettings, GF 50/85, the Medium preset). Every
  // insert names its values; this is the fallback for one that does not.
  IntColumn get gfLow => integer().withDefault(const Constant(50))();
  IntColumn get gfHigh => integer().withDefault(const Constant(85))();
  RealColumn get ppO2MaxWorking => real().withDefault(const Constant(1.4))();
  RealColumn get ppO2MaxDeco => real().withDefault(const Constant(1.6))();
  // Per-O2-band deco ppO2 limits (v319, issue #3580): an optional,
  // finer-grained alternative to the single ppO2MaxDeco above, scoped to
  // the Dive Planner only. Off by default; ppO2MaxDeco keeps governing
  // every deco gas until the diver turns this on. Defaults match
  // ppO2MaxDeco so turning it on changes nothing until adjusted.
  BoolColumn get ppO2DecoBandsEnabled =>
      boolean().withDefault(const Constant(false))();
  RealColumn get ppO2DecoBand1 => real().withDefault(const Constant(1.6))();
  RealColumn get ppO2DecoBand2 => real().withDefault(const Constant(1.6))();
  RealColumn get ppO2DecoBand3 => real().withDefault(const Constant(1.6))();
  // Explicit MOD for 100% O2 (v319, issue #3580): bypasses the ppO2 formula
  // (and any environment adjustment) for a pure-O2 deco gas when on. Off
  // by default; a pure-O2 gas keeps following ppO2MaxDeco/the bands until
  // the diver turns this on. 6.0 m matches ppO2MaxDeco's default (1.6) on
  // the flat model, so turning it on changes nothing until adjusted.
  BoolColumn get maxO2DepthEnabled =>
      boolean().withDefault(const Constant(false))();
  RealColumn get maxO2DepthMeters => real().withDefault(const Constant(6.0))();
  // CCR ppO2 limits (v231, issue #2342): the diver's default setpoints and
  // the ppO2 a diluent may reach on a flush, which sets its MOD.
  RealColumn get ccrSetpointLow => real().withDefault(const Constant(0.7))();
  RealColumn get ccrSetpointHigh => real().withDefault(const Constant(1.3))();
  // The depth (m) a CCR plan switches from the low to the high setpoint
  // (v387, issue #3793). A plan's own switch depth, or its switch-off flag,
  // overrides it.
  RealColumn get ccrSetpointSwitchDepth =>
      real().withDefault(const Constant(10.0))();
  RealColumn get ccrDiluentModPpO2 => real().withDefault(const Constant(1.6))();
  IntColumn get cnsWarningThreshold =>
      integer().withDefault(const Constant(80))();
  RealColumn get ascentRateWarning => real().withDefault(const Constant(9.0))();
  RealColumn get ascentRateCritical =>
      real().withDefault(const Constant(12.0))();
  BoolColumn get showCeilingOnProfile =>
      boolean().withDefault(const Constant(true))();
  BoolColumn get showAscentRateColors =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get showNdlOnProfile =>
      boolean().withDefault(const Constant(true))();
  RealColumn get lastStopDepth => real().withDefault(const Constant(3.0))();
  RealColumn get decoStopIncrement => real().withDefault(const Constant(3.0))();
  // coverage:ignore-start
  /// Index of AscentGasSet (0 = allCarried). Drives the ideal-gas ascent set.
  IntColumn get ascentGasSet => integer().withDefault(const Constant(0))();
  // coverage:ignore-end
  BoolColumn get o2Narcotic => boolean().withDefault(const Constant(true))();
  RealColumn get endLimit => real().withDefault(const Constant(30.0))();
  BoolColumn get icdWarningsEnabled =>
      boolean().withDefault(const Constant(true))();
  BoolColumn get useDiveComputerCnsData =>
      boolean().withDefault(const Constant(false))();
  // The per-metric data sources stay at DEFAULT 1 (calculated) even though a
  // new diver gets computer (#1859): that default lives in AppSettings, which
  // every settings row is written from. Sync fills a key missing from an
  // older peer's payload with this column default and writes it over the
  // local row, so a 0 here would move existing libraries to computer.
  // Applies to the GTR and deco stop sources below too. The ceiling line has
  // no source (#755); its column was dropped in v261 (#767).
  IntColumn get defaultNdlSource => integer().withDefault(const Constant(1))();
  IntColumn get defaultTtsSource => integer().withDefault(const Constant(1))();
  IntColumn get defaultCnsSource => integer().withDefault(const Constant(1))();
  // Gas time remaining on the profile chart (v177). Source is a
  // MetricDataSource index: 0 = computer, 1 = calculated. Reserve is bar.
  IntColumn get defaultGtrSource => integer().withDefault(const Constant(1))();
  RealColumn get gtrReservePressure =>
      real().withDefault(const Constant(50.0))();
  // CNS calculation method: 'classic' | 'shearwater' | 'subsurface' (v113)
  TextColumn get cnsCalculationMethod =>
      text().withDefault(const Constant('shearwater'))();
  // Deco stop band on the profile chart (v133). Source is a MetricDataSource
  // index: 0 = computer, 1 = calculated.
  BoolColumn get showDecoStopsOnProfile =>
      boolean().withDefault(const Constant(true))();
  IntColumn get defaultDecoStopSource =>
      integer().withDefault(const Constant(1))();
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
  // v163: whether synthesized ("(est.)") tank pressure lines are drawn on the
  // profile chart at all (issue #731). Defaults to true, preserving the
  // behavior estimates shipped with. Ignored for coverage for the reason
  // given below: the declaration is a codegen input, never executed. Its
  // default is pinned by migration_v163_estimated_tank_pressure_default_test.
  // coverage:ignore-start
  BoolColumn get defaultShowEstimatedTankPressure =>
      boolean().withDefault(const Constant(true))();
  // coverage:ignore-end
  // Drift column declarations are codegen inputs shadowed by the generated
  // table at runtime, so this line is never executed (every sibling column
  // getter is likewise uncovered). The default is verified via the migration
  // and settings tests, not by exercising this declaration.
  // coverage:ignore-start
  BoolColumn get defaultShowAscentRateLine =>
      boolean().withDefault(const Constant(false))();
  // coverage:ignore-end
  // coverage:ignore-start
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
  // Site detail page card order, visibility and fold state (v218): JSON
  // array in the dive_detail_sections format. Null reads as the defaults.
  TextColumn get siteDetailSections => text().nullable()();
  // Site detail page layout: detailed | list (v218). Null reads as detailed.
  TextColumn get siteDetailLayout => text().nullable()();
  // Gear item page card order and visibility (v408, issue #4975): JSON array
  // of {id, visible}. Null reads as the defaults.
  TextColumn get equipmentDetailSections => text().nullable()();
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
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// Hybrid Logical Clock for cross-device conflict resolution
  /// (nullable: rows written before HLC rollout fall back to updatedAt).
  TextColumn get hlc => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
