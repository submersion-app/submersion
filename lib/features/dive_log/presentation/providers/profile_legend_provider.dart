import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:submersion/core/constants/o2_cell_unit.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/constants/profile_zoom_mode.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_state.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

export 'package:submersion/features/dive_log/presentation/providers/profile_legend_state.dart';

part 'profile_legend_provider.g.dart';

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
          defaultShowEstimatedTankPressure: s.defaultShowEstimatedTankPressure,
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
      showEstimatedTankPressure: settings.defaultShowEstimatedTankPressure,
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
/// else the session's pick, else the metric of the preset in effect, else
/// [defaultMetric] from settings. The chart
/// shows it only while its line is drawn, and otherwise moves the axis to a
/// line that is (#5012).
ProfileRightAxisMetric? effectiveRightAxisMetricOf(
  ProfileLegendState state,
  ProfileRightAxisMetric defaultMetric,
) => state.rightAxisHidden
    ? null
    : (state.rightAxisMetric ?? state.presetRightAxisMetric ?? defaultMetric);
