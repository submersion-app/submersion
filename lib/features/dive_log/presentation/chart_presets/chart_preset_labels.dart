import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_switch.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The name of a right axis metric, as the preset editor's axis choice
/// shows it.
String profileRightAxisMetricLabel(
  AppLocalizations l10n,
  ProfileRightAxisMetric metric,
) {
  return switch (metric) {
    ProfileRightAxisMetric.temperature => l10n.enum_profileMetric_temperature,
    ProfileRightAxisMetric.pressure => l10n.enum_profileMetric_pressure,
    ProfileRightAxisMetric.heartRate => l10n.enum_profileMetric_heartRate,
    ProfileRightAxisMetric.sac => l10n.enum_profileMetric_sacRate,
    ProfileRightAxisMetric.ascentRate => l10n.enum_profileMetric_ascentRate,
    ProfileRightAxisMetric.ndl => l10n.enum_profileMetric_ndl,
    ProfileRightAxisMetric.ppO2 => l10n.enum_profileMetric_ppO2,
    ProfileRightAxisMetric.ppN2 => l10n.enum_profileMetric_ppN2,
    ProfileRightAxisMetric.ppHe => l10n.enum_profileMetric_ppHe,
    ProfileRightAxisMetric.gasDensity => l10n.enum_profileMetric_gasDensity,
    ProfileRightAxisMetric.gf => l10n.enum_profileMetric_gf,
    ProfileRightAxisMetric.surfaceGf => l10n.enum_profileMetric_surfaceGf,
    ProfileRightAxisMetric.meanDepth => l10n.enum_profileMetric_meanDepth,
    ProfileRightAxisMetric.tts => l10n.enum_profileMetric_tts,
    ProfileRightAxisMetric.gtr => l10n.enum_profileMetric_gtr,
    ProfileRightAxisMetric.cns => l10n.enum_profileMetric_cns,
    ProfileRightAxisMetric.otu => l10n.enum_profileMetric_otu,
    ProfileRightAxisMetric.o2CellMv => l10n.enum_profileMetric_o2CellMv,
    ProfileRightAxisMetric.buoyancy => l10n.enum_profileMetric_buoyancy,
    ProfileRightAxisMetric.aveloBuoyancy =>
      l10n.enum_profileMetric_aveloBuoyancy,
    ProfileRightAxisMetric.aveloGasRemaining =>
      l10n.enum_profileMetric_aveloGasRemaining,
    ProfileRightAxisMetric.computerRmv => l10n.enum_profileMetric_computerRmv,
    ProfileRightAxisMetric.trim => l10n.enum_profileMetric_trim,
  };
}

/// What each chart preset switch is called (issue #5504), in the preset
/// editor. [label] is exhaustive, so a new [ChartPresetSwitch] does not
/// compile until it has a name here.
extension ChartPresetSwitchLabels on ChartPresetSwitch {
  String label(AppLocalizations l10n) => switch (this) {
    ChartPresetSwitch.temperature =>
      l10n.settings_appearance_metric_temperature,
    ChartPresetSwitch.pressure => l10n.settings_appearance_metric_pressure,
    ChartPresetSwitch.estimatedTankPressure =>
      l10n.settings_appearance_metric_estimatedTankPressure,
    ChartPresetSwitch.heartRate => l10n.settings_appearance_metric_heartRate,
    ChartPresetSwitch.sac => l10n.settings_appearance_metric_sacRate,
    ChartPresetSwitch.buoyancy => l10n.settings_appearance_metric_buoyancy,
    ChartPresetSwitch.aveloBuoyancy =>
      l10n.settings_appearance_metric_aveloBuoyancy,
    ChartPresetSwitch.aveloGasRemaining =>
      l10n.settings_appearance_metric_aveloGasRemaining,
    ChartPresetSwitch.computerRmv =>
      l10n.settings_appearance_metric_computerRmv,
    ChartPresetSwitch.trim => l10n.settings_appearance_metric_trim,
    ChartPresetSwitch.events => l10n.settings_appearance_metric_events,
    ChartPresetSwitch.photoMarkers =>
      l10n.settings_appearance_metric_photoMarkers,
    ChartPresetSwitch.ceiling => l10n.settings_appearance_metric_ceiling,
    ChartPresetSwitch.decoZone => l10n.settings_appearance_metric_decoZone,
    ChartPresetSwitch.decoStops => l10n.diveLog_legend_label_decoStops,
    ChartPresetSwitch.ascentRateColors => l10n.diveLog_legend_label_ascentRate,
    ChartPresetSwitch.ascentRateLine =>
      l10n.diveLog_legend_label_ascentRateLine,
    ChartPresetSwitch.ndl => l10n.settings_appearance_metric_ndl,
    ChartPresetSwitch.tts => l10n.settings_appearance_metric_tts,
    ChartPresetSwitch.gtr => l10n.settings_appearance_metric_gtr,
    ChartPresetSwitch.cns => l10n.settings_appearance_metric_cns,
    ChartPresetSwitch.otu => l10n.settings_appearance_metric_otu,
    ChartPresetSwitch.ppO2 => l10n.settings_appearance_metric_ppO2,
    ChartPresetSwitch.ppN2 => l10n.settings_appearance_metric_ppN2,
    ChartPresetSwitch.ppHe => l10n.settings_appearance_metric_ppHe,
    ChartPresetSwitch.counterdiffusion =>
      l10n.settings_appearance_metric_counterdiffusion,
    ChartPresetSwitch.gasDensity => l10n.settings_appearance_metric_gasDensity,
    ChartPresetSwitch.o2Cells => l10n.diveLog_legend_label_o2Cells,
    ChartPresetSwitch.gf => l10n.settings_appearance_metric_gfPercent,
    ChartPresetSwitch.surfaceGf => l10n.settings_appearance_metric_surfaceGf,
    ChartPresetSwitch.meanDepth => l10n.settings_appearance_metric_meanDepth,
    ChartPresetSwitch.maxDepthMarker => l10n.settings_appearance_maxDepthMarker,
    ChartPresetSwitch.pressureMarkers =>
      l10n.settings_appearance_pressureThresholdMarkers,
    ChartPresetSwitch.gasSwitchMarkers =>
      l10n.settings_appearance_gasSwitchMarkers,
    ChartPresetSwitch.lateGasSwitches =>
      l10n.settings_appearance_lateGasSwitches,
    ChartPresetSwitch.gasTimeline => l10n.settings_appearance_gasTimeline,
  };

  /// A line saying what the switch draws, for the markers, whose names do
  /// not say it all. Null for a metric, whose name is enough.
  String? subtitle(AppLocalizations l10n) => switch (this) {
    ChartPresetSwitch.maxDepthMarker =>
      l10n.settings_appearance_maxDepthMarker_subtitleFull,
    ChartPresetSwitch.pressureMarkers =>
      l10n.settings_appearance_pressureThresholdMarkers_subtitleFull,
    ChartPresetSwitch.gasSwitchMarkers =>
      l10n.settings_appearance_gasSwitchMarkers_subtitle,
    ChartPresetSwitch.lateGasSwitches =>
      l10n.settings_appearance_lateGasSwitches_subtitle,
    ChartPresetSwitch.gasTimeline =>
      l10n.settings_appearance_gasTimeline_subtitle,
    _ => null,
  };
}

/// The heading a group of switches sits under in the preset editor.
String chartPresetGroupTitle(AppLocalizations l10n, ChartPresetGroup group) =>
    switch (group) {
      ChartPresetGroup.standard =>
        l10n.settings_appearance_subsection_standardMetrics,
      ChartPresetGroup.decompression =>
        l10n.settings_appearance_subsection_decompressionMetrics,
      ChartPresetGroup.gasAnalysis =>
        l10n.settings_appearance_subsection_gasAnalysisMetrics,
      ChartPresetGroup.gradientFactor =>
        l10n.settings_appearance_subsection_gradientFactorMetrics,
      ChartPresetGroup.markers =>
        l10n.settings_chartPresets_editor_group_markers,
    };
