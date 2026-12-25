import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';

/// The curves the Home "Latest profile" panel draws (issue #5401): depth,
/// NDL on the right axis, deco stops, the ceiling, events, gas switches and
/// photos. Scoped to the panel through a ProviderScope, so the dive page
/// keeps the diver's own toggles and Home never changes them.
final latestProfileChartOverrides = [
  profileLegendProvider.overrideWith(_HomeLatestProfileLegend.new),
  // Home keeps this fixed set of lines: no chart preset is loaded here.
  chartPresetSurfaceProvider.overrideWithValue(ChartPresetSurface.none),
];

/// Starts from the diver's legend so per-dive rules the base applies (which
/// computed events follow the dive) still hold, then fixes every curve.
class _HomeLatestProfileLegend extends ProfileLegend {
  @override
  ProfileLegendState build() => super.build().copyWith(
    rightAxisMetric: ProfileRightAxisMetric.ndl,
    showNdl: true,
    showDecoStops: true,
    showCeiling: true,
    showEvents: true,
    showGasSwitchMarkers: true,
    showPhotoMarkers: true,
    showTemperature: false,
    showPressure: false,
    showTankPressure: const {},
    showGas: false,
    showHeartRate: false,
    showSac: false,
    showAscentRateColors: false,
    showAscentRateLine: false,
    showAnnotations: false,
    showPlannedProfile: false,
    showMaxDepthMarker: false,
    showPressureMarkers: false,
    showLateGasSwitches: false,
    showCounterdiffusion: false,
    showPpO2: false,
    showPpN2: false,
    showPpHe: false,
    showMod: false,
    showDensity: false,
    showGf: false,
    showSurfaceGf: false,
    showMeanDepth: false,
    showTts: false,
    showCns: false,
    showOtu: false,
    showO2Cells: false,
    showBuoyancy: false,
    showAveloBuoyancy: false,
    showAveloGasRemaining: false,
    showComputerRmv: false,
    showTrim: false,
    showDecoZone: false,
    showGtr: false,
  );
}
