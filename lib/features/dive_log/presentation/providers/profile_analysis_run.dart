import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/deco/ascent/ascent_gas_plan.dart';
import 'package:submersion/core/deco/entities/cns_calculation_method.dart';
import 'package:submersion/core/deco/entities/deco_status.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/core/deco/entities/profile_gas_segment.dart';
import 'package:submersion/core/deco/entities/tissue_compartment.dart';
import 'package:submersion/core/deco/scr_calculator.dart';
import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/domain/services/gas_time_remaining.dart';

/// Everything one profile analysis is computed from.
///
/// Sent to a background isolate, so all fields must be isolate-safe
/// (primitives, lists, enums, simple classes). [runProfileAnalysis] reads
/// nothing else, so two equal inputs always give the same analysis: a new
/// field must be added to [props] too.
class ProfileAnalysisInput extends Equatable {
  final double gfLow;
  final double gfHigh;
  final double ppO2WarningThreshold;
  final double ppO2CriticalThreshold;
  final int cnsWarningThreshold;
  final double ascentRateWarning;
  final double ascentRateCritical;
  final double lastStopDepth;
  final double decoStopIncrement;
  final String diveId;
  final List<double> depths;
  final List<int> timestamps;
  final double o2Fraction;
  final double heFraction;
  final double startCns;
  final List<double>? pressures;
  final List<double>? consumptionPressures;
  final DiveMode diveMode;
  final double? setpointHigh;
  final double? setpointLow;
  final double? scrInjectionRate;
  final double? scrSupplyO2Percent;
  final double scrVo2;
  final List<TissueCompartment>? startCompartments;
  final double startOtu;
  final List<ProfileGasSegment>? gasSegments;
  final List<AvailableGas>? ascentGases; // OC only; null => FixedAscentGas
  final double ascentMaxPpO2;
  final List<double>? rebreatherPpO2Curve;
  final DiveEnvironment environment;
  final CnsCalculationMethod cnsCalculationMethod;
  final double gtrReserveBar;

  const ProfileAnalysisInput({
    required this.gfLow,
    required this.gfHigh,
    required this.ppO2WarningThreshold,
    required this.ppO2CriticalThreshold,
    required this.cnsWarningThreshold,
    required this.ascentRateWarning,
    required this.ascentRateCritical,
    required this.lastStopDepth,
    required this.decoStopIncrement,
    required this.diveId,
    required this.depths,
    required this.timestamps,
    required this.o2Fraction,
    required this.heFraction,
    required this.startCns,
    this.pressures,
    this.consumptionPressures,
    this.diveMode = DiveMode.oc,
    this.setpointHigh,
    this.setpointLow,
    this.scrInjectionRate,
    this.scrSupplyO2Percent,
    this.scrVo2 = ScrCalculator.defaultVo2,
    this.startCompartments,
    this.startOtu = 0.0,
    this.gasSegments,
    this.ascentGases,
    this.ascentMaxPpO2 = 1.6,
    this.rebreatherPpO2Curve,
    this.environment = DiveEnvironment.standard,
    this.cnsCalculationMethod = CnsCalculationMethod.shearwater,
    this.gtrReserveBar = defaultGtrReserveBar,
  });

  @override
  List<Object?> get props => [
    diveId,
    gfLow,
    gfHigh,
    ppO2WarningThreshold,
    ppO2CriticalThreshold,
    cnsWarningThreshold,
    ascentRateWarning,
    ascentRateCritical,
    lastStopDepth,
    decoStopIncrement,
    depths,
    timestamps,
    o2Fraction,
    heFraction,
    startCns,
    pressures,
    consumptionPressures,
    diveMode,
    setpointHigh,
    setpointLow,
    scrInjectionRate,
    scrSupplyO2Percent,
    scrVo2,
    startCompartments,
    startOtu,
    gasSegments,
    ascentGases,
    ascentMaxPpO2,
    rebreatherPpO2Curve,
    environment,
    cnsCalculationMethod,
    gtrReserveBar,
  ];
}

/// Runs the Buhlmann profile analysis of [input]. Top level so [compute] can
/// run it on a background isolate, where it keeps the UI responsive.
ProfileAnalysis runProfileAnalysis(ProfileAnalysisInput input) =>
    _analyze(_serviceFor(input), input);

/// How long [runProfileAnalysisInSlices] works before it lets the page
/// respond: most of a frame at 60 Hz, with room left to draw it.
const _slice = Duration(milliseconds: 10);

/// [runProfileAnalysis] for the browser, which has no isolates: there
/// [compute] runs on the UI thread, and a long dive would freeze the page,
/// taps and timers included, so the sweep's Skip could not get through until
/// the dive was done (#6050). This gives the page a turn between samples, and
/// arrives at the same analysis.
Future<ProfileAnalysis> runProfileAnalysisInSlices(
  ProfileAnalysisInput input,
) async {
  final service = _serviceFor(input);
  final replay = service.replayDecoStatuses(
    depths: input.depths,
    timestamps: input.timestamps,
    o2Fraction: input.o2Fraction,
    heFraction: input.heFraction,
    diveMode: input.diveMode,
    startCompartments: input.startCompartments,
    gasSegments: input.gasSegments,
    ascentGasPlan: _ascentGasPlanFor(input),
  );
  final statuses = <DecoStatus>[];
  final worked = Stopwatch()..start();
  for (final status in replay) {
    statuses.add(status);
    if (worked.elapsed < _slice) continue;
    // A timer, not a microtask: only that lets events and other timers run.
    await Future<void>.delayed(Duration.zero);
    worked.reset();
  }
  return _analyze(service, input, replayed: statuses);
}

ProfileAnalysisService _serviceFor(ProfileAnalysisInput input) =>
    ProfileAnalysisService(
      gfLow: input.gfLow,
      gfHigh: input.gfHigh,
      ppO2WarningThreshold: input.ppO2WarningThreshold,
      ppO2CriticalThreshold: input.ppO2CriticalThreshold,
      cnsWarningThreshold: input.cnsWarningThreshold,
      ascentRateWarning: input.ascentRateWarning,
      ascentRateCritical: input.ascentRateCritical,
      lastStopDepth: input.lastStopDepth,
      decoStopIncrement: input.decoStopIncrement,
      environment: input.environment,
      cnsCalculationMethod: input.cnsCalculationMethod,
    );

AscentGasPlan? _ascentGasPlanFor(ProfileAnalysisInput input) =>
    input.ascentGases != null && input.ascentGases!.isNotEmpty
    ? OptimalOcAscentGas(
        gases: input.ascentGases!,
        maxPpO2: input.ascentMaxPpO2,
      )
    : null;

ProfileAnalysis _analyze(
  ProfileAnalysisService service,
  ProfileAnalysisInput input, {
  List<DecoStatus>? replayed,
}) => service.analyze(
  diveId: input.diveId,
  depths: input.depths,
  timestamps: input.timestamps,
  o2Fraction: input.o2Fraction,
  heFraction: input.heFraction,
  startCns: input.startCns,
  pressures: input.pressures,
  consumptionPressures: input.consumptionPressures,
  diveMode: input.diveMode,
  setpointHigh: input.setpointHigh,
  setpointLow: input.setpointLow,
  scrInjectionRate: input.scrInjectionRate,
  scrSupplyO2Percent: input.scrSupplyO2Percent,
  scrVo2: input.scrVo2,
  startCompartments: input.startCompartments,
  startOtu: input.startOtu,
  gasSegments: input.gasSegments,
  ascentGasPlan: _ascentGasPlanFor(input),
  rebreatherPpO2Curve: input.rebreatherPpO2Curve,
  gtrReserveBar: input.gtrReserveBar,
  replayed: replayed,
);

/// Computes the analysis of an input.
typedef ProfileAnalysisRun =
    Future<ProfileAnalysis> Function(ProfileAnalysisInput input);

/// How an analysis is computed: on a background isolate, or in slices where
/// there are none.
ProfileAnalysisRun profileAnalysisRunFor({required bool isWeb}) => isWeb
    ? runProfileAnalysisInSlices
    : (input) => compute(runProfileAnalysis, input);

/// The [ProfileAnalysisRun] of this platform. A provider so a test can count
/// the runs, or hold one part way.
final profileAnalysisRunProvider = Provider<ProfileAnalysisRun>(
  (ref) => profileAnalysisRunFor(isWeb: HostPlatform.isWeb),
);
