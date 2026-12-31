import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_switch.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_state.dart';

/// Where each chart preset switch lives in the chart's state (issue #5504).
/// Both switches are exhaustive, so a new [ChartPresetSwitch] does not
/// compile until it has a chart state field here.
extension ChartPresetSwitchLegend on ChartPresetSwitch {
  /// Whether the chart is drawing this switch's line or marker.
  bool legendValue(ProfileLegendState s) => switch (this) {
    ChartPresetSwitch.temperature => s.showTemperature,
    ChartPresetSwitch.pressure => s.showPressure,
    ChartPresetSwitch.estimatedTankPressure => s.showEstimatedTankPressure,
    ChartPresetSwitch.heartRate => s.showHeartRate,
    ChartPresetSwitch.sac => s.showSac,
    ChartPresetSwitch.buoyancy => s.showBuoyancy,
    ChartPresetSwitch.aveloBuoyancy => s.showAveloBuoyancy,
    ChartPresetSwitch.aveloGasRemaining => s.showAveloGasRemaining,
    ChartPresetSwitch.computerRmv => s.showComputerRmv,
    ChartPresetSwitch.trim => s.showTrim,
    ChartPresetSwitch.events => s.showEvents,
    ChartPresetSwitch.photoMarkers => s.showPhotoMarkers,
    ChartPresetSwitch.ceiling => s.showCeiling,
    ChartPresetSwitch.decoZone => s.showDecoZone,
    ChartPresetSwitch.decoStops => s.showDecoStops,
    ChartPresetSwitch.ascentRateColors => s.showAscentRateColors,
    ChartPresetSwitch.ascentRateLine => s.showAscentRateLine,
    ChartPresetSwitch.ndl => s.showNdl,
    ChartPresetSwitch.tts => s.showTts,
    ChartPresetSwitch.gtr => s.showGtr,
    ChartPresetSwitch.cns => s.showCns,
    ChartPresetSwitch.otu => s.showOtu,
    ChartPresetSwitch.ppO2 => s.showPpO2,
    ChartPresetSwitch.ppN2 => s.showPpN2,
    ChartPresetSwitch.ppHe => s.showPpHe,
    ChartPresetSwitch.counterdiffusion => s.showCounterdiffusion,
    ChartPresetSwitch.gasDensity => s.showDensity,
    ChartPresetSwitch.o2Cells => s.showO2Cells,
    ChartPresetSwitch.gf => s.showGf,
    ChartPresetSwitch.surfaceGf => s.showSurfaceGf,
    ChartPresetSwitch.meanDepth => s.showMeanDepth,
    ChartPresetSwitch.maxDepthMarker => s.showMaxDepthMarker,
    ChartPresetSwitch.pressureMarkers => s.showPressureMarkers,
    ChartPresetSwitch.gasSwitchMarkers => s.showGasSwitchMarkers,
    ChartPresetSwitch.lateGasSwitches => s.showLateGasSwitches,
    ChartPresetSwitch.gasTimeline => s.showGas,
  };

  /// [s] with this switch set to [on].
  ProfileLegendState writeLegend(
    ProfileLegendState s,
    bool on,
  ) => switch (this) {
    ChartPresetSwitch.temperature => s.copyWith(showTemperature: on),
    ChartPresetSwitch.pressure => s.copyWith(showPressure: on),
    ChartPresetSwitch.estimatedTankPressure => s.copyWith(
      showEstimatedTankPressure: on,
    ),
    ChartPresetSwitch.heartRate => s.copyWith(showHeartRate: on),
    ChartPresetSwitch.sac => s.copyWith(showSac: on),
    ChartPresetSwitch.buoyancy => s.copyWith(showBuoyancy: on),
    ChartPresetSwitch.aveloBuoyancy => s.copyWith(showAveloBuoyancy: on),
    ChartPresetSwitch.aveloGasRemaining => s.copyWith(
      showAveloGasRemaining: on,
    ),
    ChartPresetSwitch.computerRmv => s.copyWith(showComputerRmv: on),
    ChartPresetSwitch.trim => s.copyWith(showTrim: on),
    ChartPresetSwitch.events => s.copyWith(showEvents: on),
    ChartPresetSwitch.photoMarkers => s.copyWith(showPhotoMarkers: on),
    ChartPresetSwitch.ceiling => s.copyWith(showCeiling: on),
    ChartPresetSwitch.decoZone => s.copyWith(showDecoZone: on),
    ChartPresetSwitch.decoStops => s.copyWith(showDecoStops: on),
    ChartPresetSwitch.ascentRateColors => s.copyWith(showAscentRateColors: on),
    ChartPresetSwitch.ascentRateLine => s.copyWith(showAscentRateLine: on),
    ChartPresetSwitch.ndl => s.copyWith(showNdl: on),
    ChartPresetSwitch.tts => s.copyWith(showTts: on),
    ChartPresetSwitch.gtr => s.copyWith(showGtr: on),
    ChartPresetSwitch.cns => s.copyWith(showCns: on),
    ChartPresetSwitch.otu => s.copyWith(showOtu: on),
    ChartPresetSwitch.ppO2 => s.copyWith(showPpO2: on),
    ChartPresetSwitch.ppN2 => s.copyWith(showPpN2: on),
    ChartPresetSwitch.ppHe => s.copyWith(showPpHe: on),
    ChartPresetSwitch.counterdiffusion => s.copyWith(showCounterdiffusion: on),
    ChartPresetSwitch.gasDensity => s.copyWith(showDensity: on),
    ChartPresetSwitch.o2Cells => s.copyWith(showO2Cells: on),
    ChartPresetSwitch.gf => s.copyWith(showGf: on),
    ChartPresetSwitch.surfaceGf => s.copyWith(showSurfaceGf: on),
    ChartPresetSwitch.meanDepth => s.copyWith(showMeanDepth: on),
    ChartPresetSwitch.maxDepthMarker => s.copyWith(showMaxDepthMarker: on),
    ChartPresetSwitch.pressureMarkers => s.copyWith(showPressureMarkers: on),
    ChartPresetSwitch.gasSwitchMarkers => s.copyWith(showGasSwitchMarkers: on),
    ChartPresetSwitch.lateGasSwitches => s.copyWith(showLateGasSwitches: on),
    ChartPresetSwitch.gasTimeline => s.copyWith(showGas: on),
  };
}

ProfileLegendState _withSwitches(
  ProfileLegendState s,
  bool Function(ChartPresetSwitch) value,
) => ChartPresetSwitch.values.fold(
  s,
  (next, sw) => sw.writeLegend(next, value(sw)),
);

/// The chart as a preset would store it: every switch as [s] has it,
/// including those the chart options hide because the dive on screen has no
/// data for them, and the right axis metric the session picked, else the
/// loaded preset's, else [fallbackAxis]. A hidden right axis is not part of
/// a preset, so the metric underneath is what is stored.
ChartPresetValues chartPresetValuesOfLegend(
  ProfileLegendState s, {
  required ProfileRightAxisMetric fallbackAxis,
}) => ChartPresetValues(
  switches: {for (final sw in ChartPresetSwitch.values) sw: sw.legendValue(s)},
  rightAxisMetric: s.rightAxisMetric ?? s.presetRightAxisMetric ?? fallbackAxis,
);

/// [s] with the preset [presetId] loaded: its switches and its right axis
/// metric, and the session's own axis pick cleared. Everything a preset
/// does not hold stays as it is: sources, computed events, annotations, the
/// planned profile, per-tank toggles, zoom, and whether the right axis is
/// hidden.
ProfileLegendState legendWithChartPreset(
  ProfileLegendState s,
  String presetId,
  ChartPresetValues values,
) => _withSwitches(s, (sw) => values[sw]).copyWith(
  presetId: presetId,
  presetPending: false,
  presetRightAxisMetric: values.rightAxisMetric,
  clearRightAxisMetric: true,
);

/// [s] while the preset for the dive on screen is not known yet: every
/// switch a preset holds is off, so the chart draws the depth line alone.
/// Estimated tank pressure keeps its value: no pressure line is drawn
/// either way, and switching it would only recompute the estimates twice.
ProfileLegendState legendMaskedForPending(ProfileLegendState s) =>
    _withSwitches(
      s,
      (sw) =>
          sw == ChartPresetSwitch.estimatedTankPressure && sw.legendValue(s),
    ).copyWith(presetPending: true);

/// [current] with the switches, the axis choices and the preset in effect of
/// [from], and no longer pending. Puts back what [legendMaskedForPending]
/// took away, while keeping anything else changed meanwhile (a source, a
/// zoom mode).
ProfileLegendState legendWithSwitchesOf(
  ProfileLegendState current,
  ProfileLegendState from,
) => _withSwitches(current, (sw) => sw.legendValue(from)).copyWith(
  presetId: from.presetId,
  presetPending: false,
  presetRightAxisMetric: from.presetRightAxisMetric,
  rightAxisMetric: from.rightAxisMetric,
  clearRightAxisMetric: from.rightAxisMetric == null,
);

/// Whether the chart no longer shows [values] as stored: a switch differs,
/// or the axis metric the chart prefers does. A hidden right axis does not
/// count, since a preset cannot hold one.
bool legendDiffersFromPreset(ProfileLegendState s, ChartPresetValues values) {
  final axis = s.rightAxisMetric ?? s.presetRightAxisMetric;
  if (axis != null && axis != values.rightAxisMetric) return true;
  return ChartPresetSwitch.values.any((sw) => sw.legendValue(s) != values[sw]);
}
