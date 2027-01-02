import 'dart:async';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:submersion/core/deco/bailout_gradient_factors.dart';
import 'package:submersion/core/deco/scr_calculator.dart';
import 'package:submersion/core/built_ins/built_in_catalog.dart';
import 'package:submersion/core/deco/schedule_policy.dart' show AirBreakPolicy;
import 'package:submersion/core/constants/card_color.dart';
import 'package:submersion/core/constants/dive_detail_layout.dart';
import 'package:submersion/core/constants/dive_detail_section_defaults.dart';
import 'package:submersion/core/constants/dive_detail_sections.dart';
import 'package:submersion/core/constants/first_day_of_week.dart';
import 'package:submersion/core/constants/equipment_detail_sections.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/core/constants/o2_cell_unit.dart';
import 'package:submersion/core/constants/site_detail_sections.dart';
import 'package:submersion/core/constants/place_name_language.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/domain/visibility/visibility_scales.dart';
import 'package:submersion/core/utils/coordinates/coordinate_format.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/core/utils/log_failure.dart';
import 'package:submersion/core/utils/unit_formatter_settings.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/dive_sites/domain/matching/site_match_sensitivity.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/app_theme_preset.dart';
import 'package:submersion/core/theme/app_theme_registry.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/constants/profile_zoom_mode.dart';
import 'package:submersion/features/dive_log/domain/entities/safety_finding.dart';
import 'package:submersion/features/dive_types/domain/favourite_dive_types.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_finding.dart';
import 'package:submersion/features/insights/domain/observations/observation_rule_id.dart';
import 'package:submersion/features/insights/domain/trend_gap_threshold.dart';
import 'package:submersion/features/equipment/domain/models/equipment_default_view.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain
    show TurnPressureRule;
import 'package:submersion/features/dive_log/presentation/profile_colors/profile_metric.dart';
import 'package:submersion/features/dive_log/presentation/profile_colors/profile_metric_color_overrides.dart';
import 'package:submersion/features/pre_dive/domain/checklist_recheck_pause.dart';
import 'package:submersion/features/safety/domain/services/no_fly_service.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/core/constants/gas_consumption_display.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/deco/entities/cns_calculation_method.dart';
import 'package:submersion/core/deco/entities/setpoint_stage.dart';
import 'package:submersion/core/presentation/startup_brightness.dart';
import 'package:submersion/core/presentation/startup_theme.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/notifications/data/services/notification_scheduler.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_appearance.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tissue_color_schemes.dart';
import 'package:submersion/features/settings/data/repositories/app_settings_repository.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
import 'package:submersion/features/settings/data/view_only_settings_overlay.dart';
import 'package:submersion/features/settings/domain/list_arrangements.dart';
import 'package:submersion/features/species_id/domain/entities/naming_level.dart';

/// Which cylinders the simulated (ideal) ascent may breathe.
enum AscentGasSet {
  /// Every cylinder recorded on the dive (default).
  allCarried,

  /// Only deco/stage/bailout cylinders plus the current back gas.
  decoStageOnly,
}

/// Unit system preset
enum UnitPreset {
  metric('Metric'),
  imperial('Imperial'),
  custom('Custom');

  final String displayName;
  const UnitPreset(this.displayName);
}

/// Keys for SharedPreferences
class SettingsKeys {
  // Apple Health (issue #637), device-local: the diver each switch is bound
  // to, and the last automatic import.
  static const String healthAutoImportDiver = 'health_auto_import_diver';
  static const String healthMetricsDiver = 'health_metrics_diver';
  static const String healthImportWatermark = 'health_import_watermark_ms';
  static const String healthReviewAnnounced = 'health_review_announced';
  // Save dives to Apple Health (issue #2931), device-local: the diver the
  // switch is bound to, and the first day it saves, as wall-clock-UTC millis.
  static const String healthExportDiver = 'health_export_diver';
  static const String healthExportSince = 'health_export_since_ms';
  // Which dives this device saved to Apple Health (issue #2931): a JSON map
  // of dive id to workout and sync version.
  static const String healthExportRecords = 'health_export_records';
  // Device-local: remind about drafts left waiting for a download.
  static const String draftDownloadReminder = 'draft_download_reminder';
  // Firmware update checks (issue #5104), device-local: whether this device
  // reads the public firmware catalogue, whether it notifies, and which
  // item and version pairs it has already notified (`<itemId>|<version>`).
  static const String firmwareChecksEnabled = 'firmware_checks_enabled';
  static const String firmwareNotificationsEnabled =
      'firmware_notifications_enabled';
  static const String firmwareNotifiedPairs = 'firmware_notified_pairs';
  static const String depthUnit = 'depth_unit';
  static const String temperatureUnit = 'temperature_unit';
  static const String pressureUnit = 'pressure_unit';
  static const String volumeUnit = 'volume_unit';
  static const String weightUnit = 'weight_unit';
  static const String defaultCurrency = 'default_currency';
  static const String unitPreset = 'unit_preset';
  static const String themeMode = 'theme_mode';
  static const String displayZoom = 'display_zoom';

  // Whether this device downloads newer equipment catalogue releases
  // (issue #5118). Device-local; default on.
  static const String equipmentCatalogueUpdates = 'equipment_catalogue_updates';

  /// Device-local: whether media grids draw a provenance badge on every
  /// thumbnail. Health badges are not covered by it.
  static const String mediaProvenanceBadges = 'media_provenance_badges';

  /// Device-local: whether library thumbnails draw the people, species and
  /// time-in-dive markers (issue #4218).
  static const String mediaTagBadges = 'media_tag_badges';

  /// Device-local: whether a photo is analysed for marine life when it is
  /// opened in the viewer (issue #4668).
  static const String identifyFishOnOpen = 'species_id_identify_on_open';

  /// Device-local: whether matches the app is confident of are tagged with
  /// no tap, marked unconfirmed (issue #4727). Off by default.
  static const String speciesIdAutoApply = 'species_id_auto_apply';

  /// Device-local: whether the diver dismissed the offer to download the
  /// identification model (issue #4773). Off by default.
  static const String speciesIdDownloadPromptDismissed =
      'species_id_download_prompt_dismissed';

  /// Device-local: when this device last read the published model pack's
  /// manifest in the background, in milliseconds since the epoch (issue
  /// #5448). Read at most once a day.
  static const String speciesPackLastCheck = 'species_pack_last_check';

  /// Device-local: when such a tag logs its dive's sighting, by
  /// `SightingTiming` name (issue #4727).
  static const String speciesIdSightingTiming = 'species_id_sighting_timing';

  /// How sure the app must be before it names a fish, a naming level's id
  /// (issue #4721). Per-diver (synced) since v456 (issue #5844): this pref is
  /// the store while no diver exists, and the value a diver row that has
  /// never held one adopts.
  static const String marineLifeNamingLevel = 'species_id_naming_level';

  /// Device-local: the most animals one photo or video frame yields, in
  /// place of the model's own (issue #5179). Unset reads as the model's.
  static const String speciesIdBoxLimit = 'species_id_box_limit';

  /// Device-local: when a video from Immich or a Synology shared album opens
  /// at its original, by `PlayOriginals` name (issue #6158). Unset is never.
  static const String playOriginals = 'play_originals';

  /// Device-local: whether Analyse reads such a video's original (issue
  /// #6158). Unset reads the smaller copy.
  static const String scanVideosAtOriginal = 'scan_videos_at_original';

  /// What the viewer draws over photos and videos for the animals found
  /// (issue #4825): names, allLife or off. Unset reads as names.
  static const String marineLifeLabelMode = 'species_id_label_mode';

  /// Device-local: whether the fullscreen viewers fill the window or take
  /// the desktop window into OS fullscreen.
  static const String viewerFullscreenMode = 'viewer_fullscreen_mode';

  // Which built-in catalogue layers the Sites map draws, device-local. A
  // missing key means the default, so only a diver's own change is stored.
  static const String builtInDiveSitesOnMap = 'built_in_dive_sites_on_map';
  static const String builtInRegistersOnMap = 'built_in_registers_on_map';

  static const String defaultDiveType = 'default_dive_type';
  static const String defaultTankVolume = 'default_tank_volume';
  static const String defaultStartPressure = 'default_start_pressure';
  static const String defaultTankPreset = 'default_tank_preset';
  static const String applyDefaultTankToImports =
      'apply_default_tank_to_imports';

  /// Device-local: whether this device passively scans for known dive
  /// computers while the Transfer tab's Dive Computers section is visible,
  /// auto-connecting and downloading when one is reachable (issue #3361).
  static const String autoConnectKnownComputers =
      'auto_connect_known_computers';

  // Decompression & Safety settings
  static const String gfLow = 'gf_low';
  static const String gfHigh = 'gf_high';
  static const String ppO2MaxWorking = 'ppo2_max_working';
  static const String ppO2MaxDeco = 'ppo2_max_deco';
  static const String ppO2DecoBandsEnabled = 'ppo2_deco_bands_enabled';
  static const String ppO2DecoBand1 = 'ppo2_deco_band1';
  static const String ppO2DecoBand2 = 'ppo2_deco_band2';
  static const String ppO2DecoBand3 = 'ppo2_deco_band3';
  static const String maxO2DepthEnabled = 'max_o2_depth_enabled';
  static const String maxO2DepthMeters = 'max_o2_depth_meters';
  static const String cnsWarningThreshold = 'cns_warning_threshold';
  static const String ascentRateWarning = 'ascent_rate_warning';
  static const String ascentRateCritical = 'ascent_rate_critical';
  static const String showCeilingOnProfile = 'show_ceiling_on_profile';
  static const String showDecoStopsOnProfile = 'show_deco_stops_on_profile';
  static const String defaultDecoStopSource = 'default_deco_stop_source';
  static const String showAscentRateColors = 'show_ascent_rate_colors';
  static const String showNdlOnProfile = 'show_ndl_on_profile';
  static const String lastStopDepth = 'last_stop_depth';
  static const String decoStopIncrement = 'deco_stop_increment';
  // pSCR ratio and profile "metrics follow viewport" (below): since v262
  // per-diver and synced (issue #2948). The prefs are only the store while
  // no diver exists, and the value a diver row with none adopts.
  static const String pscrRatio = 'pscr_ratio';

  static const String hiddenHomeChips = 'hidden_home_chips';

  // The retired Home card layout's hidden set, read once as the starting
  // point of the panel layout below and never written.
  static const String hiddenHomeCards = 'hidden_home_cards';

  // The Home panel layout (issue #4824), device-local like the keys above.
  // New keys rather than reuse of the card keys: the cards' values are left
  // as they were, read once as the upgrade's starting point.
  static const String homePanelOrder = 'home_panel_order';
  static const String hiddenHomePanels = 'hidden_home_panels';
  static const String hiddenHomeKeyNumbers = 'hidden_home_key_numbers';
  static const String homeQuickActionsPlaced = 'home_quick_actions_placed';

  // Whether profile-chart metric overlays follow the visible depth window
  // when zoomed. Per-diver since v262; see [pscrRatio].
  static const String profileMetricsFollowViewport =
      'profile_metrics_follow_viewport';

  // Whether the profile chart zooms time alone (issue #5069). Per-diver
  // since v389, stored and adopted like [profileMetricsFollowViewport].
  static const String profileZoomTimeOnly = 'profile_zoom_time_only';

  // Which unit the O2 cell traces are drawn in when a dive carries both
  // (device-local, a viewing preference stored directly in
  // SharedPreferences rather than per-diver in the DB).
  static const String o2CellUnit = 'o2_cell_unit';

  // Whether the isobaric counterdiffusion overlay shows every range or only
  // the flagged ones (device-local viewing preference, issue #4530).
  static const String counterdiffusionShowAll = 'counterdiffusion_show_all';
  // Whether the app gives haptic feedback (device-local, issue #5715).
  static const String hapticFeedbackEnabled = 'haptic_feedback_enabled';

  // Perdix-style media overlay preferences (device-local, stored directly in
  // SharedPreferences rather than per-diver in the DB).
  static const String perdixOverlayEnabled = 'perdix_overlay_enabled';
  static const String perdixOverlayX = 'perdix_overlay_x';
  static const String perdixOverlayY = 'perdix_overlay_y';

  // The Export with overlays sheet's choices (issue #5143), device-local
  // like the Perdix keys. The face position is its own: the viewer's seeds
  // it the first time only.
  static const String overlayExportFace = 'overlay_export_face';
  static const String overlayExportProfile = 'overlay_export_profile';
  static const String overlayExportSpecies = 'overlay_export_species';
  static const String overlayExportDivers = 'overlay_export_divers';
  static const String overlayExportSize = 'overlay_export_size';
  static const String overlayExportResolution = 'overlay_export_resolution';
  static const String overlayExportFaceX = 'overlay_export_face_x';
  static const String overlayExportFaceY = 'overlay_export_face_y';
  static const String overlayExportProfileX = 'overlay_export_profile_x';
  static const String overlayExportProfileY = 'overlay_export_profile_y';

  // Seascape terrain appearance as one JSON blob. Since v151 the diver's
  // settings row is the source of truth (so it syncs); this pref is only
  // the fallback store while no diver exists, adopted once into a row
  // that has never held a value and then removed.
  static const String seascapeAppearance = 'seascape_appearance';
}

/// App settings state
/// The salt scale is what the others fall back to, so it has no "Same as
/// salt" (issue #5212).
void _checkVisibilityScalePreset(
  WaterType waterType,
  VisibilityScalePreset? preset,
) {
  if (waterType == WaterType.salt && preset == null) {
    throw ArgumentError.value(
      preset,
      'preset',
      'the salt scale has no "Same as salt"',
    );
  }
}

class AppSettings implements UnitFormatterSettings {
  @override
  final DepthUnit depthUnit;
  @override
  final TemperatureUnit temperatureUnit;
  @override
  final PressureUnit pressureUnit;
  @override
  final VolumeUnit volumeUnit;
  @override
  final WeightUnit weightUnit;
  @override
  final AltitudeUnit altitudeUnit;

  /// Unit for geographic distances (site distances, track length, tide
  /// station distance, chamber distance, geofence radius). Issue #2030.
  @override
  final DistanceUnit distanceUnit;

  /// Which gas-consumption lanes the single-value surfaces show: SAC
  /// (tank-pressure rate), RMV (surface volume rate), or both. Replaces the
  /// SAC unit toggle; each lane now has a fixed unit family.
  @override
  final GasConsumptionDisplay gasConsumptionDisplay;

  /// Equation of state used everywhere the app converts cylinder pressure to
  /// gas volume: logged SAC, gas statistics, the planner, and the gas
  /// calculators (issue #828).
  @override
  final GasModel gasModel;

  /// Default water type for a new dive plan. Salt unless the diver picks
  /// fresh or a custom salinity in Settings > Units.
  final PlannerWaterType defaultPlannerWaterType;

  /// ISO 4217 code used as the default currency for new priced items
  /// (e.g. equipment purchase price).
  @override
  final String defaultCurrency;

  /// The currencies listed first in every currency picker, in the diver's
  /// order (issue #4997). The full ISO 4217 catalog follows them.
  final List<String> preferredCurrencyCodes;

  /// Per-diver calibration deciding which measured visibility distances read
  /// as excellent/good/moderate/poor.
  ///
  /// Presentational only: dives store the measured distance, so changing this
  /// re-labels the logbook without altering a single dive.
  final VisibilityScalePreset visibilityScalePreset;

  /// Custom calibration thresholds in meters, used only when
  /// [visibilityScalePreset] is [VisibilityScalePreset.custom].
  final double? visibilityScaleExcellentM;
  final double? visibilityScaleGoodM;
  final double? visibilityScaleModerateM;

  /// The fresh water visibility scale (v424, issue #5212). Null is "Same as
  /// salt": fresh dives read on the salt scale above.
  final VisibilityScalePreset? visibilityScaleFreshPreset;

  /// Custom fresh water thresholds in meters, used only when
  /// [visibilityScaleFreshPreset] is [VisibilityScalePreset.custom]; kept
  /// while another preset is active so Custom restores them.
  final double? visibilityScaleFreshExcellentM;
  final double? visibilityScaleFreshGoodM;
  final double? visibilityScaleFreshModerateM;

  /// The brackish water visibility scale (v424, issue #5212). Null is "Same
  /// as salt".
  final VisibilityScalePreset? visibilityScaleBrackishPreset;
  final double? visibilityScaleBrackishExcellentM;
  final double? visibilityScaleBrackishGoodM;
  final double? visibilityScaleBrackishModerateM;

  /// How GPS coordinates are rendered and entered.
  ///
  /// Presentational only: coordinates are always stored as decimal degrees,
  /// so changing this re-renders every site without altering a stored value.
  @override
  final CoordinateFormat coordinateFormat;

  /// The resolved salt scale, which also labels dives of unknown water
  /// type. Private so every reader goes through [visibilityScales] and says
  /// which water it means (issue #5212).
  ///
  /// Custom values that are absent or invalid degrade to tropical rather than
  /// producing an unreachable band, so a corrupt preference falls back to the
  /// pre-v144 behaviour instead of rendering nonsense.
  VisibilityScale get _saltVisibilityScale => VisibilityScale.forPreset(
    visibilityScalePreset,
    excellentM: visibilityScaleExcellentM,
    goodM: visibilityScaleGoodM,
    moderateM: visibilityScaleModerateM,
  );

  /// These settings with [waterType]'s visibility scale set (issue #5212).
  ///
  /// A null [preset] is "Same as salt", which only fresh and brackish water
  /// have. Thresholds left null keep their stored values, so a custom scale
  /// survives a trip through a named preset.
  AppSettings withVisibilityScale({
    WaterType waterType = WaterType.salt,
    required VisibilityScalePreset? preset,
    double? excellentM,
    double? goodM,
    double? moderateM,
  }) {
    _checkVisibilityScalePreset(waterType, preset);
    return switch (waterType) {
      WaterType.salt => copyWith(
        visibilityScalePreset: preset,
        visibilityScaleExcellentM: excellentM,
        visibilityScaleGoodM: goodM,
        visibilityScaleModerateM: moderateM,
      ),
      WaterType.fresh => copyWith(
        visibilityScaleFreshPreset: preset,
        clearVisibilityScaleFreshPreset: preset == null,
        visibilityScaleFreshExcellentM: excellentM,
        visibilityScaleFreshGoodM: goodM,
        visibilityScaleFreshModerateM: moderateM,
      ),
      WaterType.brackish => copyWith(
        visibilityScaleBrackishPreset: preset,
        clearVisibilityScaleBrackishPreset: preset == null,
        visibilityScaleBrackishExcellentM: excellentM,
        visibilityScaleBrackishGoodM: goodM,
        visibilityScaleBrackishModerateM: moderateM,
      ),
    };
  }

  /// The scale for each water type (issue #5212). The salt scale also
  /// labels dives of unknown water type; fresh and brackish follow it until
  /// the diver sets their own.
  VisibilityScales get visibilityScales {
    final salt = _saltVisibilityScale;
    return VisibilityScales(
      salt: salt,
      fresh: VisibilityScales.resolveOverride(
        salt: salt,
        preset: visibilityScaleFreshPreset,
        excellentM: visibilityScaleFreshExcellentM,
        goodM: visibilityScaleFreshGoodM,
        moderateM: visibilityScaleFreshModerateM,
      ),
      brackish: VisibilityScales.resolveOverride(
        salt: salt,
        preset: visibilityScaleBrackishPreset,
        excellentM: visibilityScaleBrackishExcellentM,
        goodM: visibilityScaleBrackishGoodM,
        moderateM: visibilityScaleBrackishModerateM,
      ),
    );
  }

  @override
  final TimeFormat timeFormat;
  @override
  final DateFormatPreference dateFormat;

  /// The day a week starts on (issue #4232). [FirstDayOfWeek.auto] follows
  /// the device's region; see [firstWeekdayProvider].
  final FirstDayOfWeek firstDayOfWeek;
  final ThemeMode themeMode;
  final String themePresetId;

  /// Color accents: tint main navigation icons with each feature's color.
  final bool accentNavIcons;

  /// Color accents: show a tinted feature icon beside page titles.
  final bool accentSectionHeaders;

  /// Color accents: tint leading icons in lists and settings pages.
  final bool accentListIcons;
  @override
  final String locale;

  /// ISO 639-1 code for reverse-geocoded place names (issue #1187). Synced
  /// with the diver so every device stores the same spelling.
  final String placeNameLanguage;
  final String defaultDiveType;
  final double defaultTankVolume;

  /// Bar, as a decimal so a value entered in psi keeps its value (#3091).
  @override
  final double defaultStartPressure;
  final String? defaultTankPreset;
  final bool applyDefaultTankToImports;

  /// Whether choosing a cylinder size in the tank editor fills in the
  /// regulator last used with it (issue #5569). Off leaves the field for the
  /// diver to fill in.
  final bool suggestRegulatorFromLastDive;

  /// Built-in tank preset slugs hidden from the pickers (issue #2305). The
  /// Tank Presets page still lists them, import matching still uses them.
  final Set<String> hiddenTankPresetIds;

  /// Built-in catalog entries hidden from the pickers (issue #401), as
  /// catalog key to ids. Keyed by string rather than [BuiltInCatalog] so a
  /// key a newer version synced in survives a save. Read one catalog through
  /// [hiddenBuiltIns].
  final Map<String, Set<String>> hiddenBuiltInIds;

  // Decompression & Safety settings
  /// Gradient Factor Low (0-100, typically 30)
  final int gfLow;

  /// Gradient Factor High (0-100, typically 70)
  @override
  final int gfHigh;

  /// Maximum ppO2 for working/bottom gas (typically 1.4 bar)
  @override
  final double ppO2MaxWorking;

  /// Maximum ppO2 for deco gas (typically 1.6 bar)
  @override
  final double ppO2MaxDeco;

  /// Per-O2-band deco ppO2 limits (issue #3580), Dive Planner only: an
  /// optional, finer-grained alternative to [ppO2MaxDeco]. Off by default.
  @override
  final bool ppO2DecoBandsEnabled;

  /// Deco ppO2 ceiling for a gas up to 28% O2.
  @override
  final double ppO2DecoBand1;

  /// Deco ppO2 ceiling for a gas from 28% up to 45% O2.
  @override
  final double ppO2DecoBand2;

  /// Deco ppO2 ceiling for a gas above 45% O2.
  @override
  final double ppO2DecoBand3;

  /// Explicit MOD for 100% O2 (issue #3580), Dive Planner only: bypasses
  /// the ppO2 formula for a pure-O2 deco gas when on. Off by default.
  @override
  final bool maxO2DepthEnabled;

  /// MOD in meters for pure O2 when [maxO2DepthEnabled] is on.
  @override
  final double maxO2DepthMeters;

  /// CCR default low setpoint in bar (issue #2342).
  final double ccrSetpointLow;

  /// CCR default high setpoint in bar, the one held at depth.
  final double ccrSetpointHigh;

  /// Depth in meters at which a CCR plan switches from the low to the high
  /// setpoint, unless the plan sets its own or turns the switch off (issue
  /// #3793).
  final double ccrSetpointSwitchDepth;

  /// The setpoints a CCR plan's loop rises to on the ascent, each from its
  /// own depth up, deepest first, unless the plan sets its own (issue
  /// #5923). Empty = none.
  final List<SetpointStage> ccrAscentSetpointStages;

  /// ppO2 a CCR diluent may reach on a flush, which sets its MOD.
  @override
  final double ccrDiluentModPpO2;

  /// CNS% warning threshold (typically 80%)
  final int cnsWarningThreshold;

  /// Ascent rate warning threshold in m/min (typically 9)
  final double ascentRateWarning;

  /// Ascent rate critical threshold in m/min (typically 12)
  final double ascentRateCritical;

  /// Show ceiling curve on dive profile
  final bool showCeilingOnProfile;

  /// Show deco stop band on dive profile
  final bool showDecoStopsOnProfile;

  /// Master toggle for the post-dive safety review
  final bool safetyReviewEnabled;

  /// SafetyRuleId.dbValue strings whose findings are hidden in the UI
  final Set<String> safetyReviewDisabledRules;

  /// Flying-after-diving conservatism preset
  final NoFlyPreset noFlyPreset;

  /// Exposure thresholds for service clocks (v202), stored metric.
  final double coldWaterThresholdC;
  final double deepDiveThresholdM;
  final double highO2ThresholdPercent;

  /// Master toggle for condition findings (v206). Off: stored findings are
  /// still shown, nothing new is computed.
  final bool conditionEngineEnabled;

  /// ConditionRuleId.dbValue strings whose findings are hidden in the UI.
  /// Display-time only: the engine always runs every rule.
  final Set<String> conditionDisabledRules;

  /// Insights observation rules the diver muted (#2381), as
  /// ObservationRuleId.dbValue strings. Unknown ids (a newer build's rules)
  /// are kept so a save never drops them.
  final Set<String> insightsMutedObservationRules;

  /// Stretches with no dives longer than this collapse into a break on the
  /// trend charts (issue #3251).
  final TrendGapThreshold trendGapThreshold;

  /// How long a strict-order checklist run may sit before the diver is asked
  /// to confirm the last ticked step (issue #6075).
  final ChecklistRecheckPause checklistRecheckPause;

  /// The statuses the Equipment list shows with no filter set (issue
  /// #2628). Never empty.
  final Set<EquipmentStatus> equipmentDefaultStatuses;

  /// The profile-chart metric colours this diver chose (issue #3012).
  final ProfileMetricColorOverrides profileMetricColors;

  /// How the diver left each list (issue #3748); see [ListArrangements].
  final ListArrangements listArrangements;

  /// Bundled chamber ids hidden from the emergency card
  final Set<String> hiddenChamberIds;

  /// Manual emergency-card region override (ISO country code)
  final String? emergencyRegion;

  /// Show color-coded ascent rate on dive profile
  final bool showAscentRateColors;

  /// Show NDL values on dive profile
  final bool showNdlOnProfile;

  /// Last deco stop depth in meters (typically 3 or 6)
  final double lastStopDepth;

  /// Deco stop increment in meters (typically 3)
  final double decoStopIncrement;

  /// Passive-SCR ratio (Subsurface `pscr_ratio`, default 100). A per-diver
  /// planning preference (synced since v262) describing the diver's pSCR
  /// unit; larger values add more fresh gas and shrink the inspired-O2 drop.
  final double pscrRatio;

  /// Which carried gases feed the ideal (best-gas) ascent projection.
  final AscentGasSet ascentGasSet;

  /// Whether O2 is considered narcotic (true = more conservative)
  @override
  final bool o2Narcotic;

  /// END limit in meters for MND calculations (typically 30)
  @override
  final double endLimit;

  /// Whether the ICD calculator warns on isobaric counterdiffusion risk.
  final bool icdWarningsEnabled;

  /// Default data source for NDL metric (computer or calculated)
  final MetricDataSource defaultNdlSource;

  /// Default data source for deco stop band (computer or calculated)
  final MetricDataSource defaultDecoStopSource;

  /// Default data source for TTS metric (computer or calculated)
  final MetricDataSource defaultTtsSource;

  /// Default data source for CNS metric (computer or calculated)
  final MetricDataSource defaultCnsSource;

  /// Default data source for GTR (gas time remaining): the computer's own
  /// reading or the app's calculation.
  final MetricDataSource defaultGtrSource;

  /// Tank pressure (bar) the calculated GTR counts down to, i.e. what the
  /// diver wants left on surfacing. Mirrors the reserve setting on an
  /// air-integrated computer.
  final double gtrReservePressure;

  /// Algorithm used for calculated CNS%; see
  /// docs/design/specs/2026-07-16-cns-calculation-method-setting-design.md
  final CnsCalculationMethod cnsCalculationMethod;

  // Appearance settings
  /// Which attribute to use for card background coloring
  final CardColorAttribute cardColorAttribute;

  /// Which layout to use for the dive list
  final ListViewMode diveListViewMode;

  /// Fold consecutive same-trip dives under a trip header in the dive list
  /// (issue #1193). Applies to the card view modes only; the table ignores it.
  final bool groupTripsInDiveList;

  /// Pre-populate every new import session with a "{source} Import {date}"
  /// tag (issue #998). Read by the import wizard when it enters the review
  /// step, for every source alike (dive computer, file-based, cloud). This
  /// only seeds the starting state -- the review step's Import Options sheet
  /// lets the diver override it for that one import without changing this
  /// default.
  final bool autoTagImports;

  /// Whether a dive computer download defaults to the profile that owns the
  /// computer when that is not the active profile (issue #2050). Off starts
  /// the review step's profile picker on the active profile instead; the
  /// computer is recognised either way.
  final bool downloadsFollowComputerOwner;

  /// Whether a rebreather download or re-parse leaves out an open-circuit gas
  /// that no transmitter read and the diver never breathed (issue #3668). Off
  /// keeps every gas the computer reports.
  final bool omitUnusedOcGases;

  /// Which layout to use for the site list
  final ListViewMode siteListViewMode;

  /// Which layout to use for the trip list
  final ListViewMode tripListViewMode;

  /// Which layout to use for the equipment list
  final ListViewMode equipmentListViewMode;

  /// Which layout to use for the buddy list
  final ListViewMode buddyListViewMode;

  /// Which layout to use for the dive center list
  final ListViewMode diveCenterListViewMode;

  /// Certification and course list view modes (v262, issue #2948).
  final ListViewMode certificationListViewMode;
  final ListViewMode courseListViewMode;

  /// Which map tile style to use
  final MapStyle mapStyle;

  /// Whether maps with a layers menu draw OpenSeaMap seamarks (issue #5356).
  final bool mapSeamarks;

  /// Whether maps with a layers menu draw NOAA charts, US waters only
  /// (issue #5356).
  final bool mapNoaaCharts;

  /// How aggressively downloaded dives are auto-matched to sites. Its inner
  /// radius is also how far [autoAssignSiteOnDownload] reaches.
  final SiteMatchSensitivity siteMatchSensitivity;

  /// Whether a dive computer download links each new dive without a site to
  /// the nearest own site within the matching distance (issue #5967).
  final bool autoAssignSiteOnDownload;

  /// Whether that link may use the phone's position for a dive that ended
  /// in the last hours and has no dive computer GPS (issue #5967).
  final bool usePhoneLocationForSite;

  /// Whether an import reads cylinder end pressure at the moment of surfacing
  /// rather than at the end of the recording (issue #1092).
  final bool trimTankPressureAtSurfacing;

  /// Name of the selected gradient preset ('ocean', 'thermal', etc.)
  final String cardColorGradientPreset;

  /// Custom gradient start color (ARGB int), null when using preset
  final int? cardColorGradientStart;

  /// Custom gradient end color (ARGB int), null when using preset
  final int? cardColorGradientEnd;

  /// Color scheme for tissue loading heat map
  final TissueColorScheme tissueColorScheme;

  /// Visualization mode for tissue loading display
  final TissueVizMode tissueVizMode;

  /// Backward-compatible getter: true when any card coloring is active
  bool get showDepthColoredDiveCards =>
      cardColorAttribute != CardColorAttribute.none;

  /// Show dive site map as background on dive cards in the dive list
  final bool showMapBackgroundOnDiveCards;

  /// Show one of the dive's photos as background on dive cards in the dive
  /// list. Takes precedence over the map; a dive with no usable photo falls
  /// back to the map or the attribute colour.
  final bool showPhotoBackgroundOnDiveCards;

  /// Opacity (0..1) of the overlay over a dive card's photo on the dark
  /// theme (black) and the light theme (white).
  final double cardPhotoOverlayDark;
  final double cardPhotoOverlayLight;

  /// Show dive site map as background on site cards in the site list
  final bool showMapBackgroundOnSiteCards;

  /// A small flag beside site locations (issue #4426): the Sites switch
  /// since issue #5001, which gave dives, buddies and trips their own.
  final bool showCountryFlags;

  /// A flag beside each dive's site location (issue #5001).
  final bool showDiveCountryFlags;

  /// A flag badge on each buddy's photo (issue #5001).
  final bool showBuddyCountryFlags;

  /// The flags of each trip's countries (issue #5001).
  final bool showTripCountryFlags;

  /// Whether a trip with no chosen cover shows one of its own photos at the
  /// top of its page (issue #6062).
  final bool autoTripCover;

  /// A flag beside each dive center's location (issue #5333).
  final bool showDiveCenterCountryFlags;

  // Dive profile marker settings
  /// Show max depth marker on dive profile chart
  final bool showMaxDepthMarker;

  /// Show pressure threshold markers (2/3, 1/2, 1/3) on dive profile chart
  final bool showPressureThresholdMarkers;

  /// Pin a thin, scrubbable profile strip at the top of dive details once
  /// the profile card scrolls away (issue #4423).
  final bool pinProfileOnScroll;

  // Dive profile chart default visibility settings
  /// Default metric for the right Y-axis on dive profile charts
  final ProfileRightAxisMetric defaultRightAxisMetric;

  /// Default visibility for temperature on dive profile
  final bool defaultShowTemperature;

  /// Default visibility for pressure on dive profile
  final bool defaultShowPressure;

  /// Default visibility for heart rate on dive profile
  final bool defaultShowHeartRate;

  /// Default visibility for SAC rate on dive profile
  final bool defaultShowSac;

  /// Default visibility for events on dive profile
  final bool defaultShowEvents;

  /// Default visibility for ppO2 on dive profile
  final bool defaultShowPpO2;

  /// Default visibility for ppN2 on dive profile
  final bool defaultShowPpN2;

  /// Default visibility for ppHe on dive profile
  final bool defaultShowPpHe;

  /// Default visibility for gas density on dive profile
  final bool defaultShowGasDensity;

  /// Default visibility for GF% on dive profile
  final bool defaultShowGf;

  /// Default visibility for Surface GF on dive profile
  final bool defaultShowSurfaceGf;

  /// Default visibility for mean depth on dive profile
  final bool defaultShowMeanDepth;

  /// Default visibility for TTS on dive profile
  final bool defaultShowTts;

  /// Default visibility for GTR on dive profile
  final bool defaultShowGtr;

  /// Default visibility for CNS% on dive profile
  final bool defaultShowCns;

  /// Default visibility for OTU on dive profile
  final bool defaultShowOtu;

  /// Default visibility for gas switch markers on dive profile
  final bool defaultShowGasSwitchMarkers;

  /// Shade late and missed deco gas switches on the profile (#2939).
  final bool defaultShowLateGasSwitches;

  /// Default visibility for photo markers on dive profile
  final bool defaultShowPhotoMarkers;

  /// Default visibility for the gas-usage timeline strip on the dive profile
  final bool defaultShowGasTimeline;

  /// Default visibility for the per-cell O2 mV traces on the dive profile
  final bool defaultShowO2CellMv;

  /// Default visibility for the isobaric counterdiffusion overlay on the dive
  /// profile (issue #4530)
  final bool defaultShowCounterdiffusion;

  /// Default visibility for the net buoyancy line on the dive profile
  /// (issue #4593)
  final bool defaultShowBuoyancy;

  /// Default visibility of the three Avelo lines on the dive profile (issue
  /// #4664): the computer's buoyancy, gas remaining and RMV.
  final bool defaultShowAveloBuoyancy;
  final bool defaultShowAveloGasRemaining;
  final bool defaultShowComputerRmv;

  /// Default visibility of the trim line on the dive profile, the angle a
  /// computer such as the Halcyon Symbios logs (issue #5098).
  final bool defaultShowTrim;

  /// Default visibility of the deco zone line on the dive profile and the
  /// planner's graph (issue #5275).
  final bool defaultShowDecoZone;

  /// The dive types this diver starred, listed first in the dive type
  /// pickers (issue #4413). Ids that match no type are ignored.
  final Set<String> favouriteDiveTypeIds;

  /// This diver's own order of dive types, as dive type ids (issue #5418).
  /// Null means alphabetical by the name shown on screen.
  final List<String>? diveTypeOrder;

  /// This diver's own order of dive roles, as dive role ids (issue #5581).
  /// Null means the default order: built-in roles, then custom ones.
  final List<String>? diveRoleOrder;

  /// Whether synthesized ("(est.)") tank pressure lines are drawn on the dive
  /// profile at all. Off means the estimate is never built, so no legend chip,
  /// tooltip row, or chart-options entry appears for it (issue #731).
  final bool defaultShowEstimatedTankPressure;

  /// Default visibility for the separate ascent-rate magnitude line on the
  /// dive profile (distinct from [showAscentRateColors], which tints the depth
  /// line by velocity band).
  final bool defaultShowAscentRateLine;

  // Notification settings
  final bool notificationsEnabled;
  final List<int> serviceReminderDays;
  final TimeOfDay reminderTime;

  /// Days before a trip starts to nag about gear due before the trip ends.
  final int tripServiceLeadDays;

  /// Show field-level data source attribution badges on dive details
  final bool showDataSourceBadges;

  /// Draw the dive's gear on the diver figure in the dive detail equipment
  /// card (issue #2326). On by default (issue #3889).
  final bool showDiveFigure;

  /// Show the modeled buoyancy below the weights on a dive's page (issue
  /// #6320). Off leaves the weights list alone; the model itself, and the
  /// chart's Buoyancy line, are untouched.
  final bool showModeledBuoyancy;

  /// Warm up underwater photos and videos on screen from the depth each was
  /// taken at (issue #3520). Off by default; files are never changed.
  final bool autoColorCorrection;

  // Planner Setup-accordion global defaults (issue #3552). A new plan
  // resolves each of these when its own field is unset, the same way
  // ppO2MaxWorking/ppO2MaxDeco/o2Narcotic/ccrSetpointLow/ccrSetpointHigh/
  // lastStopDepth already do.
  final double plannerDescentRate;
  final double plannerAscentRate;
  final double plannerIntermediateAscentRate;
  final double plannerShallowAscentRate;
  final double plannerFinalAscentRate;
  final int plannerGasSwitchStopSeconds;
  final double plannerSacBottom;
  final double plannerSacDeco;

  /// Multiplier on [plannerSacBottom] for the stressed/bailout SAC rate -
  /// not an absolute rate, so it tracks bottom SAC instead of silently
  /// diverging from it.
  final double plannerSacStressedFactor;
  final double plannerBuddyFactor;

  /// Hypercapnia-bailout phase (issue #3743): an elevated RMV for a
  /// configurable duration at the start of an OC bailout, layered over
  /// [plannerSacStressedFactor] rather than replacing it. Gated together,
  /// matching [ppO2DecoBandsEnabled]'s shape.
  /// Whether a loop plan's open-circuit bailout is computed at gradient
  /// factors of its own (issue #5924), and the pair (0-100). Off, it uses
  /// the plan's.
  final bool plannerBailoutGfEnabled;
  final int plannerBailoutGfLow;
  final int plannerBailoutGfHigh;

  /// The pair above as the diver set it, or null while the bailout follows
  /// the normal GF. What a plan starts from: it holds the pair to its own GF
  /// low, which can be lower than the one here (issue #5924).
  ({int low, int high})? get plannerOwnBailoutGf => plannerBailoutGfEnabled
      ? (low: plannerBailoutGfLow, high: plannerBailoutGfHigh)
      : null;

  /// [plannerOwnBailoutGf] as the bailout of a plan at these settings uses
  /// it, never below the normal GF low (issue #5924).
  ({int low, int high})? get plannerBailoutGf => switch (plannerOwnBailoutGf) {
    final own? => heldBailoutGf(low: own.low, high: own.high, normalLow: gfLow),
    null => null,
  };

  final bool plannerHypercapniaEnabled;
  final double plannerHypercapniaFactor;
  final int plannerHypercapniaMinutes;
  final int plannerProblemSolvingMinutes;
  final double plannerBestMixEndMeters;
  final double plannerDeviationDepthDelta;
  final int plannerDeviationTimeMinutes;
  final double plannerBatteryReserveFraction;
  final double plannerWalkSpeedMps;

  /// The planner's semi-closed loop defaults, surface L/min (issue #4660):
  /// the CMF supply injection rate and the diver's VO2 on that loop, and the
  /// diver's VO2 on a passive (pSCR) loop. A plan's own value wins.
  final double plannerScrInjectionRate;
  final double plannerScrVo2;
  final double plannerPscrVo2;

  /// Turn-pressure/air-break global defaults (issue #3552, follow-up to
  /// v304-306). Nullable, unlike the fields above: null = no rule/no
  /// breaks, matching today's behaviour for a diver who has not opted in.
  final domain.TurnPressureRule? plannerTurnPressureRule;
  final double? plannerTurnPressureFraction;
  final int? plannerAirBreakO2Seconds;
  final int? plannerAirBreakBreakSeconds;

  /// The diver's tank reserve-pressure default (issue #3552, follow-up to
  /// v304-307) - previously hardcoded to the pressure unit's convention (50
  /// bar / 500 psi) with no Settings override at all.
  final double plannerReservePressure;
  final double plannerBailoutResidualPressure;
  final double? plannerBailoutDemandMarginPercent;

  /// Show profile panel in table view by default
  final bool showProfilePanelInTableView;

  // Per-section details pane visibility in table view
  final bool showDetailsPaneDives;
  final bool showDetailsPaneSites;
  final bool showDetailsPaneBuddies;
  final bool showDetailsPaneTrips;
  final bool showDetailsPaneEquipment;
  final bool showDetailsPaneDiveCenters;
  final bool showDetailsPaneCertifications;
  final bool showDetailsPaneCourses;

  /// Ordered list of dive detail section visibility preferences
  final List<DiveDetailSectionConfig> diveDetailSections;

  /// Whether the diver arranged [diveDetailSections] themselves (issue
  /// #5940). Read from the saved flag, or worked out from an order that is
  /// none of the shipped defaults; while false the page follows the current
  /// default order. See `resolveDiveDetailOrder`.
  final bool diveDetailOrderCustomised;

  /// How the dive detail page arranges the sections it shows.
  final DiveDetailLayout diveDetailLayout;

  /// Ordered list of Site Details card visibility and fold preferences.
  final List<SiteDetailSectionConfig> siteDetailSections;

  /// How the Site Details page arranges the cards it shows.
  final DiveDetailLayout siteDetailLayout;

  /// Ordered list of the gear item page's card visibility (issue #4975).
  final List<EquipmentDetailSectionConfig> equipmentDetailSections;

  /// Home dashboard gauge-strip chip types the user has hidden.
  /// Ids are [HomeChipType.name] values; empty means all chips shown.
  /// Device-local, not per-diver.
  final Set<String> hiddenHomeChips;

  /// Cards switched off on the retired card Home. Read-only: the first run
  /// of the panel Home keeps hidden any panel that shares a card's name.
  final Set<String> hiddenHomeCards;

  /// Home panel display order (HomePanelType.name values), or null when the
  /// diver has never set a layout. Device-local, not per-diver.
  final List<String>? homePanelOrder;

  /// Home panels switched off (HomePanelType.name values), or null when
  /// never set. Device-local, not per-diver.
  final Set<String>? hiddenHomePanels;

  /// Key number tiles switched off (HomeKeyNumber.name values), or null for
  /// the default set. Device-local, not per-diver.
  final Set<String>? hiddenHomeKeyNumbers;

  /// Whether a saved Home layout already reflects Quick Actions being
  /// Home's way to its actions (the + menu is gone). Until then Home shows
  /// the card at the top right of a saved layout; saving any layout sets it,
  /// so a diver who hides the card keeps it hidden. Device-local.
  final bool homeQuickActionsPlaced;

  /// Whether the dive profile chart's secondary-axis metric overlays (NDL,
  /// ppO2, GF, ...) follow the visible depth window when zoomed instead of
  /// magnifying with the depth axis and scrolling out of view. Per-diver
  /// (synced) since v262. See MetricBand.
  final bool profileMetricsFollowViewport;

  /// Whether zooming the dive profile chart scales the time axis alone,
  /// keeping the whole depth range (issue #5069). Wins over
  /// [profileMetricsFollowViewport], which it pairs with as one Zoom choice.
  /// Per-diver (synced) since v389.
  final bool profileZoomTimeOnly;

  /// How readily marine life identification suggests a species: a
  /// `NamingLevel` id, or null while the diver has never chosen one, which
  /// reads as the default level. Per-diver (synced) since v456 (issue
  /// #5844): as a per-device pref it let two synced devices name, and count
  /// to review, different species.
  final String? marineLifeNamingLevel;

  /// The Zoom choice the two flags above stand for.
  ProfileZoomMode get profileZoomMode => ProfileZoomMode.fromFlags(
    timeOnly: profileZoomTimeOnly,
    followViewport: profileMetricsFollowViewport,
  );

  /// Unit for the per-cell O2 traces on dives that log both a calibrated ppO2
  /// and the raw cell output. The two are the same measurement one calibration
  /// constant apart, so only one is drawn.
  final O2CellUnit o2CellUnit;

  /// Whether the isobaric counterdiffusion overlay draws every range rather
  /// than only the flagged ones. Device-local (issue #4530).
  final bool counterdiffusionShowAll;

  /// Whether the app gives haptic feedback on iOS and Android. Device-local:
  /// it is about the phone in hand, not the diver (issue #5715).
  final bool hapticFeedbackEnabled;

  /// Perdix-style media overlay: shown over photos/videos when enabled.
  /// Device-local, not per-diver.
  final bool perdixOverlayEnabled;

  /// Perdix overlay position as fractions (0..1) of the movable range;
  /// null means the default corner. See DraggablePerdixOverlay.
  final double? perdixOverlayX;
  final double? perdixOverlayY;

  /// Seascape terrain appearance (issue #1065 knobs). Device-local, not
  /// per-diver.
  final SeascapeAppearance seascapeAppearance;

  /// Per-site manual override of the site terrain's vertical exaggeration
  /// (issue #2141 follow-up), keyed by dive site id. A site with no entry
  /// uses the automatically computed value. Per-diver, so it syncs.
  final Map<String, double> seascapeVerticalExaggerationOverrides;

  /// Whether this diver has confirmed the planning safety disclaimer (issue
  /// #3120): a one-time, non-dismissible acknowledgement that the Planning
  /// and Gas Calculators tools are for planning only and do not replace dive
  /// training or a dive computer. Per-diver, so it syncs; a new diver on the
  /// same account must confirm it again.
  final bool hasAcceptedPlanningDisclaimer;

  const AppSettings({
    this.depthUnit = DepthUnit.meters,
    this.temperatureUnit = TemperatureUnit.celsius,
    this.pressureUnit = PressureUnit.bar,
    this.volumeUnit = VolumeUnit.liters,
    this.weightUnit = WeightUnit.kilograms,
    this.altitudeUnit = AltitudeUnit.meters,
    this.distanceUnit = DistanceUnit.kilometers,
    this.gasConsumptionDisplay = GasConsumptionDisplay.both,
    this.gasModel = GasModel.real,
    this.defaultPlannerWaterType = PlannerWaterType.salt,
    this.defaultCurrency = 'USD',
    this.preferredCurrencyCodes = kDefaultPreferredCurrencyCodes,
    this.visibilityScalePreset = VisibilityScalePreset.tropical,
    this.visibilityScaleExcellentM,
    this.visibilityScaleGoodM,
    this.visibilityScaleModerateM,
    this.visibilityScaleFreshPreset,
    this.visibilityScaleFreshExcellentM,
    this.visibilityScaleFreshGoodM,
    this.visibilityScaleFreshModerateM,
    this.visibilityScaleBrackishPreset,
    this.visibilityScaleBrackishExcellentM,
    this.visibilityScaleBrackishGoodM,
    this.visibilityScaleBrackishModerateM,
    this.coordinateFormat = CoordinateFormat.decimalDegrees,
    this.timeFormat = TimeFormat.twelveHour,
    this.dateFormat = DateFormatPreference.mmmDYYYY,
    this.firstDayOfWeek = FirstDayOfWeek.auto,
    this.themeMode = ThemeMode.system,
    this.themePresetId = 'submersion',
    this.accentNavIcons = false,
    this.accentSectionHeaders = false,
    this.accentListIcons = false,
    this.locale = 'system',
    this.placeNameLanguage = PlaceNameLanguage.defaultCode,
    this.defaultDiveType = 'recreational',
    this.defaultTankVolume = 12.0,
    this.defaultStartPressure = 200.0,
    this.defaultTankPreset = 'al80',
    this.applyDefaultTankToImports = false,
    this.suggestRegulatorFromLastDive = true,
    this.hiddenTankPresetIds = const {},
    this.hiddenBuiltInIds = const {},
    // Decompression defaults
    this.gfLow = 50,
    this.gfHigh = 85,
    this.ppO2MaxWorking = 1.4,
    this.ppO2MaxDeco = 1.6,
    this.ppO2DecoBandsEnabled = false,
    this.ppO2DecoBand1 = 1.6,
    this.ppO2DecoBand2 = 1.6,
    this.ppO2DecoBand3 = 1.6,
    this.maxO2DepthEnabled = false,
    this.maxO2DepthMeters = 6.0,
    this.ccrSetpointLow = 0.7,
    this.ccrSetpointHigh = 1.3,
    this.ccrSetpointSwitchDepth = 10.0,
    this.ccrAscentSetpointStages = const [],
    this.ccrDiluentModPpO2 = 1.6,
    this.cnsWarningThreshold = 80,
    this.ascentRateWarning = 9.0,
    this.ascentRateCritical = 12.0,
    this.showCeilingOnProfile = true,
    this.showDecoStopsOnProfile = true,
    this.safetyReviewEnabled = true,
    this.safetyReviewDisabledRules = const {},
    this.noFlyPreset = NoFlyPreset.standard,
    this.coldWaterThresholdC = 10.0,
    this.deepDiveThresholdM = 30.0,
    this.highO2ThresholdPercent = 40.0,
    this.conditionEngineEnabled = true,
    this.conditionDisabledRules = const {},
    this.insightsMutedObservationRules = const {},
    this.trendGapThreshold = TrendGapThreshold.year1,
    this.checklistRecheckPause = ChecklistRecheckPause.defaultValue,
    this.equipmentDefaultStatuses = factoryDefaultEquipmentStatuses,
    this.profileMetricColors = ProfileMetricColorOverrides.none,
    this.listArrangements = ListArrangements.none,
    this.hiddenChamberIds = const {},
    this.emergencyRegion,
    this.showAscentRateColors = false,
    this.showNdlOnProfile = true,
    this.lastStopDepth = 3.0,
    this.decoStopIncrement = 3.0,
    this.pscrRatio = 100.0,
    this.ascentGasSet = AscentGasSet.allCarried,
    this.o2Narcotic = true,
    this.endLimit = 30.0,
    this.icdWarningsEnabled = true,
    this.defaultNdlSource = MetricDataSource.computer,
    this.defaultDecoStopSource = MetricDataSource.computer,
    this.defaultTtsSource = MetricDataSource.computer,
    this.defaultCnsSource = MetricDataSource.computer,
    this.defaultGtrSource = MetricDataSource.computer,
    // Same default as the planner's reserve and defaultGtrReserveBar.
    this.gtrReservePressure = 50.0,
    this.cnsCalculationMethod = CnsCalculationMethod.shearwater,
    // Appearance defaults
    this.cardColorAttribute = CardColorAttribute.none,
    this.diveListViewMode = ListViewMode.detailed,
    this.groupTripsInDiveList = false,
    this.autoTagImports = true,
    this.downloadsFollowComputerOwner = true,
    this.omitUnusedOcGases = false,
    this.siteListViewMode = ListViewMode.detailed,
    this.tripListViewMode = ListViewMode.detailed,
    this.equipmentListViewMode = ListViewMode.detailed,
    this.buddyListViewMode = ListViewMode.detailed,
    this.diveCenterListViewMode = ListViewMode.detailed,
    this.certificationListViewMode = ListViewMode.detailed,
    this.courseListViewMode = ListViewMode.detailed,
    this.mapStyle = MapStyle.openStreetMap,
    this.mapSeamarks = false,
    this.mapNoaaCharts = false,
    // Strict since issue #5967: its inner radius is how far the automatic
    // site link reaches. A stored value is kept as it is.
    this.siteMatchSensitivity = SiteMatchSensitivity.strict,
    this.autoAssignSiteOnDownload = true,
    this.usePhoneLocationForSite = true,
    this.trimTankPressureAtSurfacing = true,
    this.cardColorGradientPreset = 'ocean',
    this.cardColorGradientStart,
    this.cardColorGradientEnd,
    this.tissueColorScheme = TissueColorScheme.classic,
    this.tissueVizMode = TissueVizMode.heatMap,
    this.showMapBackgroundOnDiveCards = false,
    this.showPhotoBackgroundOnDiveCards = false,
    this.cardPhotoOverlayDark = 0.6,
    this.cardPhotoOverlayLight = 0.6,
    this.showMapBackgroundOnSiteCards = false,
    this.showCountryFlags = true,
    this.showDiveCountryFlags = true,
    this.showBuddyCountryFlags = true,
    this.showTripCountryFlags = true,
    this.autoTripCover = true,
    this.showDiveCenterCountryFlags = true,
    // Dive profile marker defaults
    this.showMaxDepthMarker = true,
    this.showPressureThresholdMarkers = false,
    this.pinProfileOnScroll = true,
    // Dive profile chart defaults
    this.defaultRightAxisMetric = ProfileRightAxisMetric.temperature,
    this.defaultShowTemperature = true,
    this.defaultShowPressure = true,
    this.defaultShowHeartRate = false,
    this.defaultShowSac = false,
    this.defaultShowEvents = true,
    this.defaultShowPpO2 = false,
    this.defaultShowPpN2 = false,
    this.defaultShowPpHe = false,
    this.defaultShowGasDensity = false,
    this.defaultShowGf = false,
    this.defaultShowSurfaceGf = false,
    this.defaultShowMeanDepth = false,
    this.defaultShowTts = false,
    this.defaultShowGtr = false,
    this.defaultShowCns = false,
    this.defaultShowOtu = false,
    this.defaultShowGasSwitchMarkers = true,
    this.defaultShowLateGasSwitches = true,
    this.defaultShowPhotoMarkers = true,
    this.defaultShowGasTimeline = false,
    this.defaultShowO2CellMv = false,
    this.defaultShowCounterdiffusion = false,
    this.defaultShowBuoyancy = false,
    this.defaultShowAveloBuoyancy = false,
    this.defaultShowAveloGasRemaining = false,
    this.defaultShowComputerRmv = false,
    this.defaultShowTrim = false,
    this.defaultShowDecoZone = false,
    this.favouriteDiveTypeIds = const {},
    this.diveTypeOrder,
    this.diveRoleOrder,
    this.defaultShowEstimatedTankPressure = true,
    this.defaultShowAscentRateLine = false,
    // Notification defaults
    this.notificationsEnabled = true,
    this.serviceReminderDays = const [7, 14, 30],
    this.tripServiceLeadDays = 14,
    this.reminderTime = const TimeOfDay(hour: 9, minute: 0),
    this.showDataSourceBadges = true,
    this.showDiveFigure = true,
    this.showModeledBuoyancy = true,
    this.autoColorCorrection = false,
    this.plannerDescentRate = 18.0,
    this.plannerAscentRate = 9.0,
    this.plannerIntermediateAscentRate = 6.0,
    this.plannerShallowAscentRate = 3.0,
    this.plannerFinalAscentRate = 1.0,
    this.plannerGasSwitchStopSeconds = 0,
    this.plannerSacBottom = 15.0,
    this.plannerSacDeco = 15.0,
    this.plannerSacStressedFactor = 2.5,
    this.plannerBuddyFactor = 2.0,
    this.plannerBailoutGfEnabled = false,
    this.plannerBailoutGfLow = 100,
    this.plannerBailoutGfHigh = 100,
    this.plannerHypercapniaEnabled = false,
    this.plannerHypercapniaFactor = 4.0,
    this.plannerHypercapniaMinutes = 5,
    this.plannerProblemSolvingMinutes = 2,
    this.plannerBestMixEndMeters = 30.0,
    this.plannerDeviationDepthDelta = 5.0,
    this.plannerDeviationTimeMinutes = 5,
    this.plannerBatteryReserveFraction = 1.0 / 3.0,
    this.plannerWalkSpeedMps = 0.8,
    this.plannerScrInjectionRate = ScrCalculator.defaultInjectionRateLpm,
    this.plannerScrVo2 = ScrCalculator.defaultVo2,
    this.plannerPscrVo2 = ScrCalculator.defaultPscrVo2,
    this.plannerTurnPressureRule,
    this.plannerTurnPressureFraction,
    this.plannerAirBreakO2Seconds,
    this.plannerAirBreakBreakSeconds,
    this.plannerReservePressure = 50.0,
    this.plannerBailoutResidualPressure = 50.0,
    this.plannerBailoutDemandMarginPercent,
    this.showProfilePanelInTableView = true,
    this.showDetailsPaneDives = false,
    this.showDetailsPaneSites = false,
    this.showDetailsPaneBuddies = false,
    this.showDetailsPaneTrips = false,
    this.showDetailsPaneEquipment = false,
    this.showDetailsPaneDiveCenters = false,
    this.showDetailsPaneCertifications = false,
    this.showDetailsPaneCourses = false,
    this.diveDetailSections = DiveDetailSectionConfig.defaultSections,
    this.diveDetailOrderCustomised = false,
    this.diveDetailLayout = DiveDetailLayout.detailed,
    this.siteDetailSections = SiteDetailSectionConfig.defaultSections,
    this.siteDetailLayout = DiveDetailLayout.detailed,
    this.equipmentDetailSections = EquipmentDetailSectionConfig.defaultSections,
    this.hiddenHomeChips = const <String>{},
    this.hiddenHomeCards = const <String>{},
    this.homePanelOrder,
    this.hiddenHomePanels,
    this.hiddenHomeKeyNumbers,
    this.homeQuickActionsPlaced = false,
    this.profileMetricsFollowViewport = false,
    this.profileZoomTimeOnly = false,
    this.marineLifeNamingLevel,
    this.o2CellUnit = O2CellUnit.ppO2,
    this.counterdiffusionShowAll = false,
    this.hapticFeedbackEnabled = true,
    this.perdixOverlayEnabled = false,
    this.perdixOverlayX,
    this.perdixOverlayY,
    this.seascapeAppearance = const SeascapeAppearance(),
    this.seascapeVerticalExaggerationOverrides = const {},
    this.hasAcceptedPlanningDisclaimer = false,
  });

  /// Compute the current unit preset based on actual unit values
  UnitPreset get unitPreset {
    final isAllMetric =
        depthUnit == DepthUnit.meters &&
        temperatureUnit == TemperatureUnit.celsius &&
        pressureUnit == PressureUnit.bar &&
        volumeUnit == VolumeUnit.liters &&
        weightUnit == WeightUnit.kilograms &&
        altitudeUnit == AltitudeUnit.meters &&
        distanceUnit == DistanceUnit.kilometers;

    final isAllImperial =
        depthUnit == DepthUnit.feet &&
        temperatureUnit == TemperatureUnit.fahrenheit &&
        pressureUnit == PressureUnit.psi &&
        volumeUnit == VolumeUnit.cubicFeet &&
        weightUnit == WeightUnit.pounds &&
        altitudeUnit == AltitudeUnit.feet &&
        distanceUnit == DistanceUnit.miles;

    if (isAllMetric) return UnitPreset.metric;
    if (isAllImperial) return UnitPreset.imperial;
    return UnitPreset.custom;
  }

  /// Whether using metric units (convenience getter)
  bool get isMetric => unitPreset == UnitPreset.metric;

  /// Gradient factors as decimal (0.0-1.0) for use in algorithms
  double get gfLowDecimal => gfLow / 100.0;
  double get gfHighDecimal => gfHigh / 100.0;

  AppSettings copyWith({
    DepthUnit? depthUnit,
    TemperatureUnit? temperatureUnit,
    PressureUnit? pressureUnit,
    VolumeUnit? volumeUnit,
    WeightUnit? weightUnit,
    AltitudeUnit? altitudeUnit,
    DistanceUnit? distanceUnit,
    GasConsumptionDisplay? gasConsumptionDisplay,
    GasModel? gasModel,
    PlannerWaterType? defaultPlannerWaterType,
    String? defaultCurrency,
    List<String>? preferredCurrencyCodes,
    VisibilityScalePreset? visibilityScalePreset,
    double? visibilityScaleExcellentM,
    double? visibilityScaleGoodM,
    double? visibilityScaleModerateM,
    VisibilityScalePreset? visibilityScaleFreshPreset,
    bool clearVisibilityScaleFreshPreset = false,
    double? visibilityScaleFreshExcellentM,
    double? visibilityScaleFreshGoodM,
    double? visibilityScaleFreshModerateM,
    VisibilityScalePreset? visibilityScaleBrackishPreset,
    bool clearVisibilityScaleBrackishPreset = false,
    double? visibilityScaleBrackishExcellentM,
    double? visibilityScaleBrackishGoodM,
    double? visibilityScaleBrackishModerateM,
    CoordinateFormat? coordinateFormat,
    TimeFormat? timeFormat,
    DateFormatPreference? dateFormat,
    FirstDayOfWeek? firstDayOfWeek,
    ThemeMode? themeMode,
    String? themePresetId,
    bool? accentNavIcons,
    bool? accentSectionHeaders,
    bool? accentListIcons,
    String? locale,
    String? placeNameLanguage,
    String? defaultDiveType,
    double? defaultTankVolume,
    double? defaultStartPressure,
    String? defaultTankPreset,
    bool clearDefaultTankPreset = false,
    bool? applyDefaultTankToImports,
    bool? suggestRegulatorFromLastDive,
    Set<String>? hiddenTankPresetIds,
    Map<String, Set<String>>? hiddenBuiltInIds,
    int? gfLow,
    int? gfHigh,
    double? ppO2MaxWorking,
    double? ppO2MaxDeco,
    bool? ppO2DecoBandsEnabled,
    double? ppO2DecoBand1,
    double? ppO2DecoBand2,
    double? ppO2DecoBand3,
    bool? maxO2DepthEnabled,
    double? maxO2DepthMeters,
    double? ccrSetpointLow,
    double? ccrSetpointHigh,
    double? ccrSetpointSwitchDepth,
    List<SetpointStage>? ccrAscentSetpointStages,
    double? ccrDiluentModPpO2,
    int? cnsWarningThreshold,
    double? ascentRateWarning,
    double? ascentRateCritical,
    bool? showCeilingOnProfile,
    bool? showDecoStopsOnProfile,
    bool? safetyReviewEnabled,
    Set<String>? safetyReviewDisabledRules,
    NoFlyPreset? noFlyPreset,
    double? coldWaterThresholdC,
    double? deepDiveThresholdM,
    double? highO2ThresholdPercent,
    bool? conditionEngineEnabled,
    Set<String>? conditionDisabledRules,
    Set<String>? insightsMutedObservationRules,
    TrendGapThreshold? trendGapThreshold,
    ChecklistRecheckPause? checklistRecheckPause,
    Set<EquipmentStatus>? equipmentDefaultStatuses,
    ProfileMetricColorOverrides? profileMetricColors,
    ListArrangements? listArrangements,
    Set<String>? hiddenChamberIds,
    String? emergencyRegion,
    bool clearEmergencyRegion = false,
    bool? showAscentRateColors,
    bool? showNdlOnProfile,
    double? lastStopDepth,
    double? decoStopIncrement,
    double? pscrRatio,
    AscentGasSet? ascentGasSet,
    bool? o2Narcotic,
    double? endLimit,
    bool? icdWarningsEnabled,
    MetricDataSource? defaultNdlSource,
    MetricDataSource? defaultDecoStopSource,
    MetricDataSource? defaultTtsSource,
    MetricDataSource? defaultCnsSource,
    MetricDataSource? defaultGtrSource,
    double? gtrReservePressure,
    CnsCalculationMethod? cnsCalculationMethod,
    CardColorAttribute? cardColorAttribute,
    ListViewMode? diveListViewMode,
    bool? groupTripsInDiveList,
    bool? autoTagImports,
    bool? downloadsFollowComputerOwner,
    bool? omitUnusedOcGases,
    ListViewMode? siteListViewMode,
    ListViewMode? tripListViewMode,
    ListViewMode? equipmentListViewMode,
    ListViewMode? buddyListViewMode,
    ListViewMode? diveCenterListViewMode,
    ListViewMode? certificationListViewMode,
    ListViewMode? courseListViewMode,
    MapStyle? mapStyle,
    bool? mapSeamarks,
    bool? mapNoaaCharts,
    SiteMatchSensitivity? siteMatchSensitivity,
    bool? autoAssignSiteOnDownload,
    bool? usePhoneLocationForSite,
    bool? trimTankPressureAtSurfacing,
    String? cardColorGradientPreset,
    int? cardColorGradientStart,
    int? cardColorGradientEnd,
    bool clearCardColorGradientStart = false,
    bool clearCardColorGradientEnd = false,
    TissueColorScheme? tissueColorScheme,
    TissueVizMode? tissueVizMode,
    bool? showMapBackgroundOnDiveCards,
    bool? showPhotoBackgroundOnDiveCards,
    double? cardPhotoOverlayDark,
    double? cardPhotoOverlayLight,
    bool? showMapBackgroundOnSiteCards,
    bool? showCountryFlags,
    bool? showDiveCountryFlags,
    bool? showBuddyCountryFlags,
    bool? showTripCountryFlags,
    bool? autoTripCover,
    bool? showDiveCenterCountryFlags,
    bool? showMaxDepthMarker,
    bool? showPressureThresholdMarkers,
    bool? pinProfileOnScroll,
    ProfileRightAxisMetric? defaultRightAxisMetric,
    bool? defaultShowTemperature,
    bool? defaultShowPressure,
    bool? defaultShowHeartRate,
    bool? defaultShowSac,
    bool? defaultShowEvents,
    bool? defaultShowPpO2,
    bool? defaultShowPpN2,
    bool? defaultShowPpHe,
    bool? defaultShowGasDensity,
    bool? defaultShowGf,
    bool? defaultShowSurfaceGf,
    bool? defaultShowMeanDepth,
    bool? defaultShowTts,
    bool? defaultShowGtr,
    bool? defaultShowCns,
    bool? defaultShowOtu,
    bool? defaultShowGasSwitchMarkers,
    bool? defaultShowLateGasSwitches,
    bool? defaultShowPhotoMarkers,
    bool? defaultShowGasTimeline,
    bool? defaultShowO2CellMv,
    bool? defaultShowCounterdiffusion,
    bool? defaultShowBuoyancy,
    bool? defaultShowAveloBuoyancy,
    bool? defaultShowAveloGasRemaining,
    bool? defaultShowComputerRmv,
    bool? defaultShowTrim,
    bool? defaultShowDecoZone,
    Set<String>? favouriteDiveTypeIds,
    List<String>? diveTypeOrder,
    bool clearDiveTypeOrder = false,
    List<String>? diveRoleOrder,
    bool clearDiveRoleOrder = false,
    bool? defaultShowEstimatedTankPressure,
    bool? defaultShowAscentRateLine,
    bool? notificationsEnabled,
    List<int>? serviceReminderDays,
    int? tripServiceLeadDays,
    TimeOfDay? reminderTime,
    bool? showDataSourceBadges,
    bool? showDiveFigure,
    bool? showModeledBuoyancy,
    bool? autoColorCorrection,
    double? plannerDescentRate,
    double? plannerAscentRate,
    double? plannerIntermediateAscentRate,
    double? plannerShallowAscentRate,
    double? plannerFinalAscentRate,
    int? plannerGasSwitchStopSeconds,
    double? plannerSacBottom,
    double? plannerSacDeco,
    double? plannerSacStressedFactor,
    double? plannerBuddyFactor,
    bool? plannerBailoutGfEnabled,
    int? plannerBailoutGfLow,
    int? plannerBailoutGfHigh,
    bool? plannerHypercapniaEnabled,
    double? plannerHypercapniaFactor,
    int? plannerHypercapniaMinutes,
    int? plannerProblemSolvingMinutes,
    double? plannerBestMixEndMeters,
    double? plannerDeviationDepthDelta,
    int? plannerDeviationTimeMinutes,
    double? plannerBatteryReserveFraction,
    double? plannerWalkSpeedMps,
    double? plannerScrInjectionRate,
    double? plannerScrVo2,
    double? plannerPscrVo2,
    domain.TurnPressureRule? plannerTurnPressureRule,
    bool clearPlannerTurnPressureRule = false,
    double? plannerTurnPressureFraction,
    bool clearPlannerTurnPressureFraction = false,
    int? plannerAirBreakO2Seconds,
    bool clearPlannerAirBreakO2Seconds = false,
    int? plannerAirBreakBreakSeconds,
    bool clearPlannerAirBreakBreakSeconds = false,
    double? plannerReservePressure,
    double? plannerBailoutResidualPressure,
    bool clearPlannerBailoutDemandMarginPercent = false,
    double? plannerBailoutDemandMarginPercent,
    bool? showProfilePanelInTableView,
    bool? showDetailsPaneDives,
    bool? showDetailsPaneSites,
    bool? showDetailsPaneBuddies,
    bool? showDetailsPaneTrips,
    bool? showDetailsPaneEquipment,
    bool? showDetailsPaneDiveCenters,
    bool? showDetailsPaneCertifications,
    bool? showDetailsPaneCourses,
    List<DiveDetailSectionConfig>? diveDetailSections,
    bool clearDiveDetailSections = false,
    bool? diveDetailOrderCustomised,
    DiveDetailLayout? diveDetailLayout,
    List<SiteDetailSectionConfig>? siteDetailSections,
    bool clearSiteDetailSections = false,
    DiveDetailLayout? siteDetailLayout,
    List<EquipmentDetailSectionConfig>? equipmentDetailSections,
    bool clearEquipmentDetailSections = false,
    Set<String>? hiddenHomeChips,
    Set<String>? hiddenHomeCards,
    List<String>? homePanelOrder,
    Set<String>? hiddenHomePanels,
    Set<String>? hiddenHomeKeyNumbers,
    bool? homeQuickActionsPlaced,
    bool? profileMetricsFollowViewport,
    bool? profileZoomTimeOnly,
    String? marineLifeNamingLevel,
    O2CellUnit? o2CellUnit,
    bool? counterdiffusionShowAll,
    bool? hapticFeedbackEnabled,
    bool? perdixOverlayEnabled,
    double? perdixOverlayX,
    double? perdixOverlayY,
    SeascapeAppearance? seascapeAppearance,
    Map<String, double>? seascapeVerticalExaggerationOverrides,
    bool? hasAcceptedPlanningDisclaimer,
  }) {
    return AppSettings(
      depthUnit: depthUnit ?? this.depthUnit,
      temperatureUnit: temperatureUnit ?? this.temperatureUnit,
      pressureUnit: pressureUnit ?? this.pressureUnit,
      volumeUnit: volumeUnit ?? this.volumeUnit,
      weightUnit: weightUnit ?? this.weightUnit,
      altitudeUnit: altitudeUnit ?? this.altitudeUnit,
      distanceUnit: distanceUnit ?? this.distanceUnit,
      gasConsumptionDisplay:
          gasConsumptionDisplay ?? this.gasConsumptionDisplay,
      gasModel: gasModel ?? this.gasModel,
      defaultPlannerWaterType:
          defaultPlannerWaterType ?? this.defaultPlannerWaterType,
      defaultCurrency: defaultCurrency ?? this.defaultCurrency,
      preferredCurrencyCodes:
          preferredCurrencyCodes ?? this.preferredCurrencyCodes,
      visibilityScalePreset:
          visibilityScalePreset ?? this.visibilityScalePreset,
      visibilityScaleExcellentM:
          visibilityScaleExcellentM ?? this.visibilityScaleExcellentM,
      visibilityScaleGoodM: visibilityScaleGoodM ?? this.visibilityScaleGoodM,
      visibilityScaleModerateM:
          visibilityScaleModerateM ?? this.visibilityScaleModerateM,
      visibilityScaleFreshPreset: clearVisibilityScaleFreshPreset
          ? null
          : visibilityScaleFreshPreset ?? this.visibilityScaleFreshPreset,
      visibilityScaleFreshExcellentM:
          visibilityScaleFreshExcellentM ?? this.visibilityScaleFreshExcellentM,
      visibilityScaleFreshGoodM:
          visibilityScaleFreshGoodM ?? this.visibilityScaleFreshGoodM,
      visibilityScaleFreshModerateM:
          visibilityScaleFreshModerateM ?? this.visibilityScaleFreshModerateM,
      visibilityScaleBrackishPreset: clearVisibilityScaleBrackishPreset
          ? null
          : visibilityScaleBrackishPreset ?? this.visibilityScaleBrackishPreset,
      visibilityScaleBrackishExcellentM:
          visibilityScaleBrackishExcellentM ??
          this.visibilityScaleBrackishExcellentM,
      visibilityScaleBrackishGoodM:
          visibilityScaleBrackishGoodM ?? this.visibilityScaleBrackishGoodM,
      visibilityScaleBrackishModerateM:
          visibilityScaleBrackishModerateM ??
          this.visibilityScaleBrackishModerateM,
      coordinateFormat: coordinateFormat ?? this.coordinateFormat,
      timeFormat: timeFormat ?? this.timeFormat,
      dateFormat: dateFormat ?? this.dateFormat,
      firstDayOfWeek: firstDayOfWeek ?? this.firstDayOfWeek,
      themeMode: themeMode ?? this.themeMode,
      themePresetId: themePresetId ?? this.themePresetId,
      accentNavIcons: accentNavIcons ?? this.accentNavIcons,
      accentSectionHeaders: accentSectionHeaders ?? this.accentSectionHeaders,
      accentListIcons: accentListIcons ?? this.accentListIcons,
      locale: locale ?? this.locale,
      placeNameLanguage: placeNameLanguage ?? this.placeNameLanguage,
      defaultDiveType: defaultDiveType ?? this.defaultDiveType,
      defaultTankVolume: defaultTankVolume ?? this.defaultTankVolume,
      defaultStartPressure: defaultStartPressure ?? this.defaultStartPressure,
      defaultTankPreset: clearDefaultTankPreset
          ? null
          : (defaultTankPreset ?? this.defaultTankPreset),
      applyDefaultTankToImports:
          applyDefaultTankToImports ?? this.applyDefaultTankToImports,
      suggestRegulatorFromLastDive:
          suggestRegulatorFromLastDive ?? this.suggestRegulatorFromLastDive,
      hiddenTankPresetIds: hiddenTankPresetIds ?? this.hiddenTankPresetIds,
      hiddenBuiltInIds: hiddenBuiltInIds ?? this.hiddenBuiltInIds,
      gfLow: gfLow ?? this.gfLow,
      gfHigh: gfHigh ?? this.gfHigh,
      ppO2MaxWorking: ppO2MaxWorking ?? this.ppO2MaxWorking,
      ppO2MaxDeco: ppO2MaxDeco ?? this.ppO2MaxDeco,
      ppO2DecoBandsEnabled: ppO2DecoBandsEnabled ?? this.ppO2DecoBandsEnabled,
      ppO2DecoBand1: ppO2DecoBand1 ?? this.ppO2DecoBand1,
      ppO2DecoBand2: ppO2DecoBand2 ?? this.ppO2DecoBand2,
      ppO2DecoBand3: ppO2DecoBand3 ?? this.ppO2DecoBand3,
      maxO2DepthEnabled: maxO2DepthEnabled ?? this.maxO2DepthEnabled,
      maxO2DepthMeters: maxO2DepthMeters ?? this.maxO2DepthMeters,
      ccrSetpointLow: ccrSetpointLow ?? this.ccrSetpointLow,
      ccrSetpointHigh: ccrSetpointHigh ?? this.ccrSetpointHigh,
      ccrSetpointSwitchDepth:
          ccrSetpointSwitchDepth ?? this.ccrSetpointSwitchDepth,
      ccrAscentSetpointStages:
          ccrAscentSetpointStages ?? this.ccrAscentSetpointStages,
      ccrDiluentModPpO2: ccrDiluentModPpO2 ?? this.ccrDiluentModPpO2,
      cnsWarningThreshold: cnsWarningThreshold ?? this.cnsWarningThreshold,
      ascentRateWarning: ascentRateWarning ?? this.ascentRateWarning,
      ascentRateCritical: ascentRateCritical ?? this.ascentRateCritical,
      showCeilingOnProfile: showCeilingOnProfile ?? this.showCeilingOnProfile,
      showDecoStopsOnProfile:
          showDecoStopsOnProfile ?? this.showDecoStopsOnProfile,
      safetyReviewEnabled: safetyReviewEnabled ?? this.safetyReviewEnabled,
      safetyReviewDisabledRules:
          safetyReviewDisabledRules ?? this.safetyReviewDisabledRules,
      noFlyPreset: noFlyPreset ?? this.noFlyPreset,
      coldWaterThresholdC: coldWaterThresholdC ?? this.coldWaterThresholdC,
      deepDiveThresholdM: deepDiveThresholdM ?? this.deepDiveThresholdM,
      highO2ThresholdPercent:
          highO2ThresholdPercent ?? this.highO2ThresholdPercent,
      conditionEngineEnabled:
          conditionEngineEnabled ?? this.conditionEngineEnabled,
      conditionDisabledRules:
          conditionDisabledRules ?? this.conditionDisabledRules,
      insightsMutedObservationRules:
          insightsMutedObservationRules ?? this.insightsMutedObservationRules,
      trendGapThreshold: trendGapThreshold ?? this.trendGapThreshold,
      checklistRecheckPause:
          checklistRecheckPause ?? this.checklistRecheckPause,
      equipmentDefaultStatuses:
          equipmentDefaultStatuses ?? this.equipmentDefaultStatuses,
      profileMetricColors: profileMetricColors ?? this.profileMetricColors,
      listArrangements: listArrangements ?? this.listArrangements,
      hiddenChamberIds: hiddenChamberIds ?? this.hiddenChamberIds,
      emergencyRegion: clearEmergencyRegion
          ? null
          : (emergencyRegion ?? this.emergencyRegion),
      showAscentRateColors: showAscentRateColors ?? this.showAscentRateColors,
      showNdlOnProfile: showNdlOnProfile ?? this.showNdlOnProfile,
      lastStopDepth: lastStopDepth ?? this.lastStopDepth,
      decoStopIncrement: decoStopIncrement ?? this.decoStopIncrement,
      pscrRatio: pscrRatio ?? this.pscrRatio,
      ascentGasSet: ascentGasSet ?? this.ascentGasSet,
      o2Narcotic: o2Narcotic ?? this.o2Narcotic,
      endLimit: endLimit ?? this.endLimit,
      icdWarningsEnabled: icdWarningsEnabled ?? this.icdWarningsEnabled,
      defaultNdlSource: defaultNdlSource ?? this.defaultNdlSource,
      defaultDecoStopSource:
          defaultDecoStopSource ?? this.defaultDecoStopSource,
      defaultTtsSource: defaultTtsSource ?? this.defaultTtsSource,
      defaultCnsSource: defaultCnsSource ?? this.defaultCnsSource,
      defaultGtrSource: defaultGtrSource ?? this.defaultGtrSource,
      gtrReservePressure: gtrReservePressure ?? this.gtrReservePressure,
      cnsCalculationMethod: cnsCalculationMethod ?? this.cnsCalculationMethod,
      cardColorAttribute: cardColorAttribute ?? this.cardColorAttribute,
      diveListViewMode: diveListViewMode ?? this.diveListViewMode,
      groupTripsInDiveList: groupTripsInDiveList ?? this.groupTripsInDiveList,
      autoTagImports: autoTagImports ?? this.autoTagImports,
      downloadsFollowComputerOwner:
          downloadsFollowComputerOwner ?? this.downloadsFollowComputerOwner,
      omitUnusedOcGases: omitUnusedOcGases ?? this.omitUnusedOcGases,
      siteListViewMode: siteListViewMode ?? this.siteListViewMode,
      tripListViewMode: tripListViewMode ?? this.tripListViewMode,
      equipmentListViewMode:
          equipmentListViewMode ?? this.equipmentListViewMode,
      buddyListViewMode: buddyListViewMode ?? this.buddyListViewMode,
      diveCenterListViewMode:
          diveCenterListViewMode ?? this.diveCenterListViewMode,
      certificationListViewMode:
          certificationListViewMode ?? this.certificationListViewMode,
      courseListViewMode: courseListViewMode ?? this.courseListViewMode,
      mapStyle: mapStyle ?? this.mapStyle,
      mapSeamarks: mapSeamarks ?? this.mapSeamarks,
      mapNoaaCharts: mapNoaaCharts ?? this.mapNoaaCharts,
      siteMatchSensitivity: siteMatchSensitivity ?? this.siteMatchSensitivity,
      autoAssignSiteOnDownload:
          autoAssignSiteOnDownload ?? this.autoAssignSiteOnDownload,
      usePhoneLocationForSite:
          usePhoneLocationForSite ?? this.usePhoneLocationForSite,
      trimTankPressureAtSurfacing:
          trimTankPressureAtSurfacing ?? this.trimTankPressureAtSurfacing,
      cardColorGradientPreset:
          cardColorGradientPreset ?? this.cardColorGradientPreset,
      cardColorGradientStart: clearCardColorGradientStart
          ? null
          : (cardColorGradientStart ?? this.cardColorGradientStart),
      cardColorGradientEnd: clearCardColorGradientEnd
          ? null
          : (cardColorGradientEnd ?? this.cardColorGradientEnd),
      tissueColorScheme: tissueColorScheme ?? this.tissueColorScheme,
      tissueVizMode: tissueVizMode ?? this.tissueVizMode,
      showMapBackgroundOnDiveCards:
          showMapBackgroundOnDiveCards ?? this.showMapBackgroundOnDiveCards,
      showPhotoBackgroundOnDiveCards:
          showPhotoBackgroundOnDiveCards ?? this.showPhotoBackgroundOnDiveCards,
      cardPhotoOverlayDark: cardPhotoOverlayDark ?? this.cardPhotoOverlayDark,
      cardPhotoOverlayLight:
          cardPhotoOverlayLight ?? this.cardPhotoOverlayLight,
      showMapBackgroundOnSiteCards:
          showMapBackgroundOnSiteCards ?? this.showMapBackgroundOnSiteCards,
      showCountryFlags: showCountryFlags ?? this.showCountryFlags,
      showDiveCountryFlags: showDiveCountryFlags ?? this.showDiveCountryFlags,
      showBuddyCountryFlags:
          showBuddyCountryFlags ?? this.showBuddyCountryFlags,
      showTripCountryFlags: showTripCountryFlags ?? this.showTripCountryFlags,
      autoTripCover: autoTripCover ?? this.autoTripCover,
      showDiveCenterCountryFlags:
          showDiveCenterCountryFlags ?? this.showDiveCenterCountryFlags,
      showMaxDepthMarker: showMaxDepthMarker ?? this.showMaxDepthMarker,
      showPressureThresholdMarkers:
          showPressureThresholdMarkers ?? this.showPressureThresholdMarkers,
      pinProfileOnScroll: pinProfileOnScroll ?? this.pinProfileOnScroll,
      defaultRightAxisMetric:
          defaultRightAxisMetric ?? this.defaultRightAxisMetric,
      defaultShowTemperature:
          defaultShowTemperature ?? this.defaultShowTemperature,
      defaultShowPressure: defaultShowPressure ?? this.defaultShowPressure,
      defaultShowHeartRate: defaultShowHeartRate ?? this.defaultShowHeartRate,
      defaultShowSac: defaultShowSac ?? this.defaultShowSac,
      defaultShowEvents: defaultShowEvents ?? this.defaultShowEvents,
      defaultShowPpO2: defaultShowPpO2 ?? this.defaultShowPpO2,
      defaultShowPpN2: defaultShowPpN2 ?? this.defaultShowPpN2,
      defaultShowPpHe: defaultShowPpHe ?? this.defaultShowPpHe,
      defaultShowGasDensity:
          defaultShowGasDensity ?? this.defaultShowGasDensity,
      defaultShowGf: defaultShowGf ?? this.defaultShowGf,
      defaultShowSurfaceGf: defaultShowSurfaceGf ?? this.defaultShowSurfaceGf,
      defaultShowMeanDepth: defaultShowMeanDepth ?? this.defaultShowMeanDepth,
      defaultShowTts: defaultShowTts ?? this.defaultShowTts,
      defaultShowGtr: defaultShowGtr ?? this.defaultShowGtr,
      defaultShowCns: defaultShowCns ?? this.defaultShowCns,
      defaultShowOtu: defaultShowOtu ?? this.defaultShowOtu,
      defaultShowGasSwitchMarkers:
          defaultShowGasSwitchMarkers ?? this.defaultShowGasSwitchMarkers,
      defaultShowLateGasSwitches:
          defaultShowLateGasSwitches ?? this.defaultShowLateGasSwitches,
      defaultShowPhotoMarkers:
          defaultShowPhotoMarkers ?? this.defaultShowPhotoMarkers,
      defaultShowGasTimeline:
          defaultShowGasTimeline ?? this.defaultShowGasTimeline,
      defaultShowO2CellMv: defaultShowO2CellMv ?? this.defaultShowO2CellMv,
      defaultShowCounterdiffusion:
          defaultShowCounterdiffusion ?? this.defaultShowCounterdiffusion,
      defaultShowBuoyancy: defaultShowBuoyancy ?? this.defaultShowBuoyancy,
      defaultShowAveloBuoyancy:
          defaultShowAveloBuoyancy ?? this.defaultShowAveloBuoyancy,
      defaultShowAveloGasRemaining:
          defaultShowAveloGasRemaining ?? this.defaultShowAveloGasRemaining,
      defaultShowComputerRmv:
          defaultShowComputerRmv ?? this.defaultShowComputerRmv,
      defaultShowTrim: defaultShowTrim ?? this.defaultShowTrim,
      defaultShowDecoZone: defaultShowDecoZone ?? this.defaultShowDecoZone,
      favouriteDiveTypeIds: favouriteDiveTypeIds ?? this.favouriteDiveTypeIds,
      diveTypeOrder: clearDiveTypeOrder
          ? null
          : (diveTypeOrder ?? this.diveTypeOrder),
      diveRoleOrder: clearDiveRoleOrder
          ? null
          : (diveRoleOrder ?? this.diveRoleOrder),
      defaultShowEstimatedTankPressure:
          defaultShowEstimatedTankPressure ??
          this.defaultShowEstimatedTankPressure,
      defaultShowAscentRateLine:
          defaultShowAscentRateLine ?? this.defaultShowAscentRateLine,
      notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
      serviceReminderDays: serviceReminderDays ?? this.serviceReminderDays,
      tripServiceLeadDays: tripServiceLeadDays ?? this.tripServiceLeadDays,
      reminderTime: reminderTime ?? this.reminderTime,
      showDataSourceBadges: showDataSourceBadges ?? this.showDataSourceBadges,
      showDiveFigure: showDiveFigure ?? this.showDiveFigure,
      showModeledBuoyancy: showModeledBuoyancy ?? this.showModeledBuoyancy,
      autoColorCorrection: autoColorCorrection ?? this.autoColorCorrection,
      plannerDescentRate: plannerDescentRate ?? this.plannerDescentRate,
      plannerAscentRate: plannerAscentRate ?? this.plannerAscentRate,
      plannerIntermediateAscentRate:
          plannerIntermediateAscentRate ?? this.plannerIntermediateAscentRate,
      plannerShallowAscentRate:
          plannerShallowAscentRate ?? this.plannerShallowAscentRate,
      plannerFinalAscentRate:
          plannerFinalAscentRate ?? this.plannerFinalAscentRate,
      plannerGasSwitchStopSeconds:
          plannerGasSwitchStopSeconds ?? this.plannerGasSwitchStopSeconds,
      plannerSacBottom: plannerSacBottom ?? this.plannerSacBottom,
      plannerSacDeco: plannerSacDeco ?? this.plannerSacDeco,
      plannerSacStressedFactor:
          plannerSacStressedFactor ?? this.plannerSacStressedFactor,
      plannerBuddyFactor: plannerBuddyFactor ?? this.plannerBuddyFactor,
      plannerBailoutGfEnabled:
          plannerBailoutGfEnabled ?? this.plannerBailoutGfEnabled,
      plannerBailoutGfLow: plannerBailoutGfLow ?? this.plannerBailoutGfLow,
      plannerBailoutGfHigh: plannerBailoutGfHigh ?? this.plannerBailoutGfHigh,
      plannerHypercapniaEnabled:
          plannerHypercapniaEnabled ?? this.plannerHypercapniaEnabled,
      plannerHypercapniaFactor:
          plannerHypercapniaFactor ?? this.plannerHypercapniaFactor,
      plannerHypercapniaMinutes:
          plannerHypercapniaMinutes ?? this.plannerHypercapniaMinutes,
      plannerProblemSolvingMinutes:
          plannerProblemSolvingMinutes ?? this.plannerProblemSolvingMinutes,
      plannerBestMixEndMeters:
          plannerBestMixEndMeters ?? this.plannerBestMixEndMeters,
      plannerDeviationDepthDelta:
          plannerDeviationDepthDelta ?? this.plannerDeviationDepthDelta,
      plannerDeviationTimeMinutes:
          plannerDeviationTimeMinutes ?? this.plannerDeviationTimeMinutes,
      plannerBatteryReserveFraction:
          plannerBatteryReserveFraction ?? this.plannerBatteryReserveFraction,
      plannerWalkSpeedMps: plannerWalkSpeedMps ?? this.plannerWalkSpeedMps,
      plannerScrInjectionRate:
          plannerScrInjectionRate ?? this.plannerScrInjectionRate,
      plannerScrVo2: plannerScrVo2 ?? this.plannerScrVo2,
      plannerPscrVo2: plannerPscrVo2 ?? this.plannerPscrVo2,
      plannerTurnPressureRule: clearPlannerTurnPressureRule
          ? null
          : (plannerTurnPressureRule ?? this.plannerTurnPressureRule),
      plannerTurnPressureFraction: clearPlannerTurnPressureFraction
          ? null
          : (plannerTurnPressureFraction ?? this.plannerTurnPressureFraction),
      plannerAirBreakO2Seconds: clearPlannerAirBreakO2Seconds
          ? null
          : (plannerAirBreakO2Seconds ?? this.plannerAirBreakO2Seconds),
      plannerAirBreakBreakSeconds: clearPlannerAirBreakBreakSeconds
          ? null
          : (plannerAirBreakBreakSeconds ?? this.plannerAirBreakBreakSeconds),
      plannerReservePressure:
          plannerReservePressure ?? this.plannerReservePressure,
      plannerBailoutResidualPressure:
          plannerBailoutResidualPressure ?? this.plannerBailoutResidualPressure,
      plannerBailoutDemandMarginPercent: clearPlannerBailoutDemandMarginPercent
          ? null
          : (plannerBailoutDemandMarginPercent ??
                this.plannerBailoutDemandMarginPercent),
      showProfilePanelInTableView:
          showProfilePanelInTableView ?? this.showProfilePanelInTableView,
      showDetailsPaneDives: showDetailsPaneDives ?? this.showDetailsPaneDives,
      showDetailsPaneSites: showDetailsPaneSites ?? this.showDetailsPaneSites,
      showDetailsPaneBuddies:
          showDetailsPaneBuddies ?? this.showDetailsPaneBuddies,
      showDetailsPaneTrips: showDetailsPaneTrips ?? this.showDetailsPaneTrips,
      showDetailsPaneEquipment:
          showDetailsPaneEquipment ?? this.showDetailsPaneEquipment,
      showDetailsPaneDiveCenters:
          showDetailsPaneDiveCenters ?? this.showDetailsPaneDiveCenters,
      showDetailsPaneCertifications:
          showDetailsPaneCertifications ?? this.showDetailsPaneCertifications,
      showDetailsPaneCourses:
          showDetailsPaneCourses ?? this.showDetailsPaneCourses,
      diveDetailSections: clearDiveDetailSections
          ? DiveDetailSectionConfig.defaultSections
          : (diveDetailSections ?? this.diveDetailSections),
      // Reset to default hands the order back to the default.
      diveDetailOrderCustomised: clearDiveDetailSections
          ? false
          : (diveDetailOrderCustomised ?? this.diveDetailOrderCustomised),
      diveDetailLayout: diveDetailLayout ?? this.diveDetailLayout,
      siteDetailSections: clearSiteDetailSections
          ? SiteDetailSectionConfig.defaultSections
          : (siteDetailSections ?? this.siteDetailSections),
      siteDetailLayout: siteDetailLayout ?? this.siteDetailLayout,
      equipmentDetailSections: clearEquipmentDetailSections
          ? EquipmentDetailSectionConfig.defaultSections
          : (equipmentDetailSections ?? this.equipmentDetailSections),
      hiddenHomeChips: hiddenHomeChips ?? this.hiddenHomeChips,
      hiddenHomeCards: hiddenHomeCards ?? this.hiddenHomeCards,
      homePanelOrder: homePanelOrder ?? this.homePanelOrder,
      hiddenHomePanels: hiddenHomePanels ?? this.hiddenHomePanels,
      hiddenHomeKeyNumbers: hiddenHomeKeyNumbers ?? this.hiddenHomeKeyNumbers,
      homeQuickActionsPlaced:
          homeQuickActionsPlaced ?? this.homeQuickActionsPlaced,
      profileMetricsFollowViewport:
          profileMetricsFollowViewport ?? this.profileMetricsFollowViewport,
      profileZoomTimeOnly: profileZoomTimeOnly ?? this.profileZoomTimeOnly,
      marineLifeNamingLevel:
          marineLifeNamingLevel ?? this.marineLifeNamingLevel,
      o2CellUnit: o2CellUnit ?? this.o2CellUnit,
      counterdiffusionShowAll:
          counterdiffusionShowAll ?? this.counterdiffusionShowAll,
      hapticFeedbackEnabled:
          hapticFeedbackEnabled ?? this.hapticFeedbackEnabled,
      perdixOverlayEnabled: perdixOverlayEnabled ?? this.perdixOverlayEnabled,
      perdixOverlayX: perdixOverlayX ?? this.perdixOverlayX,
      perdixOverlayY: perdixOverlayY ?? this.perdixOverlayY,
      seascapeAppearance: seascapeAppearance ?? this.seascapeAppearance,
      seascapeVerticalExaggerationOverrides:
          seascapeVerticalExaggerationOverrides ??
          this.seascapeVerticalExaggerationOverrides,
      hasAcceptedPlanningDisclaimer:
          hasAcceptedPlanningDisclaimer ?? this.hasAcceptedPlanningDisclaimer,
    );
  }

  /// The ids hidden from the pickers in [catalog] (issue #401).
  Set<String> hiddenBuiltIns(BuiltInCatalog catalog) =>
      hiddenBuiltInIds[catalog.key] ?? const {};
}

/// App package info (version, build number, etc.) from the platform.
final packageInfoProvider = FutureProvider<PackageInfo>((ref) async {
  return PackageInfo.fromPlatform();
});

/// SharedPreferences provider
final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError('SharedPreferences must be initialized before use');
});

/// Repository provider for diver settings
final diverSettingsRepositoryProvider = Provider<DiverSettingsRepository>((
  ref,
) {
  return DiverSettingsRepository();
});

/// Repository provider for global (non-per-diver) app settings
final appSettingsRepositoryProvider = Provider<AppSettingsRepository>((ref) {
  return AppSettingsRepository();
});

/// Whether newly created sites/trips should be shared with all profiles by default
final shareByDefaultProvider = FutureProvider<bool>((ref) async {
  final repo = ref.watch(appSettingsRepositoryProvider);
  ref.invalidateSelfWhen(repo.watchSettingsChanges());
  return repo.getShareByDefault();
});

/// Whether the phone bottom bar is forced to icon-only, hiding its text
/// labels even where it would otherwise show one (#1424). Global (not
/// per-diver), matching the nav-order settings this pairs with. Independent
/// of [navAlwaysHideLabelsDesktopProvider] (#3222): a phone and a desktop
/// syncing to the same account each keep their own choice.
final navAlwaysHideLabelsPhoneProvider = FutureProvider<bool>((ref) async {
  final repo = ref.watch(appSettingsRepositoryProvider);
  ref.invalidateSelfWhen(repo.watchSettingsChanges());
  return repo.getNavAlwaysHideLabelsPhone();
});

/// Whether the desktop navigation rail starts collapsed to icon-only
/// (#1424). Only the starting state: the rail's collapse arrow can still
/// override it for the rest of the session without persisting that
/// override. Independent of [navAlwaysHideLabelsPhoneProvider] (#3222).
final navAlwaysHideLabelsDesktopProvider = FutureProvider<bool>((ref) async {
  final repo = ref.watch(appSettingsRepositoryProvider);
  ref.invalidateSelfWhen(repo.watchSettingsChanges());
  return repo.getNavAlwaysHideLabelsDesktop();
});

/// The device-local settings the dive profile draws with, as the prefs that
/// store them. The one encoding: [SettingsNotifier] saves them through it,
/// and a desktop pop-out (issue #5078) is sent them through it.
Map<String, Object> profileDevicePrefs(AppSettings s) => {
  SettingsKeys.o2CellUnit: s.o2CellUnit.name,
  SettingsKeys.counterdiffusionShowAll: s.counterdiffusionShowAll,
  SettingsKeys.perdixOverlayEnabled: s.perdixOverlayEnabled,
  SettingsKeys.perdixOverlayX: ?s.perdixOverlayX,
  SettingsKeys.perdixOverlayY: ?s.perdixOverlayY,
};

/// Settings notifier that persists to database per-diver
class SettingsNotifier extends StateNotifier<AppSettings> {
  final DiverSettingsRepository _repository;
  final Ref _ref;
  String? _validatedDiverId;

  /// Whether [state] came from the no-diver load, so its pSCR ratio and
  /// viewport choice are this device's prefs (v262, issue #2948). Only then
  /// does a save write them back: after a failed load [state] holds the
  /// defaults, and mid-switch the previous diver's synced values, and either
  /// would overwrite the prefs a diver row may still adopt.
  bool _prefsAreStore = false;

  /// Completes when the constructor's first load has finished, or, if a
  /// diver change superseded that load before it landed, the load that
  /// replaced it.
  ///
  /// State starts at `const AppSettings()` -- the DEFAULTS -- and is replaced
  /// asynchronously once the diver's row is read. Anything that must act on the
  /// stored settings rather than the defaults (notably the post-restore safety
  /// sweep, which builds a throwaway container against a freshly restored
  /// database) has to await this first.
  ///
  /// May complete with an error -- `_loadSettings` has no `catch` -- so
  /// awaiting callers must guard and fall back to the defaults still held in
  /// [state]. The failure is already logged where the load started, so an
  /// unawaited [initialLoad] does not report it again.
  late final Future<void> _initialLoad;

  Future<void> get initialLoad => _initialLoad;

  /// The load that will settle [state] for the current diver: the first load,
  /// or the reload a diver switch starts.
  late Future<void> _currentLoad;

  /// Bumped by every load. A load whose number is no longer current has been
  /// superseded by a diver switch and must not touch [state] or
  /// [_validatedDiverId] when its reads return.
  int _loadGeneration = 0;

  /// The generation of the last load that assigned [state]. A load that
  /// fails after this point (a preference write, say) has already left the
  /// right diver's settings in place.
  int _landedGeneration = 0;

  /// What the current diver's row holds, as this notifier last read,
  /// stored or adopted it: null until a load lands for a diver.
  ///
  /// A save writes only the columns [state] changed from this, so a copy of
  /// the settings held since before a sync cannot undo another device's
  /// change (issue #2946), and a write to the row that leaves it different
  /// from this came from a sync, which [_reloadFromStorage] adopts.
  AppSettings? _persisted;

  /// Bumped whenever [_persisted] is replaced from storage rather than by a
  /// save: a load landing, a sync adopted, a diver switch. A save whose
  /// change was made before such a replacement built it on the earlier base.
  int _baseEpoch = 0;

  /// Completes when the last save started has finished with the row. Each
  /// save waits for the one before it, so row writes land in the order the
  /// changes were made: setters need not be awaited, and an earlier change
  /// landing last would revert a later one to the same column.
  Future<void> _rowWriteTurn = Future<void>.value();

  StreamSubscription<void>? _storageChanges;

  /// Completes once [state] holds the CURRENT diver's settings.
  ///
  /// Unlike [initialLoad], this covers the reload after a diver switch: until
  /// it lands, [state] still holds the previous diver's settings (issue
  /// #2564). Anything that saves what it computes from the settings (the
  /// safety review, the deco classification cache) must wait on this rather
  /// than [initialLoad], which completed at startup.
  ///
  /// A switch made while waiting extends the wait to the newer load, so a
  /// caller never resumes on a load that was superseded. Completes with an
  /// error only when the current load fails; as with [initialLoad], callers
  /// guard and fall back to the defaults left in [state].
  Future<void> get settingsLoaded async {
    while (true) {
      final load = _currentLoad;
      try {
        await load;
      } catch (_) {
        if (identical(load, _currentLoad)) rethrow;
      }
      if (identical(load, _currentLoad)) return;
    }
  }

  bool _isCurrentLoad(int generation) =>
      mounted && generation == _loadGeneration;

  Future<void> _startLoad() =>
      _currentLoad = _initializeAndLoad(++_loadGeneration);

  /// A notifier pinned to already-loaded [settings] for [diverId], performing
  /// no database read and installing no diver-change listener.
  ///
  /// For batch work that must grade ONE diver's data with THAT diver's
  /// settings. The post-restore safety sweep builds one container per diver and
  /// overrides [settingsProvider] with this, so every settings-derived provider
  /// — gradient factors, ppO2 ceilings, deco stop increment, and
  /// [ProfileLegend]'s metric-source defaults — resolves to the dive's owning
  /// diver instead of whoever happens to be active. Overriding the one root
  /// provider covers them all; overriding each derived provider would rot as
  /// the analysis pipeline grows.
  SettingsNotifier.preloaded(
    this._repository,
    this._ref, {
    required AppSettings settings,
    required String? diverId,
  }) : _readOnly = false,
       super(settings) {
    _validatedDiverId = diverId;
    _persisted = diverId == null ? null : settings;
    _initialLoad = Future<void>.value();
    _currentLoad = _initialLoad;
  }

  SettingsNotifier(this._repository, this._ref)
    : _readOnly = false,
      super(const AppSettings()) {
    _start();
  }

  /// Settings that are read and never written: a desktop pop-out window's
  /// view of the main window's (issue #5078). It loads the diver's row and
  /// this device's prefs as [SettingsNotifier] does, but creates no row,
  /// adopts nothing into one, writes no prefs, schedules no notifications,
  /// and its setters change [state] without saving it.
  SettingsNotifier.readOnly(this._repository, this._ref)
    : _readOnly = true,
      super(const AppSettings()) {
    _start();
  }

  final bool _readOnly;

  /// Whether the library's settings are only read: always in a pop-out, and
  /// in a view-only browser (issue #4165), which may become one after this
  /// notifier was built.
  bool get _leavesRowAlone => _readOnly || ViewOnlyMode.instance.isActive;

  ViewOnlySettingsOverlay get _overlay =>
      ViewOnlySettingsOverlay(_ref.read(sharedPreferencesProvider));

  /// [settings] with this browser's own choices over them in view only.
  AppSettings _withOwnChoices(AppSettings settings) =>
      ViewOnlyMode.instance.isActive ? _overlay.over(settings) : settings;

  /// Reads the diver's row and this device's prefs again, keeping [state]
  /// until the fresh load lands. For a desktop pop-out window (issue #5078)
  /// whose in-memory prefs the main window just replaced: a new notifier
  /// would start from the defaults and flash them.
  Future<void> reload() {
    assert(_readOnly, 'Only a read-only notifier reloads on request');
    return _startLoad();
  }

  void _start() {
    logFailure(_startLoad(), SettingsNotifier, 'load diver settings');
    // Not the first load itself: a diver-id change while it is out (the
    // active id realigned after a restore, say) supersedes it, and it then
    // returns without writing state. Following settingsLoaded resolves on the
    // load that replaced it instead of on the defaults. Its failures are
    // logged where each load starts, so ignore() only stops an unawaited
    // initialLoad from reporting them to the zone a second time; callers
    // that await it still see them.
    _initialLoad = settingsLoaded..ignore();

    // A sync applying another device's change to the diver's row (issue
    // #2946). Writes to the row from here notify too, and change nothing.
    _storageChanges = _repository.watchSettingsChanges().listen(
      (_) => logFailure(
        _reloadFromStorage(),
        SettingsNotifier,
        'reload settings changed in storage',
      ),
    );

    // Listen for diver changes and reload settings
    _ref.listen<String?>(currentDiverIdProvider, (previous, next) {
      if (previous != next) {
        // Reset diver ID immediately to prevent saving to wrong diver during switch
        _validatedDiverId = null;
        _prefsAreStore = false;
        _replaceBase(null);
        // Starting a new load supersedes any still in flight: its reads may
        // return after this one's, and must not overwrite the new diver's
        // settings when they do.
        logFailure(
          _startLoad(),
          SettingsNotifier,
          'reload settings after a diver change',
        );
      }
    });
  }

  /// Runs one load, falling back to the defaults when it fails before it
  /// lands.
  ///
  /// Callers of [settingsLoaded] and [initialLoad] proceed on whatever a
  /// failed load leaves in [state]. At startup that is the defaults, but
  /// after a diver switch it would be the PREVIOUS diver's settings, which
  /// analyses would then compute and save results from (issue #2564). And
  /// with [_validatedDiverId] already naming the new diver, the next setter
  /// would write those settings into a row that was never read. So a failed
  /// load leaves the defaults and no diver to save to, as at startup.
  /// Device-local preferences belong to no diver and are kept.
  Future<void> _initializeAndLoad(int generation) async {
    try {
      await _resolveDiverAndLoad(generation);
    } catch (_) {
      if (_isCurrentLoad(generation) && _landedGeneration != generation) {
        _validatedDiverId = null;
        _prefsAreStore = false;
        _replaceBase(null);
        // Only an EARLIER load's settings need replacing. When none has
        // landed (a failed startup load) state already holds the defaults.
        if (_landedGeneration != 0) {
          state = _withDeviceLocalPrefs(_withOwnChoices(const AppSettings()));
        }
      }
      rethrow;
    }
  }

  /// [settings] carrying the device-local (not per-diver) preferences held
  /// in [state]: the ones [_loadSettings] reads from SharedPreferences.
  AppSettings _withDeviceLocalPrefs(AppSettings settings) => settings.copyWith(
    hiddenHomeChips: state.hiddenHomeChips,
    hiddenHomeCards: state.hiddenHomeCards,
    homePanelOrder: state.homePanelOrder,
    hiddenHomePanels: state.hiddenHomePanels,
    hiddenHomeKeyNumbers: state.hiddenHomeKeyNumbers,
    homeQuickActionsPlaced: state.homeQuickActionsPlaced,
    o2CellUnit: state.o2CellUnit,
    counterdiffusionShowAll: state.counterdiffusionShowAll,
    hapticFeedbackEnabled: state.hapticFeedbackEnabled,
    perdixOverlayEnabled: state.perdixOverlayEnabled,
    perdixOverlayX: state.perdixOverlayX,
    perdixOverlayY: state.perdixOverlayY,
  );

  Future<void> _resolveDiverAndLoad(int generation) async {
    // Get current diver ID directly (more reliable than going through FutureProvider)
    final currentId = _ref.read(currentDiverIdProvider);
    final repository = _ref.read(diverRepositoryProvider);

    String? diverId = currentId;

    // Validate that the current diver ID actually exists in the database.
    // This handles the case where the database was deleted/recreated but
    // SharedPreferences still has a stale diver ID.
    if (diverId != null) {
      final diver = await repository.getDiverById(diverId);
      if (diver == null) {
        // Stale ID - clear it and fall through to default diver
        diverId = null;
      }
    }

    // If no valid current diver ID, try to get default diver
    if (diverId == null) {
      final defaultDiver = await repository.getDefaultDiver();
      diverId = defaultDiver?.id;
    }

    if (!_isCurrentLoad(generation)) return;
    _validatedDiverId = diverId;
    await _loadSettings(generation);
  }

  Future<void> _loadSettings(int generation) async {
    // Some preferences are device-local (not per-diver), so they're read
    // straight from SharedPreferences rather than the per-diver settings
    // repository.
    final prefs = _ref.read(sharedPreferencesProvider);
    final hiddenHomeChips =
        prefs.getStringList(SettingsKeys.hiddenHomeChips)?.toSet() ??
        const <String>{};
    Set<String> hiddenHomeCards;
    try {
      hiddenHomeCards =
          prefs.getStringList(SettingsKeys.hiddenHomeCards)?.toSet() ??
          const <String>{};
    } catch (_) {
      // Corrupt pref types must never block the dashboard; fall back to
      // the default layout.
      hiddenHomeCards = const <String>{};
    }
    // Read one by one: a corrupt value in one key must not discard the
    // others, and must never block Home (it then starts from Balanced).
    List<String>? readList(String key) {
      try {
        return prefs.getStringList(key);
      } catch (_) {
        return null;
      }
    }

    final homePanelOrder = readList(SettingsKeys.homePanelOrder);
    final hiddenHomePanels = readList(SettingsKeys.hiddenHomePanels)?.toSet();
    final hiddenHomeKeyNumbers = readList(
      SettingsKeys.hiddenHomeKeyNumbers,
    )?.toSet();
    final homeQuickActionsPlaced = switch (prefs.get(
      SettingsKeys.homeQuickActionsPlaced,
    )) {
      final bool placed => placed,
      _ => false,
    };
    // Since v262 the pSCR ratio and "metrics follow viewport" are per-diver
    // (synced, issue #2948). These prefs are the store while no diver
    // exists, and the value a diver row that has never held one adopts.
    final pscrRatioPref = prefs.getDouble(SettingsKeys.pscrRatio);
    final followViewportPref = prefs.getBool(
      SettingsKeys.profileMetricsFollowViewport,
    );
    // The Time only zoom choice (v389, issue #5069) follows the same rule.
    final zoomTimeOnlyPref = prefs.getBool(SettingsKeys.profileZoomTimeOnly);
    // The marine life naming level (v456, issue #5844) too.
    final namingLevelPref = prefs.getString(SettingsKeys.marineLifeNamingLevel);
    final o2CellUnit = O2CellUnit.values.firstWhere(
      (u) => u.name == prefs.getString(SettingsKeys.o2CellUnit),
      orElse: () => O2CellUnit.ppO2,
    );
    final counterdiffusionShowAll =
        prefs.getBool(SettingsKeys.counterdiffusionShowAll) ?? false;
    final hapticFeedbackEnabled =
        prefs.getBool(SettingsKeys.hapticFeedbackEnabled) ?? true;
    final perdixOverlayEnabled =
        prefs.getBool(SettingsKeys.perdixOverlayEnabled) ?? false;
    final perdixOverlayX = prefs.getDouble(SettingsKeys.perdixOverlayX);
    final perdixOverlayY = prefs.getDouble(SettingsKeys.perdixOverlayY);
    // Since v151 the seascape appearance is per-diver (synced). The pref
    // is only the fallback store while no diver exists; with a diver it
    // is adopted once into a row that has never held a value, then
    // retired.
    final legacySeascapeRaw = prefs.getString(SettingsKeys.seascapeAppearance);
    final seascapeAppearance = SeascapeAppearance.decode(legacySeascapeRaw);

    final diverId = _validatedDiverId;
    if (diverId == null) {
      // No diver selected, use defaults
      _replaceBase(null);
      state = _withOwnChoices(const AppSettings()).copyWith(
        hiddenHomeChips: hiddenHomeChips,
        hiddenHomeCards: hiddenHomeCards,
        homePanelOrder: homePanelOrder,
        hiddenHomePanels: hiddenHomePanels,
        hiddenHomeKeyNumbers: hiddenHomeKeyNumbers,
        homeQuickActionsPlaced: homeQuickActionsPlaced,
        pscrRatio: pscrRatioPref ?? 100.0,
        profileMetricsFollowViewport: followViewportPref ?? false,
        profileZoomTimeOnly: zoomTimeOnlyPref ?? false,
        marineLifeNamingLevel: namingLevelPref,
        o2CellUnit: o2CellUnit,
        counterdiffusionShowAll: counterdiffusionShowAll,
        hapticFeedbackEnabled: hapticFeedbackEnabled,
        perdixOverlayEnabled: perdixOverlayEnabled,
        perdixOverlayX: perdixOverlayX,
        perdixOverlayY: perdixOverlayY,
        seascapeAppearance: seascapeAppearance,
      );
      _prefsAreStore = true;
      _landedGeneration = generation;
      if (!_readOnly) await _writeCachedTheme(prefs);
      return;
    }

    if (_leavesRowAlone) {
      // Read the row as it is: no adoption, no creation, no pref retired.
      final settings =
          await _repository.getSettingsForDiver(diverId) ?? const AppSettings();
      if (!_isCurrentLoad(generation)) return;
      _replaceBase(settings);
      state = _withOwnChoices(settings).copyWith(
        hiddenHomeChips: hiddenHomeChips,
        hiddenHomeCards: hiddenHomeCards,
        homePanelOrder: homePanelOrder,
        hiddenHomePanels: hiddenHomePanels,
        hiddenHomeKeyNumbers: hiddenHomeKeyNumbers,
        homeQuickActionsPlaced: homeQuickActionsPlaced,
        o2CellUnit: o2CellUnit,
        counterdiffusionShowAll: counterdiffusionShowAll,
        hapticFeedbackEnabled: hapticFeedbackEnabled,
        perdixOverlayEnabled: perdixOverlayEnabled,
        perdixOverlayX: perdixOverlayX,
        perdixOverlayY: perdixOverlayY,
      );
      _landedGeneration = generation;
      if (!_readOnly) await _writeCachedTheme(prefs);
      return;
    }

    // A row whose seascape column has never held a value (pre-v151, or
    // no row yet) adopts the legacy device-local pref exactly once.
    final adoptLegacySeascape =
        legacySeascapeRaw != null &&
        !(await _repository.hasSeascapeAppearance(diverId));

    // A row with no pSCR ratio or viewport choice yet (pre-v262, or a new
    // diver) adopts this device's pref, but only one that differs from the
    // default. Before v262 every save wrote both prefs, so a default-valued
    // one is no sign of a choice, and adopting it would stamp a fresh clock
    // that lets this device's default overwrite a value chosen on another.
    const defaults = AppSettings();
    final pscrRatioCandidate = pscrRatioPref != defaults.pscrRatio
        ? pscrRatioPref
        : null;
    final followViewportCandidate =
        followViewportPref != defaults.profileMetricsFollowViewport
        ? followViewportPref
        : null;
    final zoomTimeOnlyCandidate =
        zoomTimeOnlyPref != defaults.profileZoomTimeOnly
        ? zoomTimeOnlyPref
        : null;
    // The pref was written only when the diver picked a level, but the
    // default level is still not adopted: a forced write stamps the level's
    // clock, and then this device's default would beat a level chosen on
    // another device that upgraded first.
    final namingLevelCandidate = namingLevelPref != NamingLevel.byDefault.id
        ? namingLevelPref
        : null;
    // Nothing to adopt (no pref, or only defaults): skip the row read.
    final unset =
        pscrRatioCandidate == null &&
            followViewportCandidate == null &&
            zoomTimeOnlyCandidate == null &&
            namingLevelCandidate == null
        ? (
            pscrRatio: false,
            profileMetricsFollowViewport: false,
            profileZoomTimeOnly: false,
            marineLifeNamingLevel: false,
          )
        : await _repository.unsetAdoptableColumns(diverId);
    final adoptPscrRatio = unset.pscrRatio ? pscrRatioCandidate : null;
    final adoptFollowViewport = unset.profileMetricsFollowViewport
        ? followViewportCandidate
        : null;
    final adoptZoomTimeOnly = unset.profileZoomTimeOnly
        ? zoomTimeOnlyCandidate
        : null;
    final adoptNamingLevel = unset.marineLifeNamingLevel
        ? namingLevelCandidate
        : null;

    // Load settings from database
    final created = await _repository.getOrCreateSettingsForDiver(diverId);
    // Not _saveSettings: its diff cannot see a change in a null column. The
    // write only fills columns still null, so whenever one was attempted
    // re-read the row: a sync may have filled a column since [created] was
    // read, and then the write lands nothing but the row has still moved.
    final adopting =
        adoptPscrRatio != null ||
        adoptFollowViewport != null ||
        adoptZoomTimeOnly != null ||
        adoptNamingLevel != null;
    await _repository.adoptDeviceLocalValues(
      diverId,
      pscrRatio: adoptPscrRatio,
      profileMetricsFollowViewport: adoptFollowViewport,
      profileZoomTimeOnly: adoptZoomTimeOnly,
      marineLifeNamingLevel: adoptNamingLevel,
    );
    final settings = adopting
        ? await _repository.getSettingsForDiver(diverId) ?? created
        : created;
    // The notifier can be disposed while this read is in flight -- a
    // ProviderScope teardown (restartApp's soft restart, or the throwaway
    // container the post-restore safety sweep builds) tears down mid-load,
    // and assigning state after dispose throws. A diver switch can also
    // start a newer load while this read is in flight; that load may land
    // first, and this one must not then overwrite it with the previous
    // diver's settings (issue #2564).
    if (!_isCurrentLoad(generation)) return;
    _replaceBase(settings);
    state = settings.copyWith(
      hiddenHomeChips: hiddenHomeChips,
      hiddenHomeCards: hiddenHomeCards,
      homePanelOrder: homePanelOrder,
      hiddenHomePanels: hiddenHomePanels,
      hiddenHomeKeyNumbers: hiddenHomeKeyNumbers,
      homeQuickActionsPlaced: homeQuickActionsPlaced,
      o2CellUnit: o2CellUnit,
      counterdiffusionShowAll: counterdiffusionShowAll,
      hapticFeedbackEnabled: hapticFeedbackEnabled,
      perdixOverlayEnabled: perdixOverlayEnabled,
      perdixOverlayX: perdixOverlayX,
      perdixOverlayY: perdixOverlayY,
      seascapeAppearance: adoptLegacySeascape ? seascapeAppearance : null,
    );
    _landedGeneration = generation;
    if (adoptLegacySeascape) {
      // Write through immediately so the adopted value syncs.
      await _saveSettings();
    }
    if (legacySeascapeRaw != null) {
      // Retire the pref: the diver row is the source of truth now, and a
      // stale pref must never resurrect a value reset on another device.
      await prefs.remove(SettingsKeys.seascapeAppearance);
    }

    await _writeCachedTheme(prefs);

    // Schedule notifications with the loaded settings
    _scheduleNotificationsIfNeeded();
  }

  void _scheduleNotificationsIfNeeded() {
    // Use Future.microtask to avoid calling during build
    Future.microtask(() async {
      // The notifier can be disposed before this microtask runs -- a
      // short-lived ProviderContainer in a test, or a diver switch tearing
      // settings down mid-load. Reading `state` after dispose throws, so
      // check first and snapshot the value rather than reading it again
      // across the await below.
      if (!mounted) return;
      final loaded = state;
      if (!loaded.notificationsEnabled) return;

      final diverId = _validatedDiverId;
      final scheduler = NotificationScheduler();

      try {
        await scheduler.scheduleAll(settings: loaded, diverId: diverId);
      } catch (e) {
        // Log but don't rethrow - notification scheduling shouldn't block settings
        LoggerService.forClass(SettingsNotifier).error(
          'Failed to schedule notifications',
          error: e,
          stackTrace: StackTrace.current,
        );
      }
    });
  }

  /// Saves [state]: the device-local preferences, then the diver's row.
  ///
  /// [devicePrefs] false skips the preferences for a change that has none,
  /// such as how a list was left (issue #3748), saved on most list taps.
  Future<void> _saveSettings({bool devicePrefs = true}) async {
    if (_readOnly) return;
    // Taken before the first await: [state] can move on, and a diver switch
    // can start, while the writes below are out. The row write carries
    // exactly this change, to the diver it was made for.
    final diverId = _validatedDiverId;
    final next = state;
    final epoch = _baseEpoch;
    final baseAtStart = _persisted;
    final turn = _rowWriteTurn;
    final turnDone = Completer<void>();
    _rowWriteTurn = turnDone.future;
    try {
      final prefs = _ref.read(sharedPreferencesProvider);
      if (devicePrefs) {
        // Device-local preferences are always persisted to SharedPreferences,
        // independent of whether a diver is currently selected.
        await prefs.setStringList(
          SettingsKeys.hiddenHomeChips,
          state.hiddenHomeChips.toList()..sort(),
        );
        // Written only once set: absent keys are how the first run of the
        // new Home tells a fresh layout from a chosen one.
        final panelOrder = state.homePanelOrder;
        if (panelOrder != null) {
          await prefs.setStringList(SettingsKeys.homePanelOrder, panelOrder);
        }
        final hiddenPanels = state.hiddenHomePanels;
        if (hiddenPanels != null) {
          await prefs.setStringList(
            SettingsKeys.hiddenHomePanels,
            hiddenPanels.toList()..sort(),
          );
        }
        await prefs.setBool(
          SettingsKeys.homeQuickActionsPlaced,
          state.homeQuickActionsPlaced,
        );
        await prefs.setBool(
          SettingsKeys.hapticFeedbackEnabled,
          state.hapticFeedbackEnabled,
        );
        final hiddenTiles = state.hiddenHomeKeyNumbers;
        if (hiddenTiles != null) {
          await prefs.setStringList(
            SettingsKeys.hiddenHomeKeyNumbers,
            hiddenTiles.toList()..sort(),
          );
        }
        for (final MapEntry(:key, :value) in profileDevicePrefs(
          state,
        ).entries) {
          switch (value) {
            case final String v:
              await prefs.setString(key, v);
            case final bool v:
              await prefs.setBool(key, v);
            case final double v:
              await prefs.setDouble(key, v);
          }
        }
        await _writeCachedTheme(prefs);
      }

      if (_leavesRowAlone) return;
      if (diverId == null) {
        if (!devicePrefs) return;
        // No diver yet: these prefs are the pSCR ratio's and viewport
        // choice's only store; a diver row adopts them on load (v262).
        if (_prefsAreStore) {
          await prefs.setDouble(SettingsKeys.pscrRatio, state.pscrRatio);
          await prefs.setBool(
            SettingsKeys.profileMetricsFollowViewport,
            state.profileMetricsFollowViewport,
          );
          await prefs.setBool(
            SettingsKeys.profileZoomTimeOnly,
            state.profileZoomTimeOnly,
          );
          final namingLevel = state.marineLifeNamingLevel;
          if (namingLevel != null) {
            await prefs.setString(
              SettingsKeys.marineLifeNamingLevel,
              namingLevel,
            );
          }
        }
        // No diver yet: the device-local pref is the seascape knobs' only
        // store; it is adopted into the diver row and retired on the first
        // load with a diver (see _loadSettings).
        await prefs.setString(
          SettingsKeys.seascapeAppearance,
          state.seascapeAppearance.encode(),
        );
        return;
      }
      await turn;
      // Earlier saves have finished, so [_persisted] is what the row holds,
      // and diffing against it also retries a change whose write failed.
      // When a load or sync replaced it since this change was made, [next]
      // was built on [baseAtStart] instead.
      final sameBase = epoch == _baseEpoch;
      final previous = sameBase ? _persisted : baseAtStart;
      // No load had landed for this diver: [state] held the defaults, or
      // the previous diver's settings mid-switch, and the load replaces
      // them. Writing them would overwrite the diver's stored row.
      if (previous == null) return;
      await _repository.updateSettingsForDiver(
        diverId,
        next,
        previous: previous,
      );
      if (sameBase && epoch == _baseEpoch) _persisted = next;
    } finally {
      // Never before the saves ahead of this one, even when this one
      // returned or failed before its turn: a later save must not overtake
      // an earlier write still out.
      unawaited(turn.then((_) => turnDone.complete()));
    }
  }

  void _replaceBase(AppSettings? row) {
    _persisted = row;
    _baseEpoch++;
  }

  /// Adopts the current diver's row when it no longer holds what this
  /// notifier last read or stored there, which means a sync applied another
  /// device's change (issue #2946). This notifier's own writes leave the row
  /// matching [_persisted] and change nothing.
  Future<void> _reloadFromStorage() async {
    while (true) {
      // Waits for the saves started so far: until one lands the row lacks
      // its change, and adopting the row would undo the edit [state] holds.
      final turn = _rowWriteTurn;
      await turn;
      final diverId = _validatedDiverId;
      final base = _persisted;
      // Until a load lands there is nothing to compare, and that load reads
      // the row itself.
      if (!mounted || diverId == null || base == null) return;
      final generation = _loadGeneration;
      final stored = await _repository.getSettingsForDiver(diverId);
      if (stored == null || !_isCurrentLoad(generation)) return;
      // A save started during the read, and the row read may predate it.
      if (!identical(turn, _rowWriteTurn) || !identical(base, _persisted)) {
        continue;
      }
      if (DiverSettingsRepository.storesSameSettings(stored, base)) return;
      _replaceBase(stored);
      state = _withDeviceLocalPrefs(_withOwnChoices(stored));
      // A read-only notifier (a desktop pop-out, issue #5078) only shows the
      // change: the cached theme and the notifications are the main window's.
      if (_readOnly) return;
      await _writeCachedTheme(_ref.read(sharedPreferencesProvider));
      if (_leavesRowAlone) return;
      _scheduleNotificationsIfNeeded();
      return;
    }
  }

  @override
  void dispose() {
    _storageChanges?.cancel();
    super.dispose();
  }

  /// Mirrors the effective theme into SharedPreferences so the startup splash
  /// and setup wizard (which render before the database opens) can resolve
  /// both halves of it. See [resolveStartupBrightness] for the mode and
  /// [resolveStartupThemePreset] for the preset.
  Future<void> _writeCachedTheme(SharedPreferences prefs) async {
    await prefs.setString(
      cachedThemeModeKey,
      cachedThemeModeValue(state.themeMode),
    );
    // Mirrored raw, not normalised through AppThemeRegistry. Normalising on
    // write would be lossy in the one case that matters: a database written
    // by a beta build can name a preset this build does not ship, and the
    // splash renders before hydration, so a build that ships that preset
    // again would meet a default already burned into the mirror. Reading is
    // where an unknown id is resolved; see [resolveStartupThemePreset].
    await prefs.setString(cachedThemePresetKey, state.themePresetId);
  }

  /// The last change still waiting in [_update] to apply, or null when none
  /// is. Each waiting change applies after the one before it, and a change
  /// made while any waits joins the queue rather than applying at once, so
  /// changes apply in the order they were made.
  Future<void>? _queuedChange;

  /// Applies [change] to the settings and saves the result. Every setter
  /// changes the settings through this.
  ///
  /// Until the current diver's settings have loaded, [state] holds the
  /// defaults (or, after a diver switch, the previous diver's settings), and
  /// the load replaces it whole when it lands. A change applied before then
  /// would be saved to no row and then overwritten, losing the diver's
  /// choice (issue #4449). So until the load lands this waits for
  /// [settingsLoaded] and applies [change] to the settings it left, which
  /// also lets a change worked out from the current settings (a set gaining
  /// an entry) build on the diver's rather than on the defaults. A failed
  /// load is already logged where it started and leaves the defaults, so the
  /// change applies on top of them. Once the load has landed, and no earlier
  /// change is still waiting, the change applies at once, before this
  /// returns.
  ///
  /// [change] returning its argument itself means there is nothing to
  /// change, and nothing is saved. [devicePrefs] is passed to
  /// [_saveSettings].
  Future<void> _update(
    AppSettings Function(AppSettings current) change, {
    bool devicePrefs = true,
  }) async {
    // Runs synchronously up to the save's first await, so [state] holds the
    // change, and the save has taken its turn, by the time it returns.
    Future<void> apply() async {
      // Disposed (a soft restart tears the scope down): nothing to change.
      if (!mounted) return;
      final current = state;
      final next = change(current);
      if (identical(next, current)) return;
      state = next;
      if (ViewOnlyMode.instance.isActive) await _overlay.keep(current, next);
      await _saveSettings(devicePrefs: devicePrefs);
    }

    final before = _queuedChange;
    if (before == null && _landedGeneration == _loadGeneration) {
      return apply();
    }
    final applied = Completer<void>();
    final ticket = applied.future;
    _queuedChange = ticket;
    Future<void> saving;
    try {
      if (before != null) await before;
      try {
        await settingsLoaded;
      } catch (_) {
        // Already logged by the load; the defaults are the fallback.
      }
      saving = apply();
    } finally {
      if (identical(_queuedChange, ticket)) _queuedChange = null;
      applied.complete();
    }
    await saving;
  }

  Future<void> setDepthUnit(DepthUnit unit) =>
      _update((s) => s.copyWith(depthUnit: unit));

  Future<void> setTemperatureUnit(TemperatureUnit unit) =>
      _update((s) => s.copyWith(temperatureUnit: unit));

  Future<void> setPressureUnit(PressureUnit unit) => _update(
    (s) => s.copyWith(
      pressureUnit: unit,
      plannerReservePressure: _plannerReserveFor(s, unit),
    ),
  );

  /// The planner reserve-pressure default when [settings] switch to [unit]
  /// (issue #3552): a reserve still on a unit's convention (50 bar, or 500 psi)
  /// moves to [unit]'s convention, as every new plan's reserve did before
  /// it became a Setting, so a diver who picks psi after the row was
  /// created gets 500 psi rather than 725. A reserve the diver set to any
  /// other value is kept.
  static double _plannerReserveFor(AppSettings settings, PressureUnit unit) {
    // The reserve follows the library in view only; the unit does not.
    if (ViewOnlyMode.instance.isActive) return settings.plannerReservePressure;
    const metric = 50.0;
    final imperial = PressureUnit.psi.convert(500, PressureUnit.bar);
    final current = settings.plannerReservePressure;
    final onConvention =
        (current - metric).abs() < 0.01 || (current - imperial).abs() < 0.01;
    if (!onConvention) return current;
    return unit == PressureUnit.psi ? imperial : metric;
  }

  Future<void> setVolumeUnit(VolumeUnit unit) =>
      _update((s) => s.copyWith(volumeUnit: unit));

  Future<void> setWeightUnit(WeightUnit unit) =>
      _update((s) => s.copyWith(weightUnit: unit));

  Future<void> setGasConsumptionDisplay(GasConsumptionDisplay display) =>
      _update((s) => s.copyWith(gasConsumptionDisplay: display));

  Future<void> setGasModel(GasModel model) =>
      _update((s) => s.copyWith(gasModel: model));

  Future<void> setDefaultPlannerWaterType(PlannerWaterType type) =>
      _update((s) => s.copyWith(defaultPlannerWaterType: type));

  Future<void> setDefaultCurrency(String currencyCode) => _update(
    (s) => s.copyWith(defaultCurrency: currencyCode.trim().toUpperCase()),
  );

  /// Sets the currencies listed first in every currency picker (issue
  /// #4997), normalised and in the given order.
  Future<void> setPreferredCurrencyCodes(List<String> codes) => _update(
    (s) => s.copyWith(
      preferredCurrencyCodes: List.unmodifiable(
        normalizePreferredCurrencyCodes(codes),
      ),
    ),
  );

  /// Sets the visibility calibration for [waterType] (issue #5212).
  ///
  /// Custom thresholds are retained even while a named preset is active, so
  /// switching away and back restores them; [VisibilityScale.forPreset]
  /// ignores them unless the preset is custom.
  ///
  /// A null [preset] is "Same as salt", which only fresh and brackish
  /// water have: the salt scale is what the others fall back to.
  Future<void> setVisibilityScale({
    WaterType waterType = WaterType.salt,
    required VisibilityScalePreset? preset,
    double? excellentM,
    double? goodM,
    double? moderateM,
  }) {
    // Checked here, before the save is queued, so a bad call fails at once.
    _checkVisibilityScalePreset(waterType, preset);
    return _update(
      (s) => s.withVisibilityScale(
        waterType: waterType,
        preset: preset,
        excellentM: excellentM,
        goodM: goodM,
        moderateM: moderateM,
      ),
    );
  }

  Future<void> setCoordinateFormat(CoordinateFormat format) =>
      _update((s) => s.copyWith(coordinateFormat: format));

  Future<void> setAltitudeUnit(AltitudeUnit unit) =>
      _update((s) => s.copyWith(altitudeUnit: unit));

  Future<void> setDistanceUnit(DistanceUnit unit) =>
      _update((s) => s.copyWith(distanceUnit: unit));

  Future<void> setTimeFormat(TimeFormat format) =>
      _update((s) => s.copyWith(timeFormat: format));

  Future<void> setDateFormat(DateFormatPreference format) =>
      _update((s) => s.copyWith(dateFormat: format));

  Future<void> setFirstDayOfWeek(FirstDayOfWeek day) =>
      _update((s) => s.copyWith(firstDayOfWeek: day));

  Future<void> setThemeMode(ThemeMode mode) =>
      _update((s) => s.copyWith(themeMode: mode));

  Future<void> setThemePresetId(String presetId) =>
      _update((s) => s.copyWith(themePresetId: presetId));

  Future<void> setAccentNavIcons(bool value) =>
      _update((s) => s.copyWith(accentNavIcons: value));

  Future<void> setAccentSectionHeaders(bool value) =>
      _update((s) => s.copyWith(accentSectionHeaders: value));

  Future<void> setAccentListIcons(bool value) =>
      _update((s) => s.copyWith(accentListIcons: value));

  Future<void> setLocale(String locale) =>
      _update((s) => s.copyWith(locale: locale));

  Future<void> setPlaceNameLanguage(String code) => _update(
    (s) => s.copyWith(placeNameLanguage: PlaceNameLanguage.normalize(code)),
  );

  Future<void> setDefaultDiveType(String diveType) =>
      _update((s) => s.copyWith(defaultDiveType: diveType));

  Future<void> setDefaultTankVolume(double volume) =>
      _update((s) => s.copyWith(defaultTankVolume: volume));

  /// Lowest and highest default start pressure, in bar.
  static const double defaultStartPressureMin = 1;
  static const double defaultStartPressureMax = 400;

  /// Bar. Clamped to [defaultStartPressureMin]..[defaultStartPressureMax];
  /// a non-finite value is ignored.
  Future<void> setDefaultStartPressure(double pressure) async {
    if (!pressure.isFinite) return;
    await _update(
      (s) => s.copyWith(
        defaultStartPressure: pressure.clamp(
          defaultStartPressureMin,
          defaultStartPressureMax,
        ),
      ),
    );
  }

  /// Also shows [presetName] again if it was hidden: the default preset is
  /// always offered in the pickers (issue #2305). The outgoing default is
  /// dropped from the hidden set too, since a stale entry for it (a synced
  /// row can carry one) would otherwise hide it the moment it stops being
  /// the default, without the diver ever having switched it off.
  Future<void> setDefaultTankPreset(String? presetName) => _update((s) {
    final hidden = s.hiddenTankPresetIds;
    final previous = s.defaultTankPreset;
    final touchesHidden =
        hidden.contains(presetName) || hidden.contains(previous);
    return s.copyWith(
      defaultTankPreset: presetName,
      clearDefaultTankPreset: presetName == null,
      hiddenTankPresetIds: touchesHidden
          ? {
              for (final name in hidden)
                if (name != presetName && name != previous) name,
            }
          : null,
    );
  });

  /// Hides or shows a built-in tank preset in the pickers (issue #2305).
  /// The current default preset cannot be hidden, so hiding it is a no-op.
  Future<void> setTankPresetHidden(String presetName, bool hidden) =>
      _update((s) {
        if (hidden && presetName == s.defaultTankPreset) return s;
        final ids = {...s.hiddenTankPresetIds};
        if (hidden) {
          ids.add(presetName);
        } else {
          ids.remove(presetName);
        }
        return s.copyWith(hiddenTankPresetIds: ids);
      });

  /// Hides or shows a built-in entry of [catalog] in the pickers (issue
  /// #401). The Manage pages still list it, and records that use it keep it.
  Future<void> setBuiltInHidden(
    BuiltInCatalog catalog,
    String id,
    bool hidden,
  ) => _update((s) {
    final next = withBuiltInHidden(s.hiddenBuiltInIds, catalog, id, hidden);
    if (identical(next, s.hiddenBuiltInIds)) return s;
    return s.copyWith(hiddenBuiltInIds: next);
  });

  /// Stars or unstars a dive type, which lists it first in the dive type
  /// pickers (issue #4413).
  Future<void> setDiveTypeFavourite(String id, bool favourite) => _update((s) {
    final next = withDiveTypeFavourite(s.favouriteDiveTypeIds, id, favourite);
    if (identical(next, s.favouriteDiveTypeIds)) return s;
    return s.copyWith(favouriteDiveTypeIds: next);
  });

  /// Sets this diver's own order of dive types (issue #5418), as dive type
  /// ids in order.
  Future<void> setDiveTypeOrder(List<String> ids) {
    final copy = List<String>.unmodifiable(ids);
    return _update((s) => s.copyWith(diveTypeOrder: copy));
  }

  /// Returns the dive types to alphabetical order (issue #5418).
  Future<void> resetDiveTypeOrder() =>
      _update((s) => s.copyWith(clearDiveTypeOrder: true));

  /// Sets this diver's own order of dive roles (issue #5581), as dive role
  /// ids in order.
  Future<void> setDiveRoleOrder(List<String> ids) {
    final copy = List<String>.unmodifiable(ids);
    return _update((s) => s.copyWith(diveRoleOrder: copy));
  }

  /// Returns the dive roles to their default order (issue #5581).
  Future<void> resetDiveRoleOrder() =>
      _update((s) => s.copyWith(clearDiveRoleOrder: true));

  Future<void> setApplyDefaultTankToImports(bool value) =>
      _update((s) => s.copyWith(applyDefaultTankToImports: value));

  Future<void> setSuggestRegulatorFromLastDive(bool value) =>
      _update((s) => s.copyWith(suggestRegulatorFromLastDive: value));

  // Decompression & Safety setters

  Future<void> setGfLow(int value) async {
    final clamped = value.clamp(0, 100);
    await _update((s) => s.copyWith(gfLow: clamped));
  }

  Future<void> setGfHigh(int value) async {
    final clamped = value.clamp(0, 100);
    await _update((s) => s.copyWith(gfHigh: clamped));
  }

  /// Set both gradient factors at once
  Future<void> setGradientFactors(int low, int high) async {
    final clampedLow = low.clamp(0, 100);
    final clampedHigh = high.clamp(clampedLow, 100);
    await _update((s) => s.copyWith(gfLow: clampedLow, gfHigh: clampedHigh));
  }

  /// Set the bailout's gradient factors (issue #5924) in one write: whether
  /// it has its own, and the pair, kept while off so switching back on
  /// restores it.
  Future<void> setPlannerBailoutGradientFactors({
    required bool enabled,
    required int low,
    required int high,
  }) {
    // The floor at the normal GF low is applied on reading
    // ([AppSettings.plannerBailoutGf]), so the diver's own pair survives it.
    final clampedLow = low.clamp(1, 100);
    return _update(
      (s) => s.copyWith(
        plannerBailoutGfEnabled: enabled,
        plannerBailoutGfLow: clampedLow,
        plannerBailoutGfHigh: high.clamp(clampedLow, 100),
      ),
    );
  }

  /// Selectable range for the working ppO2, matching the settings picker.
  static const double ppO2WorkingMin = 1.2;

  /// Selectable range for the maximum (deco/contingency) ppO2, matching the
  /// settings picker. Both ceilings share the same upper bound.
  static const double ppO2MaxMin = 1.4;
  static const double ppO2Ceiling = 1.6;

  Future<void> setPpO2MaxWorking(double value) async {
    final clampedWorking = value.clamp(ppO2WorkingMin, ppO2Ceiling);
    // Hold deco >= working, the same invariant [setPpO2Limits] keeps: a
    // working ceiling raised past the current deco ceiling carries deco up
    // with it, so the pair can never express "critical below warning".
    await _update(
      (s) => s.copyWith(
        ppO2MaxWorking: clampedWorking,
        ppO2MaxDeco: s.ppO2MaxDeco < clampedWorking
            ? clampedWorking
            : s.ppO2MaxDeco,
      ),
    );
  }

  Future<void> setPpO2MaxDeco(double value) async {
    final clampedDeco = value.clamp(ppO2MaxMin, ppO2Ceiling);
    // Hold working <= deco: a deco ceiling lowered below the current working
    // ceiling pulls working down with it. clampedDeco is >= ppO2MaxMin (1.4),
    // itself above ppO2WorkingMin (1.2), so working stays on the grid.
    await _update(
      (s) => s.copyWith(
        ppO2MaxWorking: s.ppO2MaxWorking > clampedDeco
            ? clampedDeco
            : s.ppO2MaxWorking,
        ppO2MaxDeco: clampedDeco,
      ),
    );
  }

  /// Set both ppO2 ceilings at once, holding deco >= working, in a single
  /// persisted write. Both are clamped to the picker's selectable range.
  Future<void> setPpO2Limits(double working, double max) async {
    final clampedWorking = working.clamp(ppO2WorkingMin, ppO2Ceiling);
    final clampedMax = max
        .clamp(ppO2MaxMin, ppO2Ceiling)
        .clamp(clampedWorking, ppO2Ceiling);
    await _update(
      (s) =>
          s.copyWith(ppO2MaxWorking: clampedWorking, ppO2MaxDeco: clampedMax),
    );
  }

  /// Per-O2-band deco ppO2 limits (issue #3580): a wider range than the
  /// [ppO2MaxDeco] ceiling alone, in 0.1 bar steps down to [ppO2WorkingMin]
  /// rather than [ppO2MaxMin]. Each band is independent: unlike
  /// [setPpO2Limits], there is no enforced ordering between them.
  static const double ppO2DecoBandStep = 0.1;

  /// [value] snapped to the grid of [step]: divides by the step count per
  /// unit rather than multiplying by [step], so a grid point is the exact
  /// nearest double (1.4, not 1.4000000000000001).
  static double onStepGrid(double value, double step) =>
      (value / step).round() / (1 / step);

  /// [value] rounded DOWN onto the grid of [step], for a limit seeded from
  /// another one: the seed is never more permissive than its source. The
  /// 1e-9 keeps a value float noise put just under a grid line on it.
  static double onStepGridFloor(double value, double step) =>
      (value / step + 1e-9).floorToDouble() / (1 / step);

  /// [ppO2DecoBandOnGrid], rounding down instead of to the nearest step.
  static double ppO2DecoBandFloorOnGrid(double value) => onStepGridFloor(
    value.clamp(ppO2WorkingMin, ppO2Ceiling),
    ppO2DecoBandStep,
  );

  /// [value] clamped to [ppO2WorkingMin]..[ppO2Ceiling] and snapped to the
  /// [ppO2DecoBandStep] grid.
  static double ppO2DecoBandOnGrid(double value) =>
      onStepGrid(value.clamp(ppO2WorkingMin, ppO2Ceiling), ppO2DecoBandStep);

  /// Explicit MOD for 100% O2 (issue #3580): 3-9 m in 0.5 m steps.
  static const double maxO2DepthMin = 3.0;
  static const double maxO2DepthMax = 9.0;
  static const double maxO2DepthStep = 0.5;

  /// [value] clamped to [maxO2DepthMin]..[maxO2DepthMax] and snapped to the
  /// [maxO2DepthStep] grid.
  static double maxO2DepthOnGrid(double value) =>
      onStepGrid(value.clamp(maxO2DepthMin, maxO2DepthMax), maxO2DepthStep);

  /// [maxO2DepthOnGrid], rounding down instead of to the nearest step.
  static double maxO2DepthFloorOnGrid(double value) => onStepGridFloor(
    value.clamp(maxO2DepthMin, maxO2DepthMax),
    maxO2DepthStep,
  );

  /// Set both optional deco layers at once, in a single persisted write
  /// (issue #3580): the per-O2-band toggle/values and the explicit-100%-O2-
  /// depth toggle/value. Mirrors [setPpO2Limits]/[setGradientFactors],
  /// which batch their pair of related values the same way.
  Future<void> setPpO2DecoBandsConfig({
    required bool bandsEnabled,
    required double band1,
    required double band2,
    required double band3,
    required bool maxO2DepthEnabled,
    required double maxO2DepthMeters,
  }) => _update(
    (s) => s.copyWith(
      ppO2DecoBandsEnabled: bandsEnabled,
      ppO2DecoBand1: ppO2DecoBandOnGrid(band1),
      ppO2DecoBand2: ppO2DecoBandOnGrid(band2),
      ppO2DecoBand3: ppO2DecoBandOnGrid(band3),
      maxO2DepthEnabled: maxO2DepthEnabled,
      maxO2DepthMeters: maxO2DepthOnGrid(maxO2DepthMeters),
    ),
  );

  /// Selectable range of the CCR ppO2 limits (issue #2342), on a 0.1 bar
  /// grid like the OC limits.
  static const double ccrPpO2Min = 0.5;
  static const double ccrPpO2Max = 1.6;

  /// [value] clamped to the CCR range and snapped to its 0.1 bar grid.
  static double ccrPpO2OnGrid(double value) =>
      (value.clamp(ccrPpO2Min, ccrPpO2Max) * 10).round() / 10;

  /// Range of the setpoint switch depth slider (issue #3793), in meters. A
  /// value outside it is typed into the number field.
  static const double ccrSwitchDepthSliderMin = 3.0;
  static const double ccrSwitchDepthSliderMax = 30.0;

  /// Range of the setpoint switch depth the number field accepts, in meters.
  static const double ccrSwitchDepthInputMin = 0.0;
  static const double ccrSwitchDepthInputMax = 100.0;

  /// [value] clamped to the input range and rounded to the millimeter. Not
  /// to 0.1 m: a depth typed in feet must survive the round trip (30 ft is
  /// 9.144 m, which a 0.1 m grid turns into 29.9 ft).
  static double ccrSwitchDepthOnGrid(double value) =>
      (value.clamp(ccrSwitchDepthInputMin, ccrSwitchDepthInputMax) * 1000)
          .round() /
      1000;

  /// Set the CCR ppO2 limits in one persisted write. Each is put on the
  /// [ccrPpO2Min]..[ccrPpO2Max] 0.1 bar grid, and the high setpoint is held
  /// at or above the low one, the same "never inverted" rule
  /// [setPpO2Limits] keeps. A [setpointSwitchDepth] of null keeps the stored
  /// switch depth; otherwise it goes through [ccrSwitchDepthOnGrid].
  Future<void> setCcrPpO2Limits({
    required double setpointLow,
    required double setpointHigh,
    required double diluentModPpO2,
    double? setpointSwitchDepth,
  }) async {
    final low = ccrPpO2OnGrid(setpointLow);
    final high = ccrPpO2OnGrid(setpointHigh);
    await _update(
      (s) => s.copyWith(
        ccrSetpointLow: low,
        ccrSetpointHigh: high < low ? low : high,
        ccrSetpointSwitchDepth: setpointSwitchDepth == null
            ? null
            : ccrSwitchDepthOnGrid(setpointSwitchDepth),
        ccrDiluentModPpO2: ccrPpO2OnGrid(diluentModPpO2),
      ),
    );
  }

  /// The diver's default ascent setpoint stages (issue #5923), each
  /// setpoint on the [ccrPpO2Min]..[ccrPpO2Max] 0.1 bar grid and each depth
  /// on the switch depth's millimeter grid, deepest first.
  Future<void> setCcrAscentSetpointStages(List<SetpointStage> stages) async {
    final onGrid = ccrAscentStagesOnGrid(stages);
    await _update((s) => s.copyWith(ccrAscentSetpointStages: onGrid));
  }

  /// [stages] on the grids the Settings store: each setpoint on the
  /// [ccrPpO2Min]..[ccrPpO2Max] 0.1 bar grid, each depth on the switch
  /// depth's millimeter grid, deepest first, one per depth.
  static List<SetpointStage> ccrAscentStagesOnGrid(
    List<SetpointStage> stages,
  ) => SetpointStage.normalize([
    for (final stage in stages)
      SetpointStage(
        depthMeters: ccrSwitchDepthOnGrid(stage.depthMeters),
        setpointBar: ccrPpO2OnGrid(stage.setpointBar),
      ),
  ]);

  Future<void> setCnsWarningThreshold(int value) async {
    final clamped = value.clamp(50, 100);
    await _update((s) => s.copyWith(cnsWarningThreshold: clamped));
  }

  /// Lowest and highest warning ascent rate, in m/min.
  static const double ascentRateWarningMin = 3.0;
  static const double ascentRateWarningMax = 18.0;

  /// Lowest and highest critical ascent rate, in m/min.
  static const double ascentRateCriticalMin = 6.0;
  static const double ascentRateCriticalMax = 20.0;

  /// Sets the profile's ascent-rate colour thresholds together, in m/min.
  ///
  /// One call rather than one per threshold because the pair has to stay
  /// ordered: a critical rate below the warning rate would leave the orange
  /// band empty. Critical is raised to warning when it falls below it.
  Future<void> setAscentRateThresholds({
    required double warning,
    required double critical,
  }) async {
    final w = warning.clamp(ascentRateWarningMin, ascentRateWarningMax);
    final c = critical.clamp(ascentRateCriticalMin, ascentRateCriticalMax);
    await _update(
      (s) =>
          s.copyWith(ascentRateWarning: w, ascentRateCritical: c < w ? w : c),
    );
  }

  Future<void> setShowCeilingOnProfile(bool value) =>
      _update((s) => s.copyWith(showCeilingOnProfile: value));

  Future<void> setShowDecoStopsOnProfile(bool value) =>
      _update((s) => s.copyWith(showDecoStopsOnProfile: value));

  Future<void> setSafetyReviewEnabled(bool value) =>
      _update((s) => s.copyWith(safetyReviewEnabled: value));

  Future<void> setColdWaterThresholdC(double value) =>
      _commitThreshold((s) => s.copyWith(coldWaterThresholdC: value));

  /// A negative depth line would count every dive with a depth as deep.
  Future<void> setDeepDiveThresholdM(double value) => _commitThreshold(
    (s) => s.copyWith(deepDiveThresholdM: value < 0 ? 0.0 : value),
  );

  /// An O2 fraction outside 0 to 100 percent is not a mix that exists.
  Future<void> setHighO2ThresholdPercent(double value) => _commitThreshold(
    (s) =>
        s.copyWith(highO2ThresholdPercent: value.clamp(0.0, 100.0).toDouble()),
  );

  /// Applies a threshold change and persists it, restoring the previous
  /// state when the write fails so the editing page's error and retry match
  /// what storage actually holds.
  ///
  /// Only while [state] is still the change that failed: a change made
  /// while the write was out was built on it, and its own save retries the
  /// failed column, so restoring then would drop that later change.
  Future<void> _commitThreshold(
    AppSettings Function(AppSettings current) change,
  ) async {
    AppSettings? previous;
    AppSettings? attempted;
    try {
      await _update((s) {
        previous = s;
        return attempted = change(s);
      });
    } catch (_) {
      final restore = previous;
      if (restore != null && mounted && identical(state, attempted)) {
        state = restore;
      }
      rethrow;
    }
  }

  /// [values] with [value] in it when [present], and without it otherwise.
  static Set<String> _withMember(
    Set<String> values,
    String value,
    bool present,
  ) => present ? {...values, value} : values.difference({value});

  /// Show or hide one home gauge-strip chip type (id = HomeChipType.name).
  Future<void> setHomeChipEnabled(String chipId, bool enabled) => _update(
    (s) => s.copyWith(
      hiddenHomeChips: _withMember(s.hiddenHomeChips, chipId, !enabled),
    ),
  );

  /// Persist the whole Home panel layout (HomePanelType.name values).
  /// [order] holds every panel; [hidden] the ones switched off.
  Future<void> setHomePanelLayout({
    required List<String> order,
    required Set<String> hidden,
  }) {
    // Copied now: the change may wait for the load.
    final orderCopy = List<String>.unmodifiable(order);
    final hiddenCopy = Set<String>.unmodifiable(hidden);
    // A saved layout is the diver's own: Quick Actions is where they put
    // it, so Home stops placing it for them.
    return _update(
      (s) => s.copyWith(
        homePanelOrder: orderCopy,
        hiddenHomePanels: hiddenCopy,
        homeQuickActionsPlaced: true,
      ),
    );
  }

  /// Persist the key number tiles switched off (HomeKeyNumber.name values).
  Future<void> setHiddenHomeKeyNumbers(Set<String> hidden) {
    final copy = Set<String>.unmodifiable(hidden);
    return _update((s) => s.copyWith(hiddenHomeKeyNumbers: copy));
  }

  Future<void> setSafetyRuleEnabled(SafetyRuleId rule, bool enabled) => _update(
    (s) => s.copyWith(
      safetyReviewDisabledRules: _withMember(
        s.safetyReviewDisabledRules,
        rule.dbValue,
        !enabled,
      ),
    ),
  );

  Future<void> setConditionEngineEnabled(bool value) =>
      _update((s) => s.copyWith(conditionEngineEnabled: value));

  Future<void> setConditionRuleEnabled(ConditionRuleId rule, bool enabled) =>
      _update(
        (s) => s.copyWith(
          conditionDisabledRules: _withMember(
            s.conditionDisabledRules,
            rule.dbValue,
            !enabled,
          ),
        ),
      );

  /// Mutes or unmutes one Insights observation rule (#2381), keeping any
  /// rule ids this build does not know.
  Future<void> setObservationRuleMuted(ObservationRuleId rule, bool muted) =>
      _update(
        (s) => s.copyWith(
          insightsMutedObservationRules: _withMember(
            s.insightsMutedObservationRules,
            rule.dbValue,
            muted,
          ),
        ),
      );

  Future<void> setNoFlyPreset(NoFlyPreset preset) =>
      _update((s) => s.copyWith(noFlyPreset: preset));

  Future<void> setChamberHidden(String chamberId, bool hidden) => _update(
    (s) => s.copyWith(
      hiddenChamberIds: _withMember(s.hiddenChamberIds, chamberId, hidden),
    ),
  );

  Future<void> setEmergencyRegion(String? countryCode) => _update(
    (s) => countryCode == null
        ? s.copyWith(clearEmergencyRegion: true)
        : s.copyWith(emergencyRegion: countryCode),
  );

  Future<void> setShowAscentRateColors(bool value) =>
      _update((s) => s.copyWith(showAscentRateColors: value));

  Future<void> setShowNdlOnProfile(bool value) =>
      _update((s) => s.copyWith(showNdlOnProfile: value));

  Future<void> setLastStopDepth(double value) async {
    final clamped = value.clamp(3.0, 6.0);
    await _update((s) => s.copyWith(lastStopDepth: clamped));
  }

  // Planner Setup-accordion global defaults (issue #3552). The rates clamp
  // to the same band the Setup accordion's per-plan rate fields accept
  // ([kPlannerRateMinMetersPerMinute]..[kPlannerRateMaxMetersPerMinute]),
  // since every plan that leaves a rate unset computes with this value.

  static double _clampRate(double value) => value.clamp(
    kPlannerRateMinMetersPerMinute,
    kPlannerRateMaxMetersPerMinute,
  );

  Future<void> setPlannerDescentRate(double value) =>
      _update((s) => s.copyWith(plannerDescentRate: _clampRate(value)));

  Future<void> setPlannerAscentRate(double value) =>
      _update((s) => s.copyWith(plannerAscentRate: _clampRate(value)));

  Future<void> setPlannerIntermediateAscentRate(double value) => _update(
    (s) => s.copyWith(plannerIntermediateAscentRate: _clampRate(value)),
  );

  Future<void> setPlannerShallowAscentRate(double value) =>
      _update((s) => s.copyWith(plannerShallowAscentRate: _clampRate(value)));

  Future<void> setPlannerFinalAscentRate(double value) =>
      _update((s) => s.copyWith(plannerFinalAscentRate: _clampRate(value)));

  Future<void> setPlannerGasSwitchStopSeconds(int value) =>
      _update((s) => s.copyWith(plannerGasSwitchStopSeconds: value));

  Future<void> setPlannerSacBottom(double value) =>
      _update((s) => s.copyWith(plannerSacBottom: value));

  Future<void> setPlannerSacDeco(double value) =>
      _update((s) => s.copyWith(plannerSacDeco: value));

  Future<void> setPlannerSacStressedFactor(double value) =>
      _update((s) => s.copyWith(plannerSacStressedFactor: value));

  Future<void> setPlannerBuddyFactor(double value) =>
      _update((s) => s.copyWith(plannerBuddyFactor: value));

  /// Hypercapnia-bailout phase (issue #3743): an RMV factor of 1-10x bottom
  /// RMV in 0.5 steps, held for 1-15 minutes.
  static const double plannerHypercapniaFactorMin = 1.0;
  static const double plannerHypercapniaFactorMax = 10.0;
  static const double plannerHypercapniaFactorStep = 0.5;
  static const int plannerHypercapniaMinutesMin = 1;
  static const int plannerHypercapniaMinutesMax = 15;

  /// Set the hypercapnia-bailout toggle/factor/duration at once, in a
  /// single persisted write (issue #3743), mirroring
  /// [setPpO2DecoBandsConfig]'s shape, including its clamping and snapping.
  Future<void> setPlannerHypercapniaConfig({
    required bool enabled,
    required double factor,
    required int minutes,
  }) => _update(
    (s) => s.copyWith(
      plannerHypercapniaEnabled: enabled,
      plannerHypercapniaFactor: onStepGrid(
        factor.clamp(plannerHypercapniaFactorMin, plannerHypercapniaFactorMax),
        plannerHypercapniaFactorStep,
      ),
      plannerHypercapniaMinutes: minutes.clamp(
        plannerHypercapniaMinutesMin,
        plannerHypercapniaMinutesMax,
      ),
    ),
  );

  Future<void> setPlannerProblemSolvingMinutes(int value) =>
      _update((s) => s.copyWith(plannerProblemSolvingMinutes: value));

  Future<void> setPlannerBestMixEndMeters(double value) =>
      _update((s) => s.copyWith(plannerBestMixEndMeters: value));

  Future<void> setPlannerDeviationDepthDelta(double value) =>
      _update((s) => s.copyWith(plannerDeviationDepthDelta: value));

  Future<void> setPlannerDeviationTimeMinutes(int value) =>
      _update((s) => s.copyWith(plannerDeviationTimeMinutes: value));

  Future<void> setPlannerBatteryReserveFraction(double value) =>
      _update((s) => s.copyWith(plannerBatteryReserveFraction: value));

  Future<void> setPlannerWalkSpeedMps(double value) =>
      _update((s) => s.copyWith(plannerWalkSpeedMps: value));

  Future<void> setPlannerScrInjectionRate(double value) =>
      _update((s) => s.copyWith(plannerScrInjectionRate: value));

  Future<void> setPlannerScrVo2(double value) =>
      _update((s) => s.copyWith(plannerScrVo2: value));

  Future<void> setPlannerPscrVo2(double value) =>
      _update((s) => s.copyWith(plannerPscrVo2: value));

  Future<void> setPlannerTurnPressureRule(domain.TurnPressureRule? value) =>
      _update(
        (s) => s.copyWith(
          plannerTurnPressureRule: value,
          clearPlannerTurnPressureRule: value == null,
        ),
      );

  Future<void> setPlannerTurnPressureFraction(double? value) => _update(
    (s) => s.copyWith(
      plannerTurnPressureFraction: value,
      clearPlannerTurnPressureFraction: value == null,
    ),
  );

  Future<void> setPlannerAirBreakO2Seconds(int? value) => _update(
    (s) => s.copyWith(
      plannerAirBreakO2Seconds: value,
      clearPlannerAirBreakO2Seconds: value == null,
    ),
  );

  Future<void> setPlannerAirBreakBreakSeconds(int? value) => _update(
    (s) => s.copyWith(
      plannerAirBreakBreakSeconds: value,
      clearPlannerAirBreakBreakSeconds: value == null,
    ),
  );

  /// Sets or clears both air-break seconds fields together in one save, so
  /// toggling the Settings default on/off can never persist one half of
  /// the pair without the other (issue #3552).
  Future<void> setPlannerAirBreakPolicy({int? o2Seconds, int? breakSeconds}) =>
      _update(
        (s) => s.copyWith(
          plannerAirBreakO2Seconds: o2Seconds,
          clearPlannerAirBreakO2Seconds: o2Seconds == null,
          plannerAirBreakBreakSeconds: breakSeconds,
          clearPlannerAirBreakBreakSeconds: breakSeconds == null,
        ),
      );

  Future<void> setPlannerReservePressure(double value) =>
      _update((s) => s.copyWith(plannerReservePressure: value));

  Future<void> setDecoStopIncrement(double value) async {
    final clamped = value.clamp(1.0, 3.0);
    await _update((s) => s.copyWith(decoStopIncrement: clamped));
  }

  Future<void> setPscrRatio(double value) async {
    final clamped = value.clamp(1.0, 1000.0);
    await _update((s) => s.copyWith(pscrRatio: clamped));
  }

  Future<void> setO2Narcotic(bool value) =>
      _update((s) => s.copyWith(o2Narcotic: value));

  Future<void> setTrendGapThreshold(TrendGapThreshold value) =>
      _update((s) => s.copyWith(trendGapThreshold: value));

  Future<void> setChecklistRecheckPause(ChecklistRecheckPause value) =>
      _update((s) => s.copyWith(checklistRecheckPause: value));

  /// The default equipment view (issue #2628). An empty set is ignored:
  /// the default view always shows something.
  Future<void> setEquipmentDefaultStatuses(Set<EquipmentStatus> value) async {
    if (value.isEmpty) return;
    final copy = Set<EquipmentStatus>.unmodifiable(value);
    await _update((s) => s.copyWith(equipmentDefaultStatuses: copy));
  }

  /// Adds [status] to, or removes it from, the default equipment view
  /// (issue #2628). Applied to the settings as they stand after the load, so
  /// several checklist taps in flight together each land. Removing the last
  /// status is ignored: the default view always shows something.
  Future<void> setEquipmentDefaultStatusIncluded(
    EquipmentStatus status,
    bool included,
  ) => _update((s) {
    final current = s.equipmentDefaultStatuses;
    final next = included ? {...current, status} : current.difference({status});
    if (next.isEmpty) return s;
    return s.copyWith(equipmentDefaultStatuses: Set.unmodifiable(next));
  });

  /// [metric] takes [color] (null: its default, or Auto), swapping with any
  /// metric already showing it (issue #3012).
  Future<void> setProfileMetricColor(ProfileMetric metric, Color? color) async {
    await _update(
      (s) => s.copyWith(
        profileMetricColors: s.profileMetricColors.withColor(metric, color),
      ),
    );
  }

  /// Every profile metric back to its default colour.
  Future<void> resetProfileMetricColors() async {
    await _update(
      (s) => s.copyWith(profileMetricColors: ProfileMetricColorOverrides.none),
    );
  }

  Future<void> setIcdWarningsEnabled(bool value) =>
      _update((s) => s.copyWith(icdWarningsEnabled: value));

  Future<void> setAscentGasSet(AscentGasSet value) =>
      _update((s) => s.copyWith(ascentGasSet: value));

  Future<void> setEndLimit(double value) async {
    final clamped = value.clamp(20.0, 50.0);
    await _update((s) => s.copyWith(endLimit: clamped));
  }

  Future<void> setDefaultNdlSource(MetricDataSource value) =>
      _update((s) => s.copyWith(defaultNdlSource: value));

  Future<void> setDefaultDecoStopSource(MetricDataSource value) =>
      _update((s) => s.copyWith(defaultDecoStopSource: value));

  Future<void> setDefaultTtsSource(MetricDataSource value) =>
      _update((s) => s.copyWith(defaultTtsSource: value));

  Future<void> setDefaultCnsSource(MetricDataSource value) =>
      _update((s) => s.copyWith(defaultCnsSource: value));

  Future<void> setDefaultGtrSource(MetricDataSource value) =>
      _update((s) => s.copyWith(defaultGtrSource: value));

  Future<void> setGtrReservePressure(double value) =>
      _update((s) => s.copyWith(gtrReservePressure: value));

  Future<void> setCnsCalculationMethod(CnsCalculationMethod value) =>
      _update((s) => s.copyWith(cnsCalculationMethod: value));

  // Appearance setters

  Future<void> setCardColorAttribute(CardColorAttribute attribute) =>
      _update((s) => s.copyWith(cardColorAttribute: attribute));

  Future<void> setDiveListViewMode(ListViewMode mode) =>
      _saveListArrangement((s) => s.copyWith(diveListViewMode: mode));

  Future<void> setGroupTripsInDiveList(bool value) =>
      _saveListArrangement((s) => s.copyWith(groupTripsInDiveList: value));

  Future<void> setAutoTagImports(bool value) =>
      _update((s) => s.copyWith(autoTagImports: value));

  /// Applies [change] to how the diver left their lists (issue #3748) and
  /// saves it. [change] runs against the state after the load, as every
  /// setter's does (see [_update]), so successive changes build on each
  /// other. Typed setters live in `list_arrangement_writes`.
  Future<void> updateListArrangements(
    ListArrangements Function(ListArrangements current) change,
  ) => _saveListArrangement(
    (s) => s.copyWith(listArrangements: change(s.listArrangements)),
  );

  /// Flips the dive list's "group trips" toggle. The flip is computed from
  /// the loaded state, so two taps made before the load both count.
  Future<void> toggleGroupTripsInDiveList() => _saveListArrangement(
    (s) => s.copyWith(groupTripsInDiveList: !s.groupTripsInDiveList),
  );

  /// Saves a change to how the diver left a list (issue #3748): its sort,
  /// grouping or view mode, applied through [_update]. The lists start
  /// these without awaiting them, so a failed save is logged here rather
  /// than left to the zone; a caller that awaits still sees it.
  Future<void> _saveListArrangement(
    AppSettings Function(AppSettings current) change,
  ) {
    final saving = _update(change, devicePrefs: false);
    logFailure(saving, SettingsNotifier, 'save how a list was left');
    return saving;
  }

  Future<void> setSiteListViewMode(ListViewMode mode) =>
      _saveListArrangement((s) => s.copyWith(siteListViewMode: mode));

  Future<void> setTripListViewMode(ListViewMode mode) =>
      _saveListArrangement((s) => s.copyWith(tripListViewMode: mode));

  Future<void> setEquipmentListViewMode(ListViewMode mode) =>
      _saveListArrangement((s) => s.copyWith(equipmentListViewMode: mode));

  Future<void> setBuddyListViewMode(ListViewMode mode) =>
      _saveListArrangement((s) => s.copyWith(buddyListViewMode: mode));

  Future<void> setDiveCenterListViewMode(ListViewMode mode) =>
      _saveListArrangement((s) => s.copyWith(diveCenterListViewMode: mode));

  Future<void> setCertificationListViewMode(ListViewMode mode) =>
      _saveListArrangement((s) => s.copyWith(certificationListViewMode: mode));

  Future<void> setCourseListViewMode(ListViewMode mode) =>
      _saveListArrangement((s) => s.copyWith(courseListViewMode: mode));

  Future<void> setMapStyle(MapStyle style) =>
      _update((s) => s.copyWith(mapStyle: style));

  Future<void> setMapSeamarks(bool value) =>
      _update((s) => s.copyWith(mapSeamarks: value));

  Future<void> setMapNoaaCharts(bool value) =>
      _update((s) => s.copyWith(mapNoaaCharts: value));

  Future<void> setSiteMatchSensitivity(SiteMatchSensitivity value) =>
      _update((s) => s.copyWith(siteMatchSensitivity: value));

  Future<void> setAutoAssignSiteOnDownload(bool value) =>
      _update((s) => s.copyWith(autoAssignSiteOnDownload: value));

  Future<void> setUsePhoneLocationForSite(bool value) =>
      _update((s) => s.copyWith(usePhoneLocationForSite: value));

  Future<void> setDownloadsFollowComputerOwner(bool value) =>
      _update((s) => s.copyWith(downloadsFollowComputerOwner: value));

  Future<void> setOmitUnusedOcGases(bool value) =>
      _update((s) => s.copyWith(omitUnusedOcGases: value));

  Future<void> setTrimTankPressureAtSurfacing(bool value) =>
      _update((s) => s.copyWith(trimTankPressureAtSurfacing: value));

  Future<void> setCardColorGradientPreset(String preset) => _update(
    (s) => s.copyWith(
      cardColorGradientPreset: preset,
      clearCardColorGradientStart: true,
      clearCardColorGradientEnd: true,
    ),
  );

  Future<void> setCardColorGradientCustom(int start, int end) => _update(
    (s) => s.copyWith(
      cardColorGradientPreset: 'custom',
      cardColorGradientStart: start,
      cardColorGradientEnd: end,
    ),
  );

  Future<void> setTissueColorScheme(TissueColorScheme scheme) =>
      _update((s) => s.copyWith(tissueColorScheme: scheme));

  Future<void> setSeascapeAppearance(SeascapeAppearance appearance) =>
      _update((s) => s.copyWith(seascapeAppearance: appearance));

  /// Changes one part of the seascape appearance. [change] runs on the
  /// diver's loaded settings, so a tap while they still load cannot write
  /// the previous diver's appearance over them.
  Future<void> updateSeascapeAppearance(
    SeascapeAppearance Function(SeascapeAppearance current) change,
  ) => _update(
    (s) => s.copyWith(seascapeAppearance: change(s.seascapeAppearance)),
  );

  /// Sets or clears this site's manual vertical-exaggeration override
  /// (issue #2141 follow-up). [factor] null removes the entry, reverting
  /// the site to the automatically computed value.
  Future<void> setSeascapeVerticalExaggerationOverride(
    String siteId,
    double? factor,
  ) => _update((s) {
    final overrides = {...s.seascapeVerticalExaggerationOverrides};
    if (factor == null) {
      overrides.remove(siteId);
    } else {
      overrides[siteId] = factor;
    }
    return s.copyWith(seascapeVerticalExaggerationOverrides: overrides);
  });

  Future<void> setTissueVizMode(TissueVizMode mode) =>
      _update((s) => s.copyWith(tissueVizMode: mode));

  Future<void> setShowMapBackgroundOnDiveCards(bool value) =>
      _update((s) => s.copyWith(showMapBackgroundOnDiveCards: value));

  Future<void> setShowPhotoBackgroundOnDiveCards(bool value) =>
      _update((s) => s.copyWith(showPhotoBackgroundOnDiveCards: value));

  Future<void> setCardPhotoOverlayDark(double value) =>
      _update((s) => s.copyWith(cardPhotoOverlayDark: _overlayOpacity(value)));

  Future<void> setCardPhotoOverlayLight(double value) =>
      _update((s) => s.copyWith(cardPhotoOverlayLight: _overlayOpacity(value)));

  /// [value] clamped to 0..1 and rounded to a whole percent. A slider's
  /// steps carry float noise (65% arrives as 0.6499999999999999), which
  /// would otherwise be stored, synced and shown as "65.0%" in a conflict.
  static double _overlayOpacity(double value) =>
      (value.clamp(0.0, 1.0) * 100).round() / 100;

  Future<void> setShowMapBackgroundOnSiteCards(bool value) =>
      _update((s) => s.copyWith(showMapBackgroundOnSiteCards: value));

  /// Applies once the diver's settings have loaded, like every setter
  /// through [_update], so a switch flipped during startup is kept.
  Future<void> setShowCountryFlags(bool value) =>
      _update((s) => s.copyWith(showCountryFlags: value));

  Future<void> setShowDiveCountryFlags(bool value) =>
      _update((s) => s.copyWith(showDiveCountryFlags: value));

  Future<void> setShowBuddyCountryFlags(bool value) =>
      _update((s) => s.copyWith(showBuddyCountryFlags: value));

  Future<void> setShowTripCountryFlags(bool value) =>
      _update((s) => s.copyWith(showTripCountryFlags: value));

  Future<void> setAutoTripCover(bool value) =>
      _update((s) => s.copyWith(autoTripCover: value));

  Future<void> setShowDiveCenterCountryFlags(bool value) =>
      _update((s) => s.copyWith(showDiveCenterCountryFlags: value));

  Future<void> setShowMaxDepthMarker(bool value) =>
      _update((s) => s.copyWith(showMaxDepthMarker: value));

  Future<void> setPinProfileOnScroll(bool value) =>
      _update((s) => s.copyWith(pinProfileOnScroll: value));

  Future<void> setShowPressureThresholdMarkers(bool value) =>
      _update((s) => s.copyWith(showPressureThresholdMarkers: value));

  // Dive profile chart defaults setters

  Future<void> setDefaultRightAxisMetric(ProfileRightAxisMetric metric) =>
      _update((s) => s.copyWith(defaultRightAxisMetric: metric));

  Future<void> setDefaultShowTemperature(bool value) =>
      _update((s) => s.copyWith(defaultShowTemperature: value));

  Future<void> setDefaultShowPressure(bool value) =>
      _update((s) => s.copyWith(defaultShowPressure: value));

  Future<void> setDefaultShowHeartRate(bool value) =>
      _update((s) => s.copyWith(defaultShowHeartRate: value));

  Future<void> setDefaultShowSac(bool value) =>
      _update((s) => s.copyWith(defaultShowSac: value));

  Future<void> setDefaultShowEvents(bool value) =>
      _update((s) => s.copyWith(defaultShowEvents: value));

  Future<void> setDefaultShowPpO2(bool value) =>
      _update((s) => s.copyWith(defaultShowPpO2: value));

  Future<void> setDefaultShowPpN2(bool value) =>
      _update((s) => s.copyWith(defaultShowPpN2: value));

  Future<void> setDefaultShowPpHe(bool value) =>
      _update((s) => s.copyWith(defaultShowPpHe: value));

  Future<void> setDefaultShowGasDensity(bool value) =>
      _update((s) => s.copyWith(defaultShowGasDensity: value));

  Future<void> setDefaultShowGf(bool value) =>
      _update((s) => s.copyWith(defaultShowGf: value));

  Future<void> setDefaultShowSurfaceGf(bool value) =>
      _update((s) => s.copyWith(defaultShowSurfaceGf: value));

  Future<void> setDefaultShowMeanDepth(bool value) =>
      _update((s) => s.copyWith(defaultShowMeanDepth: value));

  Future<void> setDefaultShowTts(bool value) =>
      _update((s) => s.copyWith(defaultShowTts: value));

  Future<void> setDefaultShowGtr(bool value) =>
      _update((s) => s.copyWith(defaultShowGtr: value));

  Future<void> setDefaultShowCns(bool value) =>
      _update((s) => s.copyWith(defaultShowCns: value));

  Future<void> setDefaultShowOtu(bool value) =>
      _update((s) => s.copyWith(defaultShowOtu: value));

  Future<void> setDefaultShowGasSwitchMarkers(bool value) =>
      _update((s) => s.copyWith(defaultShowGasSwitchMarkers: value));

  Future<void> setDefaultShowLateGasSwitches(bool value) =>
      _update((s) => s.copyWith(defaultShowLateGasSwitches: value));

  Future<void> setDefaultShowPhotoMarkers(bool value) =>
      _update((s) => s.copyWith(defaultShowPhotoMarkers: value));

  Future<void> setDefaultShowGasTimeline(bool value) =>
      _update((s) => s.copyWith(defaultShowGasTimeline: value));

  Future<void> setDefaultShowO2CellMv(bool value) =>
      _update((s) => s.copyWith(defaultShowO2CellMv: value));

  Future<void> setDefaultShowCounterdiffusion(bool value) =>
      _update((s) => s.copyWith(defaultShowCounterdiffusion: value));

  Future<void> setDefaultShowBuoyancy(bool value) =>
      _update((s) => s.copyWith(defaultShowBuoyancy: value));

  Future<void> setDefaultShowAveloBuoyancy(bool value) =>
      _update((s) => s.copyWith(defaultShowAveloBuoyancy: value));

  Future<void> setDefaultShowAveloGasRemaining(bool value) =>
      _update((s) => s.copyWith(defaultShowAveloGasRemaining: value));

  Future<void> setDefaultShowComputerRmv(bool value) =>
      _update((s) => s.copyWith(defaultShowComputerRmv: value));

  Future<void> setDefaultShowTrim(bool value) =>
      _update((s) => s.copyWith(defaultShowTrim: value));

  Future<void> setDefaultShowDecoZone(bool value) =>
      _update((s) => s.copyWith(defaultShowDecoZone: value));

  Future<void> setDefaultShowEstimatedTankPressure(bool value) =>
      _update((s) => s.copyWith(defaultShowEstimatedTankPressure: value));

  Future<void> setDefaultShowAscentRateLine(bool value) =>
      _update((s) => s.copyWith(defaultShowAscentRateLine: value));

  /// Changes the Default chart preset (issue #5504): the default-visibility
  /// switches and the default right axis metric, any number of them in one
  /// write. [change] returning its argument means nothing changed, and
  /// nothing is saved.
  Future<void> updateChartDefaults(
    AppSettings Function(AppSettings current) change,
  ) => _update(change);

  // Notification settings setters

  Future<void> setNotificationsEnabled(bool value) =>
      _update((s) => s.copyWith(notificationsEnabled: value));

  Future<void> setServiceReminderDays(List<int> days) {
    final sorted = _sortedReminderDays(days);
    return _update((s) => s.copyWith(serviceReminderDays: sorted));
  }

  /// [days] deduplicated, latest first.
  static List<int> _sortedReminderDays(Iterable<int> days) =>
      days.toSet().toList()..sort((a, b) => b.compareTo(a));

  Future<void> setReminderTime(TimeOfDay time) =>
      _update((s) => s.copyWith(reminderTime: time));

  Future<void> setTripServiceLeadDays(int days) =>
      _update((s) => s.copyWith(tripServiceLeadDays: days));

  Future<void> setShowDataSourceBadges(bool value) =>
      _update((s) => s.copyWith(showDataSourceBadges: value));

  Future<void> setShowDiveFigure(bool value) =>
      _update((s) => s.copyWith(showDiveFigure: value));

  Future<void> setShowModeledBuoyancy(bool value) =>
      _update((s) => s.copyWith(showModeledBuoyancy: value));

  Future<void> setAutoColorCorrection(bool value) =>
      _update((s) => s.copyWith(autoColorCorrection: value));

  /// Records that this diver has confirmed the planning safety disclaimer
  /// (issue #3120). Never set back to false from the app.
  Future<void> acceptPlanningDisclaimer() =>
      _update((s) => s.copyWith(hasAcceptedPlanningDisclaimer: true));

  Future<void> setShowProfilePanelInTableView(bool value) =>
      _update((s) => s.copyWith(showProfilePanelInTableView: value));

  /// Saves [sections] (visibility, fold state) without claiming the order as
  /// the diver's own; that is [reorderDiveDetailSections]' job.
  ///
  /// The list is put in the form a read of the stored row gives back (see
  /// `resolveDiveDetailOrder`, issue #5940): an order no default ever had
  /// reads as the diver's own, and an older default reads as the current
  /// one. Kept as given, the settings would hold an order and flag the row
  /// never reads back, so the next comparison with it (a sync, a reload)
  /// would see a change nobody made.
  Future<void> setDiveDetailSections(List<DiveDetailSectionConfig> sections) {
    final copy = List<DiveDetailSectionConfig>.unmodifiable(sections);
    return _update((s) {
      final resolved = resolveDiveDetailOrder(
        copy,
        flag: s.diveDetailOrderCustomised,
      );
      return s.copyWith(
        diveDetailSections: List<DiveDetailSectionConfig>.unmodifiable(
          resolved.sections,
        ),
        diveDetailOrderCustomised: resolved.customised,
      );
    });
  }

  /// Saves [sections] as the diver's own arrangement of the dive detail
  /// cards, after a drag (issue #5940). The order-customised flag is set in
  /// the same save, and only when the order changed: a card dropped where it
  /// was leaves the page following the default.
  Future<void> reorderDiveDetailSections(
    List<DiveDetailSectionConfig> sections,
  ) {
    final copy = List<DiveDetailSectionConfig>.unmodifiable(sections);
    return _update((s) {
      final moved = !_sameSectionOrder(s.diveDetailSections, copy);
      return s.copyWith(
        diveDetailSections: copy,
        diveDetailOrderCustomised: moved ? true : null,
      );
    });
  }

  static bool _sameSectionOrder(
    List<DiveDetailSectionConfig> a,
    List<DiveDetailSectionConfig> b,
  ) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id) return false;
    }
    return true;
  }

  /// Puts back the default order and visibility, and hands the order back
  /// to the default, so a later default change reaches this diver again.
  Future<void> resetDiveDetailSections() =>
      _update((s) => s.copyWith(clearDiveDetailSections: true));

  Future<void> setDiveDetailLayout(DiveDetailLayout layout) =>
      _update((s) => s.copyWith(diveDetailLayout: layout));

  /// Record whether [id] shows unfolded in the list layout.
  ///
  /// Fold state rides in the section list rather than a column of its own,
  /// so this rewrites that list with the one entry changed.
  Future<void> setDiveDetailSectionExpanded(
    DiveDetailSectionId id,
    bool expanded,
  ) => _update((s) {
    final sections = s.diveDetailSections;
    if (!sections.any((c) => c.id == id && c.expanded != expanded)) return s;
    return s.copyWith(
      diveDetailSections: [
        for (final section in sections)
          section.id == id ? section.copyWith(expanded: expanded) : section,
      ],
    );
  });

  Future<void> setSiteDetailSections(List<SiteDetailSectionConfig> sections) {
    final copy = List<SiteDetailSectionConfig>.unmodifiable(sections);
    return _update((s) => s.copyWith(siteDetailSections: copy));
  }

  Future<void> resetSiteDetailSections() =>
      _update((s) => s.copyWith(clearSiteDetailSections: true));

  Future<void> setSiteDetailLayout(DiveDetailLayout layout) =>
      _update((s) => s.copyWith(siteDetailLayout: layout));

  Future<void> setEquipmentDetailSections(
    List<EquipmentDetailSectionConfig> sections,
  ) {
    final copy = List<EquipmentDetailSectionConfig>.unmodifiable(sections);
    return _update((s) => s.copyWith(equipmentDetailSections: copy));
  }

  Future<void> resetEquipmentDetailSections() =>
      _update((s) => s.copyWith(clearEquipmentDetailSections: true));

  /// Record whether Site Details card [id] shows unfolded in the list
  /// layout. Fold state rides in the card list, so this rewrites that list
  /// with the one entry changed, and does nothing when it already matches.
  Future<void> setSiteDetailSectionExpanded(
    SiteDetailSectionId id,
    bool expanded,
  ) => _update((s) {
    final sections = s.siteDetailSections;
    if (!sections.any((c) => c.id == id && c.expanded != expanded)) return s;
    return s.copyWith(
      siteDetailSections: [
        for (final section in sections)
          section.id == id ? section.copyWith(expanded: expanded) : section,
      ],
    );
  });

  Future<void> setProfileMetricsFollowViewport(bool value) =>
      _update((s) => s.copyWith(profileMetricsFollowViewport: value));

  /// Saves the Zoom choice as the pair of flags it stands for. Time only
  /// leaves the viewport flag alone, so going back restores it.
  Future<void> setProfileZoomMode(ProfileZoomMode mode) => _update(
    (s) => switch (mode) {
      ProfileZoomMode.timeOnly => s.copyWith(profileZoomTimeOnly: true),
      ProfileZoomMode.keepOverlaysInView => s.copyWith(
        profileZoomTimeOnly: false,
        profileMetricsFollowViewport: true,
      ),
      ProfileZoomMode.magnifyOverlays => s.copyWith(
        profileZoomTimeOnly: false,
        profileMetricsFollowViewport: false,
      ),
    },
  );

  /// How readily marine life identification suggests a species, by
  /// `NamingLevel` id (issue #5844). Per-diver, so every device names, and
  /// counts to review, the same species.
  Future<void> setMarineLifeNamingLevel(String id) =>
      _update((s) => s.copyWith(marineLifeNamingLevel: id));

  Future<void> setO2CellUnit(O2CellUnit value) =>
      _update((s) => s.copyWith(o2CellUnit: value));

  Future<void> setCounterdiffusionShowAll(bool value) =>
      _update((s) => s.copyWith(counterdiffusionShowAll: value));

  /// Turns the app's haptic feedback on or off on this device.
  Future<void> setHapticFeedbackEnabled(bool value) =>
      _update((s) => s.copyWith(hapticFeedbackEnabled: value));

  Future<void> setPerdixOverlayEnabled(bool value) =>
      _update((s) => s.copyWith(perdixOverlayEnabled: value));

  Future<void> setPerdixOverlayPosition(double x, double y) async {
    // Positions are fractions of the overlay's movable range; clamp so
    // persisted values always honor the 0..1 contract (an out-of-range value
    // would seed the overlay off-screen on next launch). Dart's clamp
    // already maps non-finite values in-range (compareTo orders NaN after
    // all values, so NaN.clamp(0, 1) is 1.0), but canonicalize them to the
    // default top-right corner (1, 0) explicitly rather than rely on that
    // ordering accident.
    await _update(
      (s) => s.copyWith(
        perdixOverlayX: x.isFinite ? x.clamp(0.0, 1.0) : 1.0,
        perdixOverlayY: y.isFinite ? y.clamp(0.0, 1.0) : 0.0,
      ),
    );
  }

  /// Adds or removes [days] from the service reminders. The last one left
  /// is kept: there is always at least one reminder.
  Future<void> toggleReminderDay(int days) => _update((s) {
    final current = s.serviceReminderDays;
    if (!current.contains(days)) {
      return s.copyWith(
        serviceReminderDays: _sortedReminderDays([...current, days]),
      );
    }
    if (current.length <= 1) return s;
    return s.copyWith(
      serviceReminderDays: _sortedReminderDays(current.where((d) => d != days)),
    );
  });

  /// Set all units to metric
  Future<void> setMetric() => _update(
    (s) => s.copyWith(
      depthUnit: DepthUnit.meters,
      temperatureUnit: TemperatureUnit.celsius,
      pressureUnit: PressureUnit.bar,
      plannerReservePressure: _plannerReserveFor(s, PressureUnit.bar),
      volumeUnit: VolumeUnit.liters,
      weightUnit: WeightUnit.kilograms,
      altitudeUnit: AltitudeUnit.meters,
      distanceUnit: DistanceUnit.kilometers,
    ),
  );

  /// Set all units to imperial
  Future<void> setImperial() => _update(
    (s) => s.copyWith(
      depthUnit: DepthUnit.feet,
      temperatureUnit: TemperatureUnit.fahrenheit,
      pressureUnit: PressureUnit.psi,
      plannerReservePressure: _plannerReserveFor(s, PressureUnit.psi),
      volumeUnit: VolumeUnit.cubicFeet,
      weightUnit: WeightUnit.pounds,
      altitudeUnit: AltitudeUnit.feet,
      distanceUnit: DistanceUnit.miles,
    ),
  );

  Future<void> setShowDetailsPaneForSection(String sectionKey, bool value) =>
      _update(
        (s) => switch (sectionKey) {
          'dives' => s.copyWith(showDetailsPaneDives: value),
          'sites' => s.copyWith(showDetailsPaneSites: value),
          'buddies' => s.copyWith(showDetailsPaneBuddies: value),
          'trips' => s.copyWith(showDetailsPaneTrips: value),
          'equipment' => s.copyWith(showDetailsPaneEquipment: value),
          'diveCenters' => s.copyWith(showDetailsPaneDiveCenters: value),
          'certifications' => s.copyWith(showDetailsPaneCertifications: value),
          'courses' => s.copyWith(showDetailsPaneCourses: value),
          _ => s,
        },
      );
}

/// Bailout reserve policy setters kept as extensions so existing lightweight
/// SettingsNotifier test doubles do not need to implement optional policy
/// controls (#6347). The real notifier still persists through [_update].
extension PlannerBailoutSettings on SettingsNotifier {
  Future<void> setPlannerBailoutResidualPressure(double value) =>
      _setPlannerBailoutSetting(
        this,
        (s) => s.copyWith(plannerBailoutResidualPressure: value),
      );

  Future<void> setPlannerBailoutDemandMarginPercent(double? value) =>
      _setPlannerBailoutSetting(
        this,
        (s) => s.copyWith(
          plannerBailoutDemandMarginPercent: value,
          clearPlannerBailoutDemandMarginPercent: value == null,
        ),
      );
}

Future<void> _setPlannerBailoutSetting(
  SettingsNotifier notifier,
  AppSettings Function(AppSettings) update,
) {
  if (notifier.runtimeType == SettingsNotifier) {
    return notifier._update(update);
  }
  notifier.state = update(notifier.state);
  return Future.value();
}

/// Settings provider
final settingsProvider = StateNotifierProvider<SettingsNotifier, AppSettings>((
  ref,
) {
  final repository = ref.watch(diverSettingsRepositoryProvider);
  return SettingsNotifier(repository, ref);
});

/// Waits until [settingsProvider] holds the current diver's settings, through
/// the reload a diver switch starts as well as the first load (issue #2564).
///
/// For anything that saves what it computes from the settings: until the load
/// lands, [settingsProvider] holds the placeholder defaults at startup, or the
/// previous diver's settings after a switch.
///
/// Returns whether that load succeeded. A failed load is already logged by
/// the notifier and leaves the defaults in place: an analysis for display may
/// proceed on them, but they are not the diver's settings, so a caller that
/// saves a result checks this first and saves nothing (issue #2592).
Future<bool> awaitCurrentDiverSettings(Ref ref) async {
  try {
    await ref.read(settingsProvider.notifier).settingsLoaded;
    return true;
  } catch (_) {
    // See the doc comment: already logged, the held settings are the fallback.
    return false;
  }
}

/// Convenience providers for individual settings
final depthUnitProvider = Provider<DepthUnit>((ref) {
  return ref.watch(settingsProvider.select((s) => s.depthUnit));
});

final temperatureUnitProvider = Provider<TemperatureUnit>((ref) {
  return ref.watch(settingsProvider.select((s) => s.temperatureUnit));
});

/// The equation of state every gas calculation in the app runs on.
///
/// Services that convert pressure to volume take this in their constructor, so
/// changing the preference rebuilds them and refreshes every dependent readout
/// without any manual cache invalidation (issue #828).
final gasModelProvider = Provider<GasModel>((ref) {
  return ref.watch(settingsProvider.select((s) => s.gasModel));
});

final gasConsumptionDisplayProvider = Provider<GasConsumptionDisplay>((ref) {
  return ref.watch(settingsProvider.select((s) => s.gasConsumptionDisplay));
});

final defaultCurrencyProvider = Provider<String>((ref) {
  return ref.watch(settingsProvider.select((s) => s.defaultCurrency));
});

/// The active diver's preferred currencies (issue #4997), which every
/// currency picker lists first.
///
/// Selects the joined codes rather than the list itself, since every
/// settings load decodes a fresh list: this way a picker rebuilds only when
/// the preferences change, not on every settings write. Codes are always
/// three letters, so a comma cannot occur inside one.
final preferredCurrencyCodesProvider = Provider<List<String>>((ref) {
  final key = ref.watch(
    settingsProvider.select((s) => s.preferredCurrencyCodes.join(',')),
  );
  return key.isEmpty ? const [] : List.unmodifiable(key.split(','));
});

final coordinateFormatProvider = Provider<CoordinateFormat>((ref) {
  return ref.watch(settingsProvider.select((s) => s.coordinateFormat));
});

final themeModeProvider = Provider<ThemeMode>((ref) {
  return ref.watch(settingsProvider.select((s) => s.themeMode));
});

final themePresetProvider = Provider<AppThemePreset>((ref) {
  final presetId = ref.watch(settingsProvider.select((s) => s.themePresetId));
  return AppThemeRegistry.findById(presetId);
});

final localeProvider = Provider<String>((ref) {
  return ref.watch(settingsProvider.select((s) => s.locale));
});

/// The language new reverse-geocode results are stored in (issue #1187).
final placeNameLanguageProvider = Provider<String>((ref) {
  return ref.watch(settingsProvider.select((s) => s.placeNameLanguage));
});

/// Color accent toggles. Narrow selects so each surface rebuilds only when
/// its own toggle changes, not on every settings mutation -- the navigation
/// scaffold wraps every page, so a broad watch would rebuild the whole shell.
final accentNavIconsProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider.select((s) => s.accentNavIcons));
});

final accentSectionHeadersProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider.select((s) => s.accentSectionHeaders));
});

final accentListIconsProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider.select((s) => s.accentListIcons));
});

/// Decompression settings convenience providers
final gfLowProvider = Provider<int>((ref) {
  return ref.watch(settingsProvider.select((s) => s.gfLow));
});

final gfHighProvider = Provider<int>((ref) {
  return ref.watch(settingsProvider.select((s) => s.gfHigh));
});

final gfLowDecimalProvider = Provider<double>((ref) {
  return ref.watch(settingsProvider.select((s) => s.gfLowDecimal));
});

final gfHighDecimalProvider = Provider<double>((ref) {
  return ref.watch(settingsProvider.select((s) => s.gfHighDecimal));
});

final ppO2MaxWorkingProvider = Provider<double>((ref) {
  return ref.watch(settingsProvider.select((s) => s.ppO2MaxWorking));
});

final ppO2MaxDecoProvider = Provider<double>((ref) {
  return ref.watch(settingsProvider.select((s) => s.ppO2MaxDeco));
});

final ppO2DecoBandsEnabledProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider.select((s) => s.ppO2DecoBandsEnabled));
});

final ppO2DecoBand1Provider = Provider<double>((ref) {
  return ref.watch(settingsProvider.select((s) => s.ppO2DecoBand1));
});

final ppO2DecoBand2Provider = Provider<double>((ref) {
  return ref.watch(settingsProvider.select((s) => s.ppO2DecoBand2));
});

final ppO2DecoBand3Provider = Provider<double>((ref) {
  return ref.watch(settingsProvider.select((s) => s.ppO2DecoBand3));
});

final maxO2DepthEnabledProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider.select((s) => s.maxO2DepthEnabled));
});

final maxO2DepthMetersProvider = Provider<double>((ref) {
  return ref.watch(settingsProvider.select((s) => s.maxO2DepthMeters));
});

final ccrSetpointLowProvider = Provider<double>((ref) {
  return ref.watch(settingsProvider.select((s) => s.ccrSetpointLow));
});

final ccrSetpointHighProvider = Provider<double>((ref) {
  return ref.watch(settingsProvider.select((s) => s.ccrSetpointHigh));
});

final ccrSetpointSwitchDepthProvider = Provider<double>((ref) {
  return ref.watch(settingsProvider.select((s) => s.ccrSetpointSwitchDepth));
});

final ccrAscentSetpointStagesProvider = Provider<List<SetpointStage>>((ref) {
  return ref.watch(settingsProvider.select((s) => s.ccrAscentSetpointStages));
});

final ccrDiluentModPpO2Provider = Provider<double>((ref) {
  return ref.watch(settingsProvider.select((s) => s.ccrDiluentModPpO2));
});

final cnsWarningThresholdProvider = Provider<int>((ref) {
  return ref.watch(settingsProvider.select((s) => s.cnsWarningThreshold));
});

final cnsCalculationMethodProvider = Provider<CnsCalculationMethod>((ref) {
  return ref.watch(settingsProvider.select((s) => s.cnsCalculationMethod));
});

final ascentRateWarningProvider = Provider<double>((ref) {
  return ref.watch(settingsProvider.select((s) => s.ascentRateWarning));
});

final ascentRateCriticalProvider = Provider<double>((ref) {
  return ref.watch(settingsProvider.select((s) => s.ascentRateCritical));
});

final safetyReviewEnabledProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider.select((s) => s.safetyReviewEnabled));
});

/// The set of safety-rule dbValues the active diver has disabled. Backed by a
/// `select` on the settings so it only notifies when the rule set actually
/// changes (AppSettings.copyWith reuses the same Set instance for unrelated
/// edits), not on every settings write. Consumers (dive-list badge count,
/// SafetyReviewSection) filter findings by this set so badge visibility and
/// the detail section stay aligned.
final safetyReviewDisabledRulesProvider = Provider<Set<String>>((ref) {
  return ref.watch(settingsProvider.select((s) => s.safetyReviewDisabledRules));
});

final conditionEngineEnabledProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider.select((s) => s.conditionEngineEnabled));
});

final lastStopDepthProvider = Provider<double>((ref) {
  return ref.watch(settingsProvider.select((s) => s.lastStopDepth));
});

/// The band, in m/min, a planner descent or ascent rate may take: the
/// Setup accordion's per-plan rate fields and the Settings defaults they
/// fall back to share it (issue #3552). The floor sits at 0.9 rather than 1
/// so that 3 ft/min (0.91 m/min), the imperial face of the 1 m/min
/// final-ascent default, stays legal.
const double kPlannerRateMinMetersPerMinute = 0.9;
const double kPlannerRateMaxMetersPerMinute = 30.0;

// Planner Setup-accordion global defaults (issue #3552).
final plannerDescentRateProvider = Provider<double>((ref) {
  return ref.watch(settingsProvider.select((s) => s.plannerDescentRate));
});

final plannerAscentRateProvider = Provider<double>((ref) {
  return ref.watch(settingsProvider.select((s) => s.plannerAscentRate));
});

final plannerIntermediateAscentRateProvider = Provider<double>((ref) {
  return ref.watch(
    settingsProvider.select((s) => s.plannerIntermediateAscentRate),
  );
});

final plannerShallowAscentRateProvider = Provider<double>((ref) {
  return ref.watch(settingsProvider.select((s) => s.plannerShallowAscentRate));
});

final plannerFinalAscentRateProvider = Provider<double>((ref) {
  return ref.watch(settingsProvider.select((s) => s.plannerFinalAscentRate));
});

final plannerGasSwitchStopSecondsProvider = Provider<int>((ref) {
  return ref.watch(
    settingsProvider.select((s) => s.plannerGasSwitchStopSeconds),
  );
});

final plannerSacBottomProvider = Provider<double>((ref) {
  return ref.watch(settingsProvider.select((s) => s.plannerSacBottom));
});

final plannerSacDecoProvider = Provider<double>((ref) {
  return ref.watch(settingsProvider.select((s) => s.plannerSacDeco));
});

final plannerSacStressedFactorProvider = Provider<double>((ref) {
  return ref.watch(settingsProvider.select((s) => s.plannerSacStressedFactor));
});

final plannerBuddyFactorProvider = Provider<double>((ref) {
  return ref.watch(settingsProvider.select((s) => s.plannerBuddyFactor));
});

/// The bailout's own gradient factors, or null while it uses the plan's
/// (issue #5924).
final plannerBailoutGfProvider = Provider<({int low, int high})?>((ref) {
  return ref.watch(settingsProvider.select((s) => s.plannerBailoutGf));
});

final plannerHypercapniaEnabledProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider.select((s) => s.plannerHypercapniaEnabled));
});

final plannerHypercapniaFactorProvider = Provider<double>((ref) {
  return ref.watch(settingsProvider.select((s) => s.plannerHypercapniaFactor));
});

final plannerHypercapniaMinutesProvider = Provider<int>((ref) {
  return ref.watch(settingsProvider.select((s) => s.plannerHypercapniaMinutes));
});

final plannerProblemSolvingMinutesProvider = Provider<int>((ref) {
  return ref.watch(
    settingsProvider.select((s) => s.plannerProblemSolvingMinutes),
  );
});

final plannerBestMixEndMetersProvider = Provider<double>((ref) {
  return ref.watch(settingsProvider.select((s) => s.plannerBestMixEndMeters));
});

final plannerDeviationDepthDeltaProvider = Provider<double>((ref) {
  return ref.watch(
    settingsProvider.select((s) => s.plannerDeviationDepthDelta),
  );
});

final plannerDeviationTimeMinutesProvider = Provider<int>((ref) {
  return ref.watch(
    settingsProvider.select((s) => s.plannerDeviationTimeMinutes),
  );
});

final plannerBatteryReserveFractionProvider = Provider<double>((ref) {
  return ref.watch(
    settingsProvider.select((s) => s.plannerBatteryReserveFraction),
  );
});

final plannerWalkSpeedMpsProvider = Provider<double>((ref) {
  return ref.watch(settingsProvider.select((s) => s.plannerWalkSpeedMps));
});

/// The diver's default turn-pressure rule; null = no rule (issue #3552).
final plannerTurnPressureRuleProvider = Provider<domain.TurnPressureRule?>((
  ref,
) {
  return ref.watch(settingsProvider.select((s) => s.plannerTurnPressureRule));
});

/// The diver's default turn-pressure fraction, only meaningful alongside
/// [domain.TurnPressureRule.custom] (issue #3552).
final plannerTurnPressureFractionProvider = Provider<double?>((ref) {
  return ref.watch(
    settingsProvider.select((s) => s.plannerTurnPressureFraction),
  );
});

/// The default air-break policy [settings] give; null = no breaks (issue
/// #3552). Built from the two Settings columns rather than stored as one,
/// same shape as [AirBreakPolicy] itself: either both are set or neither
/// is. Shared by [plannerAirBreakPolicyProvider] and the planner's engine
/// config, so both read the columns the same way.
AirBreakPolicy? plannerAirBreakPolicyOf(AppSettings settings) {
  final o2Seconds = settings.plannerAirBreakO2Seconds;
  final breakSeconds = settings.plannerAirBreakBreakSeconds;
  if (o2Seconds == null || breakSeconds == null) return null;
  return AirBreakPolicy(o2Seconds: o2Seconds, breakSeconds: breakSeconds);
}

/// The diver's default air-break policy; see [plannerAirBreakPolicyOf].
/// Selected by value, so it notifies only when the policy changes.
final plannerAirBreakPolicyProvider = Provider<AirBreakPolicy?>(
  (ref) => ref.watch(settingsProvider.select(plannerAirBreakPolicyOf)),
);

/// The diver's tank reserve-pressure default (issue #3552, follow-up to
/// v304-307).
final plannerReservePressureProvider = Provider<double>((ref) {
  return ref.watch(settingsProvider.select((s) => s.plannerReservePressure));
});

final plannerBailoutResidualPressureProvider = Provider<double>((ref) {
  return ref.watch(
    settingsProvider.select((s) => s.plannerBailoutResidualPressure),
  );
});

final plannerBailoutDemandMarginPercentProvider = Provider<double?>((ref) {
  return ref.watch(
    settingsProvider.select((s) => s.plannerBailoutDemandMarginPercent),
  );
});

/// The diver's passive-SCR ratio (Subsurface `pscr_ratio`, default 100).
/// Per-diver and synced since v262 (issue #2948), so switching the active
/// diver switches it too.
final pscrRatioProvider = Provider<double>((ref) {
  return ref.watch(settingsProvider.select((s) => s.pscrRatio));
});

final ascentGasSetProvider = Provider<AscentGasSet>((ref) {
  return ref.watch(settingsProvider.select((s) => s.ascentGasSet));
});

final decoStopIncrementProvider = Provider<double>((ref) {
  return ref.watch(settingsProvider.select((s) => s.decoStopIncrement));
});

/// Appearance settings convenience providers
final cardColorAttributeProvider = Provider<CardColorAttribute>((ref) {
  return ref.watch(settingsProvider.select((s) => s.cardColorAttribute));
});

final showMapBackgroundOnDiveCardsProvider = Provider<bool>((ref) {
  return ref.watch(
    settingsProvider.select((s) => s.showMapBackgroundOnDiveCards),
  );
});

final showPhotoBackgroundOnDiveCardsProvider = Provider<bool>((ref) {
  return ref.watch(
    settingsProvider.select((s) => s.showPhotoBackgroundOnDiveCards),
  );
});

/// The overlay opacity over dive card photos on the dark and light themes.
final cardPhotoOverlayProvider = Provider<({double dark, double light})>((ref) {
  return ref.watch(
    settingsProvider.select(
      (s) => (dark: s.cardPhotoOverlayDark, light: s.cardPhotoOverlayLight),
    ),
  );
});

final showMapBackgroundOnSiteCardsProvider = Provider<bool>((ref) {
  return ref.watch(
    settingsProvider.select((s) => s.showMapBackgroundOnSiteCards),
  );
});

/// Whether flags show beside site locations (issue #4426): the Sites switch
/// since issue #5001.
final showCountryFlagsProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider.select((s) => s.showCountryFlags));
});

/// Whether flags show on dive cards and the dive header (issue #5001).
final showDiveCountryFlagsProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider.select((s) => s.showDiveCountryFlags));
});

/// Whether flags show on buddy rows and the buddy page (issue #5001).
final showBuddyCountryFlagsProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider.select((s) => s.showBuddyCountryFlags));
});

/// Whether flags show on trip rows and trip pages (issue #5001).
final showTripCountryFlagsProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider.select((s) => s.showTripCountryFlags));
});

/// Whether a trip with no chosen cover shows one of its own photos (issue
/// #6062).
final autoTripCoverProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider.select((s) => s.autoTripCover));
});

/// Whether flags show on dive center rows and the dive center page (issue
/// #5333).
final showDiveCenterCountryFlagsProvider = Provider<bool>((ref) {
  return ref.watch(
    settingsProvider.select((s) => s.showDiveCenterCountryFlags),
  );
});

final pinProfileOnScrollProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider.select((s) => s.pinProfileOnScroll));
});

/// Time/Date format convenience providers
final timeFormatProvider = Provider<TimeFormat>((ref) {
  return ref.watch(settingsProvider.select((s) => s.timeFormat));
});

final dateFormatProvider = Provider<DateFormatPreference>((ref) {
  return ref.watch(settingsProvider.select((s) => s.dateFormat));
});

/// The device's region (an ISO 3166 country code such as `CH`), the first
/// one its preferred locales name, or null when the platform names none.
/// The app root invalidates it when the device's locales change, so it is
/// read again then; overridden in tests.
final deviceRegionProvider = Provider<String?>((ref) {
  return firstNamedRegion(
    WidgetsBinding.instance.platformDispatcher.locales.map(
      (locale) => locale.countryCode,
    ),
  );
});

/// The first day of the week in [DateTime.weekday] numbering, or null when
/// the setting is automatic and the device names no region, in which case
/// the app language's own week start applies (issue #4232).
final firstWeekdayProvider = Provider<int?>((ref) {
  return resolveFirstWeekday(
    ref.watch(settingsProvider.select((s) => s.firstDayOfWeek)),
    ref.watch(deviceRegionProvider),
  );
});

/// The active diver's gap threshold for every `DiveTrendChart`.
final trendGapThresholdProvider = Provider<TrendGapThreshold>((ref) {
  return ref.watch(settingsProvider.select((s) => s.trendGapThreshold));
});

/// The active diver's pause length for the checklist re-check.
final checklistRecheckPauseProvider = Provider<ChecklistRecheckPause>((ref) {
  return ref.watch(settingsProvider.select((s) => s.checklistRecheckPause));
});

/// The diver's default equipment view (issue #2628).
final equipmentDefaultStatusesProvider = Provider<Set<EquipmentStatus>>((ref) {
  return ref.watch(settingsProvider.select((s) => s.equipmentDefaultStatuses));
});

final defaultShowLateGasSwitchesProvider = Provider<bool>((ref) {
  return ref.watch(
    settingsProvider.select((s) => s.defaultShowLateGasSwitches),
  );
});

final tissueColorSchemeProvider = Provider<TissueColorScheme>((ref) {
  return ref.watch(settingsProvider.select((s) => s.tissueColorScheme));
});

final tissueVizModeProvider = Provider<TissueVizMode>((ref) {
  return ref.watch(settingsProvider.select((s) => s.tissueVizMode));
});

/// The dive list's view mode, as the diver left it (issue #3748).
///
/// The list's own toggle and Settings > Appearance > Sections both save it
/// through [SettingsNotifier.setDiveListViewMode], so this watches the saved
/// value: it follows a diver switch and a change synced from another device.
/// It watches only its own column, so a write to any other setting leaves
/// it alone. The view modes below follow the same contract.
final diveListViewModeProvider = Provider<ListViewMode>((ref) {
  return ref.watch(settingsProvider.select((s) => s.diveListViewMode));
});

/// The dive list's "group trips" toggle (issue #1193), as the diver left it;
/// same contract as [diveListViewModeProvider].
final diveListGroupTripsProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider.select((s) => s.groupTripsInDiveList));
});

final siteListViewModeProvider = Provider<ListViewMode>((ref) {
  return ref.watch(settingsProvider.select((s) => s.siteListViewMode));
});

final tripListViewModeProvider = Provider<ListViewMode>((ref) {
  return ref.watch(settingsProvider.select((s) => s.tripListViewMode));
});

final equipmentListViewModeProvider = Provider<ListViewMode>((ref) {
  return ref.watch(settingsProvider.select((s) => s.equipmentListViewMode));
});

final buddyListViewModeProvider = Provider<ListViewMode>((ref) {
  return ref.watch(settingsProvider.select((s) => s.buddyListViewMode));
});

final diveCenterListViewModeProvider = Provider<ListViewMode>((ref) {
  return ref.watch(settingsProvider.select((s) => s.diveCenterListViewMode));
});
