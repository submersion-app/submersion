import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_switch.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// Where each chart preset switch lives in the diver's settings, which is
/// what the Default preset is made of (issue #5504). Both switches are
/// exhaustive, so a new [ChartPresetSwitch] does not compile until it has a
/// settings field here.
extension ChartPresetSwitchSettings on ChartPresetSwitch {
  /// This switch's default, as [s] holds it.
  bool settingsValue(AppSettings s) => switch (this) {
    ChartPresetSwitch.temperature => s.defaultShowTemperature,
    ChartPresetSwitch.pressure => s.defaultShowPressure,
    ChartPresetSwitch.estimatedTankPressure =>
      s.defaultShowEstimatedTankPressure,
    ChartPresetSwitch.heartRate => s.defaultShowHeartRate,
    ChartPresetSwitch.sac => s.defaultShowSac,
    ChartPresetSwitch.buoyancy => s.defaultShowBuoyancy,
    ChartPresetSwitch.aveloBuoyancy => s.defaultShowAveloBuoyancy,
    ChartPresetSwitch.aveloGasRemaining => s.defaultShowAveloGasRemaining,
    ChartPresetSwitch.computerRmv => s.defaultShowComputerRmv,
    ChartPresetSwitch.trim => s.defaultShowTrim,
    ChartPresetSwitch.events => s.defaultShowEvents,
    ChartPresetSwitch.photoMarkers => s.defaultShowPhotoMarkers,
    ChartPresetSwitch.ceiling => s.showCeilingOnProfile,
    ChartPresetSwitch.decoZone => s.defaultShowDecoZone,
    ChartPresetSwitch.decoStops => s.showDecoStopsOnProfile,
    ChartPresetSwitch.ascentRateColors => s.showAscentRateColors,
    ChartPresetSwitch.ascentRateLine => s.defaultShowAscentRateLine,
    ChartPresetSwitch.ndl => s.showNdlOnProfile,
    ChartPresetSwitch.tts => s.defaultShowTts,
    ChartPresetSwitch.gtr => s.defaultShowGtr,
    ChartPresetSwitch.cns => s.defaultShowCns,
    ChartPresetSwitch.otu => s.defaultShowOtu,
    ChartPresetSwitch.ppO2 => s.defaultShowPpO2,
    ChartPresetSwitch.ppN2 => s.defaultShowPpN2,
    ChartPresetSwitch.ppHe => s.defaultShowPpHe,
    ChartPresetSwitch.counterdiffusion => s.defaultShowCounterdiffusion,
    ChartPresetSwitch.gasDensity => s.defaultShowGasDensity,
    ChartPresetSwitch.o2Cells => s.defaultShowO2CellMv,
    ChartPresetSwitch.gf => s.defaultShowGf,
    ChartPresetSwitch.surfaceGf => s.defaultShowSurfaceGf,
    ChartPresetSwitch.meanDepth => s.defaultShowMeanDepth,
    ChartPresetSwitch.maxDepthMarker => s.showMaxDepthMarker,
    ChartPresetSwitch.pressureMarkers => s.showPressureThresholdMarkers,
    ChartPresetSwitch.gasSwitchMarkers => s.defaultShowGasSwitchMarkers,
    ChartPresetSwitch.lateGasSwitches => s.defaultShowLateGasSwitches,
    ChartPresetSwitch.gasTimeline => s.defaultShowGasTimeline,
  };

  /// [s] with this switch's default set to [on].
  AppSettings writeSetting(AppSettings s, bool on) => switch (this) {
    ChartPresetSwitch.temperature => s.copyWith(defaultShowTemperature: on),
    ChartPresetSwitch.pressure => s.copyWith(defaultShowPressure: on),
    ChartPresetSwitch.estimatedTankPressure => s.copyWith(
      defaultShowEstimatedTankPressure: on,
    ),
    ChartPresetSwitch.heartRate => s.copyWith(defaultShowHeartRate: on),
    ChartPresetSwitch.sac => s.copyWith(defaultShowSac: on),
    ChartPresetSwitch.buoyancy => s.copyWith(defaultShowBuoyancy: on),
    ChartPresetSwitch.aveloBuoyancy => s.copyWith(defaultShowAveloBuoyancy: on),
    ChartPresetSwitch.aveloGasRemaining => s.copyWith(
      defaultShowAveloGasRemaining: on,
    ),
    ChartPresetSwitch.computerRmv => s.copyWith(defaultShowComputerRmv: on),
    ChartPresetSwitch.trim => s.copyWith(defaultShowTrim: on),
    ChartPresetSwitch.events => s.copyWith(defaultShowEvents: on),
    ChartPresetSwitch.photoMarkers => s.copyWith(defaultShowPhotoMarkers: on),
    ChartPresetSwitch.ceiling => s.copyWith(showCeilingOnProfile: on),
    ChartPresetSwitch.decoZone => s.copyWith(defaultShowDecoZone: on),
    ChartPresetSwitch.decoStops => s.copyWith(showDecoStopsOnProfile: on),
    ChartPresetSwitch.ascentRateColors => s.copyWith(showAscentRateColors: on),
    ChartPresetSwitch.ascentRateLine => s.copyWith(
      defaultShowAscentRateLine: on,
    ),
    ChartPresetSwitch.ndl => s.copyWith(showNdlOnProfile: on),
    ChartPresetSwitch.tts => s.copyWith(defaultShowTts: on),
    ChartPresetSwitch.gtr => s.copyWith(defaultShowGtr: on),
    ChartPresetSwitch.cns => s.copyWith(defaultShowCns: on),
    ChartPresetSwitch.otu => s.copyWith(defaultShowOtu: on),
    ChartPresetSwitch.ppO2 => s.copyWith(defaultShowPpO2: on),
    ChartPresetSwitch.ppN2 => s.copyWith(defaultShowPpN2: on),
    ChartPresetSwitch.ppHe => s.copyWith(defaultShowPpHe: on),
    ChartPresetSwitch.counterdiffusion => s.copyWith(
      defaultShowCounterdiffusion: on,
    ),
    ChartPresetSwitch.gasDensity => s.copyWith(defaultShowGasDensity: on),
    ChartPresetSwitch.o2Cells => s.copyWith(defaultShowO2CellMv: on),
    ChartPresetSwitch.gf => s.copyWith(defaultShowGf: on),
    ChartPresetSwitch.surfaceGf => s.copyWith(defaultShowSurfaceGf: on),
    ChartPresetSwitch.meanDepth => s.copyWith(defaultShowMeanDepth: on),
    ChartPresetSwitch.maxDepthMarker => s.copyWith(showMaxDepthMarker: on),
    ChartPresetSwitch.pressureMarkers => s.copyWith(
      showPressureThresholdMarkers: on,
    ),
    ChartPresetSwitch.gasSwitchMarkers => s.copyWith(
      defaultShowGasSwitchMarkers: on,
    ),
    ChartPresetSwitch.lateGasSwitches => s.copyWith(
      defaultShowLateGasSwitches: on,
    ),
    ChartPresetSwitch.gasTimeline => s.copyWith(defaultShowGasTimeline: on),
  };
}

/// The Default preset: the default-visibility switches of [s] and its
/// default right axis metric.
ChartPresetValues chartPresetValuesOfSettings(AppSettings s) =>
    ChartPresetValues(
      switches: {
        for (final sw in ChartPresetSwitch.values) sw: sw.settingsValue(s),
      },
      rightAxisMetric: s.defaultRightAxisMetric,
    );

/// [s] with the Default preset set to [values]. Returns [s] itself when it
/// already holds them, which the settings notifier reads as nothing to
/// save.
AppSettings settingsWithChartPresetValues(
  AppSettings s,
  ChartPresetValues values,
) {
  if (chartPresetValuesOfSettings(s) == values) return s;
  return ChartPresetSwitch.values
      .fold(s, (next, sw) => sw.writeSetting(next, values[sw]))
      .copyWith(defaultRightAxisMetric: values.rightAxisMetric);
}

/// What a preset's switch reads as when its stored config does not hold it:
/// the values a new diver's settings start with.
final ChartPresetValues builtInChartPresetValues = chartPresetValuesOfSettings(
  const AppSettings(),
);
