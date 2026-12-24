import 'dart:math' as math;

import 'package:submersion/core/providers/provider.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/deco/buhlmann_algorithm.dart';
import 'package:submersion/core/deco/ascent/ccr_loop_ascent_gas.dart';
import 'package:submersion/core/deco/entities/breathing_config.dart';
import 'package:submersion/core/deco/entities/deco_status.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/core/deco/max_operating_depth.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// Input state: depth in meters
final calcDepthProvider = StateProvider<double>((ref) => 18.0);

/// Input state: bottom time in minutes, from leaving the surface
final calcTimeProvider = StateProvider<int>((ref) => 30);

/// The shortest bottom time at the chosen depth: the descent at the planner's
/// descent rate plus a minute at depth, as the quick plan requires (#5183).
final calcMinTimeProvider = Provider<int>((ref) {
  return PlanSegment.minimumBottomMinutes(
    depth: ref.watch(calcDepthProvider),
    descentRate: ref.watch(plannerDescentRateProvider),
  );
});

/// The bottom time the calculator evaluates and hands to the planner: the
/// chosen time, raised to [calcMinTimeProvider].
final calcEffectiveTimeProvider = Provider<int>((ref) {
  return math.max(ref.watch(calcTimeProvider), ref.watch(calcMinTimeProvider));
});

/// Input state: altitude above sea level in meters (null = sea level)
final calcAltitudeProvider = StateProvider<double?>((ref) => null);

/// Input state: water type (null = legacy standard water)
final calcWaterTypeProvider = StateProvider<WaterType?>((ref) => null);

/// Whether the calculator is modelling an open-circuit gas or a CCR loop.
enum DecoCalculatorMode { oc, ccr }

final calcModeProvider = StateProvider<DecoCalculatorMode>(
  (ref) => DecoCalculatorMode.oc,
);

/// Fixed CCR loop ppO2 setpoint, in bar.
final calcSetpointProvider = StateProvider<double>(
  (ref) => ref.watch(ccrSetpointHighProvider),
);

/// The dive environment (altitude + salinity) shared with the planner's
/// engine so the calculator agrees with the planner at altitude.
final calcEnvironmentProvider = Provider<DiveEnvironment>((ref) {
  final altitude = ref.watch(calcAltitudeProvider);
  final waterType = ref.watch(calcWaterTypeProvider);
  if (altitude == null && waterType == null) {
    return DiveEnvironment.standard;
  }
  return DiveEnvironment.forConditions(
    altitudeMeters: altitude,
    waterType: waterType,
  );
});

/// Input state: O2 percentage (21-100)
final calcO2Provider = StateProvider<double>((ref) => 21.0);

/// Input state: Helium percentage (0-65)
final calcHeProvider = StateProvider<double>((ref) => 0.0);

/// Computed gas mix from current O2/He inputs
final calcGasMixProvider = Provider<GasMix>((ref) {
  final o2 = ref.watch(calcO2Provider);
  final he = ref.watch(calcHeProvider);
  return GasMix(o2: o2, he: he);
});

/// Breathing model selected in the calculator.
final calcBreathingProvider = Provider<BreathingConfig?>((ref) {
  if (ref.watch(calcModeProvider) == DecoCalculatorMode.oc) return null;
  return ClosedCircuit(
    setpoint: ref.watch(calcSetpointProvider),
    diluentFO2: ref.watch(calcO2Provider) / 100.0,
    diluentFHe: ref.watch(calcHeProvider) / 100.0,
  );
});

/// Computed N2 fraction for algorithm (0.0 - 1.0)
final calcN2FractionProvider = Provider<double>((ref) {
  final o2 = ref.watch(calcO2Provider);
  final he = ref.watch(calcHeProvider);
  return (100 - o2 - he) / 100.0;
});

/// Computed He fraction for algorithm (0.0 - 1.0)
final calcHeFractionProvider = Provider<double>((ref) {
  return ref.watch(calcHeProvider) / 100.0;
});

/// ppO2 at current depth, in the same environment as [calcDecoStatusProvider]
/// so the Gas Safety card and the decompression result agree (issue #4299).
final calcPpO2Provider = Provider<double>((ref) {
  final depth = ref.watch(calcDepthProvider);
  final environment = ref.watch(calcEnvironmentProvider);
  final ambientPressure = environment.pressureAtDepth(depth);
  final breathing = ref.watch(calcBreathingProvider);
  if (breathing != null) {
    return breathing.inspiredAt(ambientPressure).pO2;
  }
  return ambientPressure * (ref.watch(calcO2Provider) / 100);
});

/// Maximum Operating Depth for current gas at ppO2 1.4, in the calculator's
/// environment.
final calcMODProvider = Provider<double>((ref) {
  final o2 = ref.watch(calcO2Provider);
  return maxOperatingDepthMeters(
    o2 / 100,
    maxPpO2: 1.4,
    environment: ref.watch(calcEnvironmentProvider),
  );
});

/// Equivalent Narcotic Depth at current depth, in the calculator's
/// environment.
final calcENDProvider = Provider<double>((ref) {
  final depth = ref.watch(calcDepthProvider);
  final gasMix = ref.watch(calcGasMixProvider);
  final o2Narcotic = ref.watch(settingsProvider.select((s) => s.o2Narcotic));
  return gasMix.end(
    depth,
    o2Narcotic: o2Narcotic,
    environment: ref.watch(calcEnvironmentProvider),
  );
});

/// Computed decompression status based on current inputs.
///
/// This creates a fresh BuhlmannAlgorithm instance, simulates the descent
/// and the rest of the configured time at depth on the configured gas, and
/// returns the resulting deco status with NDL, ceiling, TTS, and tissue
/// loading.
final calcDecoStatusProvider = Provider<DecoStatus>((ref) {
  final depth = ref.watch(calcDepthProvider);
  final timeMinutes = ref.watch(calcEffectiveTimeProvider);
  final fN2 = ref.watch(calcN2FractionProvider);
  final fHe = ref.watch(calcHeFractionProvider);
  final gfLow = ref.watch(gfLowDecimalProvider);
  final gfHigh = ref.watch(gfHighDecimalProvider);
  final breathing = ref.watch(calcBreathingProvider);
  final environment = ref.watch(calcEnvironmentProvider);

  // Create algorithm with user's GF settings and the configured
  // altitude/salinity environment (same seam the planner engine uses).
  final algorithm = BuhlmannAlgorithm(
    gfLow: gfLow,
    gfHigh: gfHigh,
    environment: environment,
  );

  // The time counts from leaving the surface, so the descent at the diver's
  // rate comes out of it (#5183), as in the planner's quick plan.
  final totalSeconds = timeMinutes * 60;
  final descentRate = ref.watch(plannerDescentRateProvider);
  final travelSeconds = descentRate > 0
      ? (depth / descentRate * 60).round()
      : 0;
  final descentSeconds = math.min(travelSeconds, totalSeconds);
  const sliceSeconds = 10;
  for (var t = 0; t < descentSeconds; t += sliceSeconds) {
    final slice = math.min(sliceSeconds, descentSeconds - t);
    algorithm.calculateSegment(
      depthMeters: depth * (t + slice / 2) / descentSeconds,
      durationSeconds: slice,
      fN2: fN2,
      fHe: fHe,
      breathing: breathing,
    );
  }
  algorithm.calculateSegment(
    depthMeters: depth,
    durationSeconds: totalSeconds - descentSeconds,
    fN2: fN2,
    fHe: fHe,
    breathing: breathing,
  );

  // Return the deco status after the segment
  final ascentGas = breathing is ClosedCircuit
      ? CcrLoopAscentGas(
          environment: environment,
          setpointLow: breathing.setpoint,
          setpointHigh: breathing.setpoint,
          switchDepth: 0,
          diluentFO2: breathing.diluentFO2,
          diluentFHe: breathing.diluentFHe,
        )
      : null;
  return algorithm.getDecoStatus(
    currentDepth: depth,
    fN2: fN2,
    fHe: fHe,
    breathing: breathing,
    ascentGas: ascentGas,
  );
});

/// Gas preset options for quick selection
enum GasPreset {
  air('Air', 21.0, 0.0),
  ean32('EAN32', 32.0, 0.0),
  ean36('EAN36', 36.0, 0.0),
  ean50('EAN50', 50.0, 0.0),
  oxygen('O2', 100.0, 0.0),
  tmx2135('Tx 21/35', 21.0, 35.0),
  tmx1845('Tx 18/45', 18.0, 45.0);

  const GasPreset(this.label, this.o2, this.he);

  final String label;
  final double o2;
  final double he;
}

/// Current gas preset (null if custom values)
final calcGasPresetProvider = Provider<GasPreset?>((ref) {
  final o2 = ref.watch(calcO2Provider);
  final he = ref.watch(calcHeProvider);

  for (final preset in GasPreset.values) {
    if ((o2 - preset.o2).abs() < 0.5 && (he - preset.he).abs() < 0.5) {
      return preset;
    }
  }
  return null; // Custom mix
});

/// Reset calculator to defaults
void resetCalculator(WidgetRef ref) {
  ref.read(calcDepthProvider.notifier).state = 18.0;
  ref.read(calcTimeProvider.notifier).state = 30;
  ref.read(calcO2Provider.notifier).state = 21.0;
  ref.read(calcHeProvider.notifier).state = 0.0;
  ref.read(calcModeProvider.notifier).state = DecoCalculatorMode.oc;
  ref.read(calcSetpointProvider.notifier).state = ref.read(
    ccrSetpointHighProvider,
  );
  ref.read(calcAltitudeProvider.notifier).state = null;
  ref.read(calcWaterTypeProvider.notifier).state = null;
}

/// Apply a gas preset
void applyGasPreset(WidgetRef ref, GasPreset preset) {
  ref.read(calcO2Provider.notifier).state = preset.o2;
  ref.read(calcHeProvider.notifier).state = preset.he;
}
