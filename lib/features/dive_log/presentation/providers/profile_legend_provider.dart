import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:submersion/core/constants/o2_cell_unit.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/constants/profile_zoom_mode.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

part 'profile_legend_provider.g.dart';

/// Immutable state for dive profile chart legend toggles.
///
/// Separates "primary" toggles (commonly used, always visible) from
/// "secondary" toggles (less common, shown in popover menu).
@immutable
class ProfileLegendState {
  // Right Y-axis metric selection
  final ProfileRightAxisMetric? rightAxisMetric;

  // Whether the user explicitly hid the right axis (chose "None")
  final bool rightAxisHidden;

  // Primary toggles (always visible in legend)
  final bool showTemperature;
  final bool showPressure;
  final bool showCeiling;
  final bool showDecoStops;

  // Secondary toggles (shown in "More" popover)
  final bool showHeartRate;
  final bool showSac;
  final bool showAscentRateColors;

  /// Separate ascent-rate magnitude line (m/min). Its session state seeds from
  /// the persisted [AppSettings.defaultShowAscentRateLine] default; distinct
  /// from [showAscentRateColors], which tints the depth line by velocity band.
  final bool showAscentRateLine;
  final bool showEvents;

  /// Whether the app's own auto-detected events (`EventSource.computed`) are
  /// drawn. A sub-filter of [showEvents]: event markers appear only when
  /// [showEvents] is on, and among those this one hides the computed events
  /// while keeping the computer's own and user events. Seeded off for a dive
  /// that carries imported events so a computer download shows just the
  /// computer's events by default (issue #1523).
  final bool showComputedEvents;

  /// Whether the diver's annotations are drawn (#4109). Independent of
  /// [showEvents], so hiding the computer's events keeps the diver's own.
  final bool showAnnotations;

  /// Whether a linked plan's profile is drawn beside the logged one (#4215).
  /// On by default: the plan is only there when the diver linked one.
  final bool showPlannedProfile;
  final bool showMaxDepthMarker;
  final bool showPressureMarkers;
  final bool showGasSwitchMarkers;

  /// Late and missed deco gas switch bands (#2939). Seeds from
  /// [AppSettings.defaultShowLateGasSwitches].
  final bool showLateGasSwitches;
  final bool showPhotoMarkers;

  // Advanced decompression/gas toggles
  final bool showNdl;
  final bool showPpO2;
  final bool showPpN2;
  final bool showPpHe;
  final bool showMod;
  final bool showDensity;
  final bool showGf;
  final bool showSurfaceGf;
  final bool showMeanDepth;
  final bool showTts;
  final bool showCns;
  final bool showOtu;

  /// Gas time remaining line. Seeds from [AppSettings.defaultShowGtr].
  final bool showGtr;

  /// Per-cell O2 traces, in whichever units the dive carries: ppO2 on the
  /// aggregate's axis (issue #854), raw millivolts on their own (issue #810).
  /// Seeds from the persisted [AppSettings.defaultShowO2CellMv] default, whose
  /// name predates the ppO2 traces (issue #1235).
  final bool showO2Cells;

  /// Which unit the cell traces use on a dive that logs both. Seeds from the
  /// device-local [AppSettings.o2CellUnit].
  final O2CellUnit o2CellUnit;

  /// Isobaric counterdiffusion overlay on the profile (issue #4530). Seeds
  /// from the persisted [AppSettings.defaultShowCounterdiffusion] default.
  final bool showCounterdiffusion;

  /// Whether the counterdiffusion overlay draws every range rather than only
  /// the flagged ones. Seeds from the device-local
  /// [AppSettings.counterdiffusionShowAll].
  final bool counterdiffusionShowAll;

  /// Net buoyancy line on the profile (issue #4593). Seeds from the persisted
  /// [AppSettings.defaultShowBuoyancy] default.
  final bool showBuoyancy;

  /// The three Avelo lines (issue #4664): the computer's buoyancy, gas
  /// remaining and RMV. Each seeds from its persisted default.
  final bool showAveloBuoyancy;
  final bool showAveloGasRemaining;
  final bool showComputerRmv;

  /// The trim line (issue #5098), the angle the computer logged. Seeds from
  /// its persisted default.
  final bool showTrim;

  /// The deco zone line and its entry marker (issue #5275). Seeds from its
  /// persisted default; the planner's graph follows it too.
  final bool showDecoZone;

  // Per-metric data source preferences (session overrides).
  // The ceiling line has no source toggle: every import path stores only the
  // computer's stepped stop depth in `ceiling`, so a "computer" ceiling line
  // would duplicate the deco-stop band. The ceiling line therefore always
  // renders the exact, continuous calculated curve (see issue #755).
  final MetricDataSource ndlSource;
  final MetricDataSource ttsSource;
  final MetricDataSource cnsSource;
  final MetricDataSource decoStopSource;
  final MetricDataSource gtrSource;

  // Per-tank visibility (keyed by tank ID). Hides the tank's pressure trace
  // on multi-tank dives and its gas-switch markers on gas-switch dives.
  // Holds only the choices the user made this session: a tank with no entry
  // falls back to a default (see [isTankPressureVisible]).
  final Map<String, bool> showTankPressure;

  // Gas timeline strip visibility
  final bool showGas;

  // Collapsible section expanded/collapsed state (session-only)
  final Map<String, bool> sectionExpanded;

  /// Whether secondary-axis metric overlays follow the visible depth window
  /// when zoomed, instead of magnifying with the depth axis and potentially
  /// leaving the viewport. Seeds from the diver's saved
  /// [AppSettings.profileMetricsFollowViewport]; this is a rendering mode, not
  /// a series toggle, so it is excluded from [activeSecondaryCount].
  final bool metricsFollowViewport;

  /// Whether zooming scales the time axis alone, keeping the whole depth range
  /// (issue #5069). Seeds from [AppSettings.profileZoomTimeOnly]; with
  /// [metricsFollowViewport] it makes up this session's [zoomMode].
  final bool zoomTimeOnly;

  /// This session's Zoom choice, read from the two flags.
  ProfileZoomMode get zoomMode => ProfileZoomMode.fromFlags(
    timeOnly: zoomTimeOnly,
    followViewport: metricsFollowViewport,
  );

  /// Whether the fullscreen profile's cursor tooltip follows the mouse
  /// (or playback position) versus staying docked in a fixed corner. The
  /// fixed placement never occludes the plot near the cursor, at the cost
  /// of not sitting right next to the value it describes (issue #2228
  /// follow-up).
  final bool tooltipFollowsCursor;

  const ProfileLegendState({
    this.rightAxisMetric,
    this.rightAxisHidden = false,
    this.showTemperature = true,
    this.showPressure = false,
    this.showCeiling = true,
    this.showDecoStops = true,
    this.showHeartRate = false,
    this.showSac = false,
    this.showAscentRateColors = false,
    this.showAscentRateLine = false,
    this.showEvents = true,
    this.showComputedEvents = true,
    this.showAnnotations = true,
    this.showPlannedProfile = true,
    this.showMaxDepthMarker = true,
    this.showPressureMarkers = true,
    this.showGasSwitchMarkers = true,
    this.showLateGasSwitches = true,
    this.showPhotoMarkers = true,
    this.showNdl = false,
    this.showPpO2 = false,
    this.showPpN2 = false,
    this.showPpHe = false,
    this.showMod = false,
    this.showDensity = false,
    this.showGf = false,
    this.showSurfaceGf = false,
    this.showMeanDepth = false,
    this.showTts = false,
    this.showCns = false,
    this.showOtu = false,
    this.showO2Cells = false,
    this.o2CellUnit = O2CellUnit.ppO2,
    this.showCounterdiffusion = false,
    this.showBuoyancy = false,
    this.showAveloBuoyancy = false,
    this.showAveloGasRemaining = false,
    this.showComputerRmv = false,
    this.showTrim = false,
    this.showDecoZone = false,
    this.counterdiffusionShowAll = false,
    this.showGtr = false,
    // Same per-metric default as AppSettings (#1859); build() seeds from
    // settings, so these only apply to reset() and a state built without them.
    this.ndlSource = MetricDataSource.computer,
    this.ttsSource = MetricDataSource.computer,
    this.cnsSource = MetricDataSource.computer,
    this.decoStopSource = MetricDataSource.computer,
    this.gtrSource = MetricDataSource.computer,
    this.showTankPressure = const {},
    this.showGas = true,
    this.sectionExpanded = const {
      'overlays': true,
      'decompression': true,
      'markers': false,
      'tanks': true,
      'gasAnalysis': false,
      'other': false,
      'tankPressures': true,
      'display': false,
    },
    this.metricsFollowViewport = false,
    this.zoomTimeOnly = false,
    this.tooltipFollowsCursor = true,
  });

  /// Count of active secondary toggles (for badge display)
  int get activeSecondaryCount {
    var count = 0;
    if (showCeiling) count++;
    if (showDecoStops) count++;
    if (showHeartRate) count++;
    if (showSac) count++;
    if (showAscentRateColors) count++;
    if (showAscentRateLine) count++;
    if (showMaxDepthMarker) count++;
    if (showPressureMarkers) count++;
    if (showGasSwitchMarkers) count++;
    if (showLateGasSwitches) count++;
    if (showPhotoMarkers) count++;
    if (showNdl) count++;
    if (showPpO2) count++;
    if (showPpN2) count++;
    if (showPpHe) count++;
    if (showMod) count++;
    if (showDensity) count++;
    if (showGf) count++;
    if (showSurfaceGf) count++;
    if (showMeanDepth) count++;
    if (showTts) count++;
    if (showCns) count++;
    if (showOtu) count++;
    if (showO2Cells) count++;
    if (showCounterdiffusion) count++;
    if (showBuoyancy) count++;
    if (showAveloBuoyancy) count++;
    if (showAveloGasRemaining) count++;
    if (showComputerRmv) count++;
    if (showTrim) count++;
    if (showDecoZone) count++;
    if (showGtr) count++;
    count += showTankPressure.values.where((v) => v).length;
    return count;
  }

  /// Whether any secondary toggle is active
  bool get hasActiveSecondary => activeSecondaryCount > 0;

  /// Whether [tankId]'s pressure trace is drawn: the user's own choice for
  /// that tank when they made one, otherwise the Pressure default seeded from
  /// [AppSettings.defaultShowPressure] (issue #1999).
  bool isTankPressureVisible(String tankId) =>
      showTankPressure[tankId] ?? showPressure;

  ProfileLegendState copyWith({
    ProfileRightAxisMetric? rightAxisMetric,
    bool clearRightAxisMetric = false,
    bool? rightAxisHidden,
    bool? showTemperature,
    bool? showPressure,
    bool? showCeiling,
    bool? showDecoStops,
    bool? showHeartRate,
    bool? showSac,
    bool? showAscentRateColors,
    bool? showAscentRateLine,
    bool? showEvents,
    bool? showComputedEvents,
    bool? showAnnotations,
    bool? showPlannedProfile,
    bool? showMaxDepthMarker,
    bool? showPressureMarkers,
    bool? showGasSwitchMarkers,
    bool? showLateGasSwitches,
    bool? showPhotoMarkers,
    bool? showNdl,
    bool? showPpO2,
    bool? showPpN2,
    bool? showPpHe,
    bool? showMod,
    bool? showDensity,
    bool? showGf,
    bool? showSurfaceGf,
    bool? showMeanDepth,
    bool? showTts,
    bool? showCns,
    bool? showOtu,
    bool? showO2Cells,
    O2CellUnit? o2CellUnit,
    bool? showCounterdiffusion,
    bool? showBuoyancy,
    bool? showAveloBuoyancy,
    bool? showAveloGasRemaining,
    bool? showComputerRmv,
    bool? showTrim,
    bool? showDecoZone,
    bool? counterdiffusionShowAll,
    bool? showGtr,
    MetricDataSource? ndlSource,
    MetricDataSource? ttsSource,
    MetricDataSource? cnsSource,
    MetricDataSource? decoStopSource,
    MetricDataSource? gtrSource,
    Map<String, bool>? showTankPressure,
    bool? showGas,
    Map<String, bool>? sectionExpanded,
    bool? metricsFollowViewport,
    bool? zoomTimeOnly,
    bool? tooltipFollowsCursor,
  }) {
    return ProfileLegendState(
      rightAxisMetric: clearRightAxisMetric
          ? null
          : (rightAxisMetric ?? this.rightAxisMetric),
      rightAxisHidden: rightAxisHidden ?? this.rightAxisHidden,
      showTemperature: showTemperature ?? this.showTemperature,
      showPressure: showPressure ?? this.showPressure,
      showCeiling: showCeiling ?? this.showCeiling,
      showDecoStops: showDecoStops ?? this.showDecoStops,
      showHeartRate: showHeartRate ?? this.showHeartRate,
      showSac: showSac ?? this.showSac,
      showAscentRateColors: showAscentRateColors ?? this.showAscentRateColors,
      showAscentRateLine: showAscentRateLine ?? this.showAscentRateLine,
      showEvents: showEvents ?? this.showEvents,
      showComputedEvents: showComputedEvents ?? this.showComputedEvents,
      showAnnotations: showAnnotations ?? this.showAnnotations,
      showPlannedProfile: showPlannedProfile ?? this.showPlannedProfile,
      showMaxDepthMarker: showMaxDepthMarker ?? this.showMaxDepthMarker,
      showPressureMarkers: showPressureMarkers ?? this.showPressureMarkers,
      showGasSwitchMarkers: showGasSwitchMarkers ?? this.showGasSwitchMarkers,
      showLateGasSwitches: showLateGasSwitches ?? this.showLateGasSwitches,
      showPhotoMarkers: showPhotoMarkers ?? this.showPhotoMarkers,
      showNdl: showNdl ?? this.showNdl,
      showPpO2: showPpO2 ?? this.showPpO2,
      showPpN2: showPpN2 ?? this.showPpN2,
      showPpHe: showPpHe ?? this.showPpHe,
      showMod: showMod ?? this.showMod,
      showDensity: showDensity ?? this.showDensity,
      showGf: showGf ?? this.showGf,
      showSurfaceGf: showSurfaceGf ?? this.showSurfaceGf,
      showMeanDepth: showMeanDepth ?? this.showMeanDepth,
      showTts: showTts ?? this.showTts,
      showCns: showCns ?? this.showCns,
      showOtu: showOtu ?? this.showOtu,
      showO2Cells: showO2Cells ?? this.showO2Cells,
      o2CellUnit: o2CellUnit ?? this.o2CellUnit,
      showCounterdiffusion: showCounterdiffusion ?? this.showCounterdiffusion,
      showBuoyancy: showBuoyancy ?? this.showBuoyancy,
      showAveloBuoyancy: showAveloBuoyancy ?? this.showAveloBuoyancy,
      showAveloGasRemaining:
          showAveloGasRemaining ?? this.showAveloGasRemaining,
      showComputerRmv: showComputerRmv ?? this.showComputerRmv,
      showTrim: showTrim ?? this.showTrim,
      showDecoZone: showDecoZone ?? this.showDecoZone,
      counterdiffusionShowAll:
          counterdiffusionShowAll ?? this.counterdiffusionShowAll,
      showGtr: showGtr ?? this.showGtr,
      ndlSource: ndlSource ?? this.ndlSource,
      ttsSource: ttsSource ?? this.ttsSource,
      cnsSource: cnsSource ?? this.cnsSource,
      decoStopSource: decoStopSource ?? this.decoStopSource,
      gtrSource: gtrSource ?? this.gtrSource,
      showTankPressure: showTankPressure ?? this.showTankPressure,
      showGas: showGas ?? this.showGas,
      sectionExpanded: sectionExpanded ?? this.sectionExpanded,
      metricsFollowViewport:
          metricsFollowViewport ?? this.metricsFollowViewport,
      zoomTimeOnly: zoomTimeOnly ?? this.zoomTimeOnly,
      tooltipFollowsCursor: tooltipFollowsCursor ?? this.tooltipFollowsCursor,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ProfileLegendState &&
          runtimeType == other.runtimeType &&
          rightAxisMetric == other.rightAxisMetric &&
          rightAxisHidden == other.rightAxisHidden &&
          showTemperature == other.showTemperature &&
          showPressure == other.showPressure &&
          showCeiling == other.showCeiling &&
          showDecoStops == other.showDecoStops &&
          showHeartRate == other.showHeartRate &&
          showSac == other.showSac &&
          showAscentRateColors == other.showAscentRateColors &&
          showAscentRateLine == other.showAscentRateLine &&
          showEvents == other.showEvents &&
          showComputedEvents == other.showComputedEvents &&
          showAnnotations == other.showAnnotations &&
          showPlannedProfile == other.showPlannedProfile &&
          showMaxDepthMarker == other.showMaxDepthMarker &&
          showPressureMarkers == other.showPressureMarkers &&
          showGasSwitchMarkers == other.showGasSwitchMarkers &&
          showLateGasSwitches == other.showLateGasSwitches &&
          showPhotoMarkers == other.showPhotoMarkers &&
          showNdl == other.showNdl &&
          showPpO2 == other.showPpO2 &&
          showPpN2 == other.showPpN2 &&
          showPpHe == other.showPpHe &&
          showMod == other.showMod &&
          showDensity == other.showDensity &&
          showGf == other.showGf &&
          showSurfaceGf == other.showSurfaceGf &&
          showMeanDepth == other.showMeanDepth &&
          showTts == other.showTts &&
          showCns == other.showCns &&
          showOtu == other.showOtu &&
          showO2Cells == other.showO2Cells &&
          o2CellUnit == other.o2CellUnit &&
          showCounterdiffusion == other.showCounterdiffusion &&
          showBuoyancy == other.showBuoyancy &&
          showAveloBuoyancy == other.showAveloBuoyancy &&
          showAveloGasRemaining == other.showAveloGasRemaining &&
          showComputerRmv == other.showComputerRmv &&
          showTrim == other.showTrim &&
          showDecoZone == other.showDecoZone &&
          counterdiffusionShowAll == other.counterdiffusionShowAll &&
          showGtr == other.showGtr &&
          ndlSource == other.ndlSource &&
          ttsSource == other.ttsSource &&
          cnsSource == other.cnsSource &&
          decoStopSource == other.decoStopSource &&
          gtrSource == other.gtrSource &&
          mapEquals(showTankPressure, other.showTankPressure) &&
          showGas == other.showGas &&
          metricsFollowViewport == other.metricsFollowViewport &&
          zoomTimeOnly == other.zoomTimeOnly &&
          tooltipFollowsCursor == other.tooltipFollowsCursor &&
          mapEquals(sectionExpanded, other.sectionExpanded);

  @override
  int get hashCode => Object.hashAll([
    rightAxisMetric,
    rightAxisHidden,
    showTemperature,
    showPressure,
    showCeiling,
    showDecoStops,
    showHeartRate,
    showSac,
    showAscentRateColors,
    showAscentRateLine,
    showEvents,
    showComputedEvents,
    showAnnotations,
    showPlannedProfile,
    showMaxDepthMarker,
    showPressureMarkers,
    showGasSwitchMarkers,
    showLateGasSwitches,
    showPhotoMarkers,
    showNdl,
    showPpO2,
    showPpN2,
    showPpHe,
    showMod,
    showDensity,
    showGf,
    showSurfaceGf,
    showMeanDepth,
    showTts,
    showCns,
    showOtu,
    showO2Cells,
    o2CellUnit,
    showCounterdiffusion,
    counterdiffusionShowAll,
    showBuoyancy,
    showAveloBuoyancy,
    showAveloGasRemaining,
    showComputerRmv,
    showTrim,
    showDecoZone,
    showGtr,
    ndlSource,
    ttsSource,
    cnsSource,
    decoStopSource,
    gtrSource,
    Object.hashAllUnordered(
      showTankPressure.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    showGas,
    metricsFollowViewport,
    zoomTimeOnly,
    tooltipFollowsCursor,
    Object.hashAllUnordered(
      sectionExpanded.entries.map((e) => Object.hash(e.key, e.value)),
    ),
  ]);
}

/// Provider for managing dive profile legend toggle state.
///
/// Usage:
/// ```dart
/// final legendState = ref.watch(profileLegendProvider);
/// final legendNotifier = ref.read(profileLegendProvider.notifier);
/// legendNotifier.toggleTemperature();
/// ```
@riverpod
class ProfileLegend extends _$ProfileLegend {
  @override
  ProfileLegendState build() {
    // Initialize from user settings. Select ONLY the default-visibility
    // fields consumed below: watching the whole settingsProvider would
    // rebuild this provider (discarding the session's toggle state) on any
    // unrelated settings write, e.g. persisting the fullscreen readout
    // card position on drag end.
    final settings = ref.watch(
      settingsProvider.select(
        (s) => (
          defaultShowTemperature: s.defaultShowTemperature,
          defaultShowPressure: s.defaultShowPressure,
          showCeilingOnProfile: s.showCeilingOnProfile,
          showDecoStopsOnProfile: s.showDecoStopsOnProfile,
          defaultShowHeartRate: s.defaultShowHeartRate,
          defaultShowSac: s.defaultShowSac,
          showAscentRateColors: s.showAscentRateColors,
          defaultShowAscentRateLine: s.defaultShowAscentRateLine,
          defaultShowEvents: s.defaultShowEvents,
          showMaxDepthMarker: s.showMaxDepthMarker,
          showPressureThresholdMarkers: s.showPressureThresholdMarkers,
          defaultShowGasSwitchMarkers: s.defaultShowGasSwitchMarkers,
          defaultShowLateGasSwitches: s.defaultShowLateGasSwitches,
          defaultShowPhotoMarkers: s.defaultShowPhotoMarkers,
          defaultShowGasTimeline: s.defaultShowGasTimeline,
          defaultShowO2CellMv: s.defaultShowO2CellMv,
          defaultShowCounterdiffusion: s.defaultShowCounterdiffusion,
          defaultShowBuoyancy: s.defaultShowBuoyancy,
          defaultShowAveloBuoyancy: s.defaultShowAveloBuoyancy,
          defaultShowAveloGasRemaining: s.defaultShowAveloGasRemaining,
          defaultShowComputerRmv: s.defaultShowComputerRmv,
          defaultShowTrim: s.defaultShowTrim,
          defaultShowDecoZone: s.defaultShowDecoZone,
          showNdlOnProfile: s.showNdlOnProfile,
          defaultShowPpO2: s.defaultShowPpO2,
          defaultShowPpN2: s.defaultShowPpN2,
          defaultShowPpHe: s.defaultShowPpHe,
          defaultShowGasDensity: s.defaultShowGasDensity,
          defaultShowGf: s.defaultShowGf,
          defaultShowSurfaceGf: s.defaultShowSurfaceGf,
          defaultShowMeanDepth: s.defaultShowMeanDepth,
          defaultShowTts: s.defaultShowTts,
          defaultShowGtr: s.defaultShowGtr,
          defaultShowCns: s.defaultShowCns,
          defaultShowOtu: s.defaultShowOtu,
          defaultNdlSource: s.defaultNdlSource,
          defaultTtsSource: s.defaultTtsSource,
          defaultGtrSource: s.defaultGtrSource,
          defaultCnsSource: s.defaultCnsSource,
          defaultDecoStopSource: s.defaultDecoStopSource,
          profileMetricsFollowViewport: s.profileMetricsFollowViewport,
          profileZoomTimeOnly: s.profileZoomTimeOnly,
        ),
      ),
    );
    // The cell unit is written from the chart itself (chart options dialog),
    // so watching it would rebuild this provider, and so reset every session
    // toggle, including the cell traces, on the very pick that persists it.
    // Seed it once and apply later changes in place instead.
    ref.listen(
      settingsProvider.select((s) => s.o2CellUnit),
      (_, unit) => state = state.copyWith(o2CellUnit: unit),
    );
    // Written from the chart options dialog the same way, so it is seeded
    // once and kept in sync in place rather than watched.
    ref.listen(
      settingsProvider.select((s) => s.counterdiffusionShowAll),
      (_, showAll) => state = state.copyWith(counterdiffusionShowAll: showAll),
    );
    return ProfileLegendState(
      // rightAxisMetric is null initially - uses setting default via fallback
      showTemperature: settings.defaultShowTemperature,
      showPressure: settings.defaultShowPressure,
      showCeiling: settings.showCeilingOnProfile,
      showDecoStops: settings.showDecoStopsOnProfile,
      showHeartRate: settings.defaultShowHeartRate,
      showSac: settings.defaultShowSac,
      showAscentRateColors: settings.showAscentRateColors,
      showAscentRateLine: settings.defaultShowAscentRateLine,
      showEvents: settings.defaultShowEvents,
      showMaxDepthMarker: settings.showMaxDepthMarker,
      showPressureMarkers: settings.showPressureThresholdMarkers,
      showGasSwitchMarkers: settings.defaultShowGasSwitchMarkers,
      showLateGasSwitches: settings.defaultShowLateGasSwitches,
      showPhotoMarkers: settings.defaultShowPhotoMarkers,
      showGas: settings.defaultShowGasTimeline,
      showO2Cells: settings.defaultShowO2CellMv,
      o2CellUnit: ref.read(settingsProvider).o2CellUnit,
      showCounterdiffusion: settings.defaultShowCounterdiffusion,
      showBuoyancy: settings.defaultShowBuoyancy,
      showAveloBuoyancy: settings.defaultShowAveloBuoyancy,
      showAveloGasRemaining: settings.defaultShowAveloGasRemaining,
      showComputerRmv: settings.defaultShowComputerRmv,
      showTrim: settings.defaultShowTrim,
      showDecoZone: settings.defaultShowDecoZone,
      counterdiffusionShowAll: ref
          .read(settingsProvider)
          .counterdiffusionShowAll,
      showNdl: settings.showNdlOnProfile,
      showPpO2: settings.defaultShowPpO2,
      showPpN2: settings.defaultShowPpN2,
      showPpHe: settings.defaultShowPpHe,
      showMod: false, // MOD not in settings yet
      showDensity: settings.defaultShowGasDensity,
      showGf: settings.defaultShowGf,
      showSurfaceGf: settings.defaultShowSurfaceGf,
      showMeanDepth: settings.defaultShowMeanDepth,
      showTts: settings.defaultShowTts,
      showCns: settings.defaultShowCns,
      showOtu: settings.defaultShowOtu,
      showGtr: settings.defaultShowGtr,
      ndlSource: settings.defaultNdlSource,
      ttsSource: settings.defaultTtsSource,
      cnsSource: settings.defaultCnsSource,
      decoStopSource: settings.defaultDecoStopSource,
      gtrSource: settings.defaultGtrSource,
      metricsFollowViewport: settings.profileMetricsFollowViewport,
      zoomTimeOnly: settings.profileZoomTimeOnly,
    );
  }

  /// Choose what zooming scales for this chart session only, leaving the
  /// saved default untouched. Time only keeps the viewport flag, so going
  /// back to a both-axes mode restores it.
  void setZoomMode(ProfileZoomMode mode) {
    state = switch (mode) {
      ProfileZoomMode.timeOnly => state.copyWith(zoomTimeOnly: true),
      ProfileZoomMode.keepOverlaysInView => state.copyWith(
        zoomTimeOnly: false,
        metricsFollowViewport: true,
      ),
      ProfileZoomMode.magnifyOverlays => state.copyWith(
        zoomTimeOnly: false,
        metricsFollowViewport: false,
      ),
    };
  }

  /// Flip the fullscreen tooltip between cursor-following and a fixed,
  /// non-occluding corner placement, for this chart session only.
  void toggleTooltipFollowsCursor() {
    state = state.copyWith(tooltipFollowsCursor: !state.tooltipFollowsCursor);
  }

  /// Set the right axis metric for this session (also un-hides it), and turn
  /// its line on: the axis only shows a metric whose line is drawn (#5012).
  void setRightAxisMetric(ProfileRightAxisMetric? metric) {
    if (metric == null) {
      state = state.copyWith(clearRightAxisMetric: true);
    } else {
      state = _withLineOn(
        state.copyWith(rightAxisMetric: metric, rightAxisHidden: false),
        metric,
      );
    }
  }

  /// [s] with [metric]'s line toggled on. Pressure shows every tank, since
  /// a tank the diver hid would keep the axis off pressure. O2 cells switch
  /// to millivolts for this session, the unit their axis is in.
  static ProfileLegendState _withLineOn(
    ProfileLegendState s,
    ProfileRightAxisMetric metric,
  ) => switch (metric) {
    ProfileRightAxisMetric.temperature => s.copyWith(showTemperature: true),
    ProfileRightAxisMetric.pressure => s.copyWith(
      showPressure: true,
      showTankPressure: const {},
    ),
    ProfileRightAxisMetric.heartRate => s.copyWith(showHeartRate: true),
    ProfileRightAxisMetric.sac => s.copyWith(showSac: true),
    ProfileRightAxisMetric.ascentRate => s.copyWith(showAscentRateLine: true),
    ProfileRightAxisMetric.ndl => s.copyWith(showNdl: true),
    ProfileRightAxisMetric.ppO2 => s.copyWith(showPpO2: true),
    ProfileRightAxisMetric.ppN2 => s.copyWith(showPpN2: true),
    ProfileRightAxisMetric.ppHe => s.copyWith(showPpHe: true),
    ProfileRightAxisMetric.gasDensity => s.copyWith(showDensity: true),
    ProfileRightAxisMetric.gf => s.copyWith(showGf: true),
    ProfileRightAxisMetric.surfaceGf => s.copyWith(showSurfaceGf: true),
    ProfileRightAxisMetric.meanDepth => s.copyWith(showMeanDepth: true),
    ProfileRightAxisMetric.tts => s.copyWith(showTts: true),
    ProfileRightAxisMetric.cns => s.copyWith(showCns: true),
    ProfileRightAxisMetric.otu => s.copyWith(showOtu: true),
    ProfileRightAxisMetric.o2CellMv => s.copyWith(
      showO2Cells: true,
      o2CellUnit: O2CellUnit.millivolts,
    ),
    ProfileRightAxisMetric.gtr => s.copyWith(showGtr: true),
    ProfileRightAxisMetric.buoyancy => s.copyWith(showBuoyancy: true),
    ProfileRightAxisMetric.aveloBuoyancy => s.copyWith(showAveloBuoyancy: true),
    ProfileRightAxisMetric.aveloGasRemaining => s.copyWith(
      showAveloGasRemaining: true,
    ),
    ProfileRightAxisMetric.computerRmv => s.copyWith(showComputerRmv: true),
    ProfileRightAxisMetric.trim => s.copyWith(showTrim: true),
  };

  /// Explicitly hide the right axis ("None" selection)
  void hideRightAxis() {
    state = state.copyWith(rightAxisHidden: true, clearRightAxisMetric: true);
  }

  /// The preferred right axis metric (session override or settings default).
  /// Returns null when the user has explicitly chosen "None".
  ProfileRightAxisMetric? getEffectiveRightAxisMetric() =>
      effectiveRightAxisMetricOf(
        state,
        ref.read(settingsProvider).defaultRightAxisMetric,
      );

  // Primary toggle methods
  void toggleTemperature() {
    state = state.copyWith(showTemperature: !state.showTemperature);
  }

  void togglePressure() {
    state = state.copyWith(showPressure: !state.showPressure);
  }

  void toggleCeiling() {
    state = state.copyWith(showCeiling: !state.showCeiling);
  }

  void toggleDecoStops() {
    state = state.copyWith(showDecoStops: !state.showDecoStops);
  }

  // Secondary toggle methods
  void toggleHeartRate() {
    state = state.copyWith(showHeartRate: !state.showHeartRate);
  }

  void toggleSac() {
    state = state.copyWith(showSac: !state.showSac);
  }

  void toggleAscentRateColors() {
    state = state.copyWith(showAscentRateColors: !state.showAscentRateColors);
  }

  void toggleAscentRateLine() {
    state = state.copyWith(showAscentRateLine: !state.showAscentRateLine);
  }

  void toggleEvents() {
    state = state.copyWith(showEvents: !state.showEvents);
  }

  void toggleAnnotations() {
    state = state.copyWith(showAnnotations: !state.showAnnotations);
  }

  void togglePlannedProfile() {
    state = state.copyWith(showPlannedProfile: !state.showPlannedProfile);
  }

  /// Records that the user has explicitly set the computed-events toggle, so
  /// [seedComputedEventsVisibility] stops overriding their choice.
  bool _computedEventsUserSet = false;

  /// True until the user first toggles computed-events visibility this session.
  /// While true the chart mirrors [seedComputedEventsVisibility]'s decision on
  /// its own first frame, so the computed markers never flash before the
  /// post-frame seed lands (issue #1523).
  bool get computedEventsFollowsDive => !_computedEventsUserSet;

  void toggleComputedEvents() {
    _computedEventsUserSet = true;
    state = state.copyWith(showComputedEvents: !state.showComputedEvents);
  }

  /// Seed the computed-events toggle from the dive: off when the dive carries
  /// the computer's own (imported) events, on otherwise (issue #1523). A no-op
  /// once the user has touched the toggle this session.
  void seedComputedEventsVisibility({required bool diveHasImportedEvents}) {
    if (_computedEventsUserSet) return;
    final visible = !diveHasImportedEvents;
    if (state.showComputedEvents != visible) {
      state = state.copyWith(showComputedEvents: visible);
    }
  }

  void toggleMaxDepthMarker() {
    state = state.copyWith(showMaxDepthMarker: !state.showMaxDepthMarker);
  }

  void togglePressureMarkers() {
    state = state.copyWith(showPressureMarkers: !state.showPressureMarkers);
  }

  void toggleGasSwitchMarkers() {
    state = state.copyWith(showGasSwitchMarkers: !state.showGasSwitchMarkers);
  }

  void toggleLateGasSwitches() {
    state = state.copyWith(showLateGasSwitches: !state.showLateGasSwitches);
  }

  void togglePhotoMarkers() {
    state = state.copyWith(showPhotoMarkers: !state.showPhotoMarkers);
  }

  // Advanced decompression/gas toggle methods
  void toggleNdl() {
    state = state.copyWith(showNdl: !state.showNdl);
  }

  void togglePpO2() {
    state = state.copyWith(showPpO2: !state.showPpO2);
  }

  void togglePpN2() {
    state = state.copyWith(showPpN2: !state.showPpN2);
  }

  void togglePpHe() {
    state = state.copyWith(showPpHe: !state.showPpHe);
  }

  void toggleMod() {
    state = state.copyWith(showMod: !state.showMod);
  }

  void toggleDensity() {
    state = state.copyWith(showDensity: !state.showDensity);
  }

  void toggleGf() {
    state = state.copyWith(showGf: !state.showGf);
  }

  void toggleSurfaceGf() {
    state = state.copyWith(showSurfaceGf: !state.showSurfaceGf);
  }

  void toggleMeanDepth() {
    state = state.copyWith(showMeanDepth: !state.showMeanDepth);
  }

  void toggleTts() {
    state = state.copyWith(showTts: !state.showTts);
  }

  void toggleGtr() {
    state = state.copyWith(showGtr: !state.showGtr);
  }

  void toggleCns() {
    state = state.copyWith(showCns: !state.showCns);
  }

  void toggleOtu() {
    state = state.copyWith(showOtu: !state.showOtu);
  }

  void toggleO2Cells() {
    state = state.copyWith(showO2Cells: !state.showO2Cells);
  }

  void setO2CellUnit(O2CellUnit unit) {
    state = state.copyWith(o2CellUnit: unit);
  }

  void toggleCounterdiffusion() {
    state = state.copyWith(showCounterdiffusion: !state.showCounterdiffusion);
  }

  void toggleBuoyancy() {
    state = state.copyWith(showBuoyancy: !state.showBuoyancy);
  }

  void toggleAveloBuoyancy() {
    state = state.copyWith(showAveloBuoyancy: !state.showAveloBuoyancy);
  }

  void toggleAveloGasRemaining() {
    state = state.copyWith(showAveloGasRemaining: !state.showAveloGasRemaining);
  }

  void toggleComputerRmv() {
    state = state.copyWith(showComputerRmv: !state.showComputerRmv);
  }

  void toggleTrim() {
    state = state.copyWith(showTrim: !state.showTrim);
  }

  void toggleDecoZone() {
    state = state.copyWith(showDecoZone: !state.showDecoZone);
  }

  void setCounterdiffusionShowAll(bool showAll) {
    state = state.copyWith(counterdiffusionShowAll: showAll);
  }

  // Data source set methods (for SegmentedButton)
  void setDecoStopSource(MetricDataSource source) {
    state = state.copyWith(decoStopSource: source);
  }

  void setNdlSource(MetricDataSource source) {
    state = state.copyWith(ndlSource: source);
  }

  void setTtsSource(MetricDataSource source) {
    state = state.copyWith(ttsSource: source);
  }

  void setGtrSource(MetricDataSource source) {
    state = state.copyWith(gtrSource: source);
  }

  void setCnsSource(MetricDataSource source) {
    state = state.copyWith(cnsSource: source);
  }

  // Section expand/collapse
  void toggleSection(String sectionKey) {
    final current = state.sectionExpanded[sectionKey] ?? false;
    state = state.copyWith(
      sectionExpanded: {...state.sectionExpanded, sectionKey: !current},
    );
  }

  /// Set a section's expanded state directly (avoids toggle desync risk)
  void setSectionExpanded(String sectionKey, bool expanded) {
    state = state.copyWith(
      sectionExpanded: {...state.sectionExpanded, sectionKey: expanded},
    );
  }

  /// Toggle visibility of the gas-usage timeline strip below the chart.
  void toggleGas() {
    state = state.copyWith(showGas: !state.showGas);
  }

  /// Flip one tank's checkbox. [visibleByDefault] is what the checkbox shows
  /// before the user has touched it: the Pressure default for a pressure
  /// trace, and visible for a cylinder's gas-switch markers.
  void toggleTankPressure(String tankId, {bool visibleByDefault = true}) {
    final current = state.showTankPressure[tankId] ?? visibleByDefault;
    state = state.copyWith(
      showTankPressure: {...state.showTankPressure, tankId: !current},
    );
  }

  /// Reset all toggles and sources to the diver's settings, the same state
  /// [build] seeds. Rebuilding rather than assigning `const
  /// ProfileLegendState()` keeps a diver who stored Calculated from being
  /// moved to the constructor's computer default (#1859).
  void reset() {
    _computedEventsUserSet = false;
    ref.invalidateSelf();
  }
}

/// The right-axis metric [state] prefers: none when the diver hid the axis,
/// else the session's pick, else [defaultMetric] from settings. The chart
/// shows it only while its line is drawn, and otherwise moves the axis to a
/// line that is (#5012).
ProfileRightAxisMetric? effectiveRightAxisMetricOf(
  ProfileLegendState state,
  ProfileRightAxisMetric defaultMetric,
) => state.rightAxisHidden ? null : (state.rightAxisMetric ?? defaultMetric);
