/// The leading columns of `DiverSettings`: identity, units, formats, theme,
/// locale, entry defaults, decompression and the profile chart's data
/// sources. Kept in a mixin so `diver_settings_tables.dart` stays well under
/// the 800-line guard of `database_table_libraries_test.dart` (issue #6133).
///
/// These must stay the table's FIRST columns. drift_dev lists a mixin's
/// columns before the class's own, so this block keeps the column order, and
/// with it the generated code and a fresh install's CREATE TABLE, exactly as
/// they were. A new settings column goes in `DiverSettings` itself, never
/// here.
library;

// Table columns are pure drift DSL. build_runner reads the column getter
// bodies to generate the `$<Table>Table` subclasses, whose fields override
// the getters, so the bodies never run and no test can cover them.
// coverage:ignore-file

import 'package:drift/drift.dart';

import 'package:submersion/core/database/tables/diver_tables.dart';

/// The first columns of `DiverSettings`, in their declared order.
mixin DiverSettingsLeadingColumns on Table {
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

  /// v424: the fresh water visibility scale (issue #5212). The four columns
  /// above are the salt scale, which also labels dives of unknown water
  /// type. A null preset means "Same as salt"; it is never a copy of salt's
  /// values, so a later change to the salt scale carries through.
  TextColumn get visibilityScaleFreshPreset => text().nullable()();

  /// Custom fresh water thresholds in meters, used only when
  /// [visibilityScaleFreshPreset] is 'custom'. Kept while another preset is
  /// active, so switching back to Custom restores them.
  RealColumn get visibilityScaleFreshExcellentM => real().nullable()();

  /// Custom fresh water threshold for Good, in meters (v424).
  RealColumn get visibilityScaleFreshGoodM => real().nullable()();

  /// Custom fresh water threshold for Moderate, in meters (v424).
  RealColumn get visibilityScaleFreshModerateM => real().nullable()();

  /// v424: the brackish water visibility scale (issue #5212). As the fresh
  /// columns: a null preset means "Same as salt".
  TextColumn get visibilityScaleBrackishPreset => text().nullable()();

  /// Custom brackish water threshold for Excellent, in meters (v424), used
  /// only when [visibilityScaleBrackishPreset] is 'custom'.
  RealColumn get visibilityScaleBrackishExcellentM => real().nullable()();

  /// Custom brackish water threshold for Good, in meters (v424).
  RealColumn get visibilityScaleBrackishGoodM => real().nullable()();

  /// Custom brackish water threshold for Moderate, in meters (v424).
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

  /// v222: per-site manual override of the site terrain's vertical exaggeration
  /// (issue #2141 follow-up), keyed by dive site id, JSON object of `siteId` to
  /// `factor`. Per-diver so it syncs, like [seascapeAppearance]. Null/missing
  /// key means "use the automatic value" for that site.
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

  /// Whether choosing a cylinder size in the tank editor fills in the
  /// regulator last used with it (v434, issue #5569). On by default.
  BoolColumn get suggestRegulatorFromLastDive =>
      boolean().withDefault(const Constant(true))();
  // Decompression settings
  // The app's default (AppSettings, GF 50/85, the Medium preset). Every
  // insert names its values; this is the fallback for one that does not.
  IntColumn get gfLow => integer().withDefault(const Constant(50))();
  IntColumn get gfHigh => integer().withDefault(const Constant(85))();

  /// Whether a loop plan's open-circuit bailout has gradient factors of its
  /// own (v730, issue #5924). Off, it uses the plan's.
  BoolColumn get plannerBailoutGfEnabled =>
      boolean().withDefault(const Constant(false))();

  /// The bailout's gradient factors while plannerBailoutGfEnabled is on.
  IntColumn get plannerBailoutGfLow =>
      integer().withDefault(const Constant(100))();
  IntColumn get plannerBailoutGfHigh =>
      integer().withDefault(const Constant(100))();
  RealColumn get ppO2MaxWorking => real().withDefault(const Constant(1.4))();
  RealColumn get ppO2MaxDeco => real().withDefault(const Constant(1.6))();
  // Per-O2-band deco ppO2 limits (v319, issue #3580): an optional, finer
  // alternative to the single ppO2MaxDeco above, for the Dive Planner only.
  // Off by default, when ppO2MaxDeco governs every deco gas. Defaults match
  // ppO2MaxDeco, so turning it on changes nothing until adjusted.
  BoolColumn get ppO2DecoBandsEnabled =>
      boolean().withDefault(const Constant(false))();
  RealColumn get ppO2DecoBand1 => real().withDefault(const Constant(1.6))();
  RealColumn get ppO2DecoBand2 => real().withDefault(const Constant(1.6))();
  RealColumn get ppO2DecoBand3 => real().withDefault(const Constant(1.6))();
  // Explicit MOD for 100% O2 (v319, issue #3580): when on, bypasses the ppO2
  // formula (and any environment adjustment) for a pure-O2 deco gas. Off by
  // default, when such a gas follows ppO2MaxDeco or the bands. 6.0 m matches
  // ppO2MaxDeco's default (1.6) on the flat model: no change until adjusted.
  BoolColumn get maxO2DepthEnabled =>
      boolean().withDefault(const Constant(false))();
  RealColumn get maxO2DepthMeters => real().withDefault(const Constant(6.0))();
  // CCR ppO2 limits (v231, issue #2342): the diver's default setpoints and
  // the ppO2 a diluent may reach on a flush, which sets its MOD.
  RealColumn get ccrSetpointLow => real().withDefault(const Constant(0.7))();
  RealColumn get ccrSetpointHigh => real().withDefault(const Constant(1.3))();
  // The depth (m) a CCR plan switches from the low to the high setpoint (v387,
  // issue #3793), unless the plan sets its own depth or switches it off.
  RealColumn get ccrSetpointSwitchDepth =>
      real().withDefault(const Constant(10.0))();

  /// The setpoints a CCR plan's loop rises to on the ascent, each from its
  /// own depth up (v670, issue #5923): a JSON list of `{"depthM",
  /// "setpointBar"}`. Null or empty is none. A plan's own list overrides it.
  TextColumn get ccrAscentSetpointStages => text().nullable()();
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
}
