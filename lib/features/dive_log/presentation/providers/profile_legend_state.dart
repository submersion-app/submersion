import 'package:flutter/foundation.dart';

import 'package:submersion/core/constants/o2_cell_unit.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/constants/profile_zoom_mode.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';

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

  /// The chart preset in effect (issue #5504): the one whose values were
  /// last loaded, picked by hand or saved from the chart. Default until a
  /// dive calls for another.
  final String presetId;

  /// The preset for the dive on screen hinges on something still loading
  /// (its deco verdict, or the preset list). The switches a preset holds
  /// are all off meanwhile, so the chart draws the depth line alone; the
  /// notifier holds the real ones aside.
  final bool presetPending;

  /// The right axis metric of the preset in effect, used when the session
  /// has not picked one ([rightAxisMetric]). Null on a chart state no
  /// preset was loaded into, which falls back to the settings default.
  final ProfileRightAxisMetric? presetRightAxisMetric;

  /// Whether tank pressure between a computer's samples is drawn as an
  /// estimate (issue #731). Seeds from
  /// [AppSettings.defaultShowEstimatedTankPressure]; held by a preset.
  final bool showEstimatedTankPressure;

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
    this.presetId = kDefaultChartPresetId,
    this.presetPending = false,
    this.presetRightAxisMetric,
    this.showEstimatedTankPressure = true,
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
    String? presetId,
    bool? presetPending,
    ProfileRightAxisMetric? presetRightAxisMetric,
    bool? showEstimatedTankPressure,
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
      presetId: presetId ?? this.presetId,
      presetPending: presetPending ?? this.presetPending,
      presetRightAxisMetric:
          presetRightAxisMetric ?? this.presetRightAxisMetric,
      showEstimatedTankPressure:
          showEstimatedTankPressure ?? this.showEstimatedTankPressure,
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
          presetId == other.presetId &&
          presetPending == other.presetPending &&
          presetRightAxisMetric == other.presetRightAxisMetric &&
          showEstimatedTankPressure == other.showEstimatedTankPressure &&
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
    presetId,
    presetPending,
    presetRightAxisMetric,
    showEstimatedTankPressure,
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
