import 'dart:math' as math;

import 'package:equatable/equatable.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/deco/ascent/ascent_gas_plan.dart';
import 'package:submersion/core/deco/ascent_rate_calculator.dart';
import 'package:submersion/core/deco/buhlmann_algorithm.dart';
import 'package:submersion/core/deco/constants/buhlmann_coefficients.dart';
import 'package:submersion/core/deco/deco_zone.dart';
import 'package:submersion/core/deco/entities/cns_calculation_method.dart';
import 'package:submersion/core/deco/entities/deco_status.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/core/deco/entities/esot_gas.dart';
import 'package:submersion/features/dive_log/domain/services/ccr_gas_schedule.dart';
import 'package:submersion/features/dive_log/domain/services/deco_zone_entry.dart';
import 'package:submersion/features/dive_log/domain/services/gas_time_remaining.dart';
import 'package:submersion/core/deco/entities/gradient_factor_source.dart';
import 'package:submersion/core/deco/entities/o2_exposure.dart';
import 'package:submersion/core/deco/entities/profile_gas_segment.dart';
import 'package:submersion/core/deco/entities/tissue_compartment.dart';
import 'package:submersion/core/deco/gas_density.dart';
import 'package:submersion/core/deco/gas_switch/gas_switch_efficiency.dart';
import 'package:submersion/core/deco/gas_switch/gas_switch_efficiency_analyzer.dart';
import 'package:submersion/core/deco/max_operating_depth.dart';
import 'package:submersion/core/deco/o2_toxicity_calculator.dart';
import 'package:submersion/core/deco/profile_depth_sanitizer.dart';
import 'package:submersion/core/deco/scr_calculator.dart';
import 'package:submersion/core/utils/time_weighted_mean.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;
import 'package:submersion/features/dive_log/domain/entities/counterdiffusion_analysis.dart';
import 'package:submersion/features/dive_log/domain/entities/profile_event.dart';
import 'package:submersion/features/dive_log/domain/services/counterdiffusion_ranges.dart';
import 'package:submersion/features/dive_log/domain/services/icd_switch_markers.dart';
import 'package:submersion/features/dive_log/domain/services/deco_stop_curve.dart';
import 'package:submersion/features/dive_log/domain/services/deco_stop_windows.dart';

/// Version of the deco computation behind [ProfileAnalysis].
///
/// Bump this whenever a change could flip [ProfileAnalysis.hadDecoObligation]
/// for an unchanged profile: a different algorithm, altered coefficients, or a
/// changed ceiling convention. Consumers that memoize an analysis-derived
/// answer fold it into their cache key, so a bump invalidates their stored
/// results. Currently used by the statistics deco-classification cache (#623).
///
/// v2: a dive with several computers is analysed over the primary source's
/// own samples, not every computer's interleaved by timestamp (#2888).
/// v3: a depth spike is repaired by time-weighted interpolation rather than
/// the midpoint of its neighbours, so an unevenly sampled dive replays
/// different depths (#3910).
/// v4: a logged dive's residual load no longer starts from a plan that was
/// never dived (#3924).
/// v5: tissues carried between dives off-gas at the dives' own surface, not at
/// 1.0 bar, so a repetitive dive with a known surface pressure, at altitude
/// above all, starts from different tissues (#3925).
/// v6: a dive's residual tissue load comes from its own diver's dives only,
/// so a shared logbook's dives no longer start loaded by each other (#3923).
const int analysisEngineVersion = 6;

/// Represents SAC calculated over a segment of the dive.
class SacSegment extends Equatable {
  /// Start timestamp of this segment (seconds from dive start)
  final int startTimestamp;

  /// End timestamp of this segment (seconds from dive start)
  final int endTimestamp;

  /// Average depth during this segment (meters)
  final double avgDepth;

  /// Minimum depth during this segment (meters)
  final double minDepth;

  /// Maximum depth during this segment (meters)
  final double maxDepth;

  /// SAC rate for this segment (bar/min at surface)
  final double sacRate;

  /// Gas consumed during this segment (bar)
  final double gasConsumed;

  /// Tank ID for gas-switch segmentation (optional)
  final String? tankId;

  /// Tank display name (optional)
  final String? tankName;

  /// Gas mix used in this segment (optional)
  final GasMix? gasMix;

  /// Dive phase for depth-phase segmentation (optional)
  final DivePhase? phase;

  /// Segmentation type that produced this segment
  final SacSegmentationType? segmentationType;

  /// Gas consumed in litres at 1 bar under the gas model, the same gas as
  /// [gasConsumed]; null when a cylinder it came from has no known size
  /// (issue #5308).
  final double? gasLiters;

  /// Seconds of this segment the diver was underwater, which [sacRate]
  /// divides by; null where it is the whole segment (issue #5308).
  final int? breathingSeconds;

  /// The ambient pressure, in bar, [sacRate] was divided by; null where it
  /// is not recorded.
  final double? ambientBar;

  const SacSegment({
    required this.startTimestamp,
    required this.endTimestamp,
    required this.avgDepth,
    required this.minDepth,
    required this.maxDepth,
    required this.sacRate,
    required this.gasConsumed,
    this.tankId,
    this.tankName,
    this.gasMix,
    this.phase,
    this.segmentationType,
    this.gasLiters,
    this.breathingSeconds,
    this.ambientBar,
  });

  /// RMV over this segment in L/min at the surface, under the gas model:
  /// [gasLiters] over the same time and ambient pressure as [sacRate]. Null
  /// without [gasLiters]; zero where the segment used no gas.
  double? get rmvRate {
    final liters = gasLiters;
    if (liters == null) return null;
    final exposure = exposureBarMinutes;
    if (exposure != null && exposure > 0) return liters / exposure;
    if (gasConsumed <= 0 || sacRate <= 0) return liters > 0 ? null : 0;
    return sacRate * liters / gasConsumed;
  }

  /// Breathing minutes times ambient pressure: what a rate over several
  /// segments divides their gas by, so the mean of the parts is the rate of
  /// the whole (issue #5308). Null where the segment did not record it.
  double? get exposureBarMinutes {
    final ambient = ambientBar;
    if (ambient == null) return null;
    return (breathingSeconds ?? durationSeconds) / 60.0 * ambient;
  }

  /// Duration of this segment in seconds
  int get durationSeconds => endTimestamp - startTimestamp;

  /// Duration of this segment in minutes
  double get durationMinutes => durationSeconds / 60.0;

  /// Get the midpoint timestamp (useful for charting)
  int get midTimestamp => (startTimestamp + endTimestamp) ~/ 2;

  /// Display label for this segment based on its type
  String get displayLabel {
    if (phase != null) {
      return phase!.displayName;
    }
    if (tankName != null) {
      return tankName!;
    }
    if (gasMix != null) {
      return gasMix!.name;
    }
    // Default: time range
    final startMin = startTimestamp ~/ 60;
    final endMin = endTimestamp ~/ 60;
    return '$startMin-${endMin}min';
  }

  @override
  List<Object?> get props => [
    startTimestamp,
    endTimestamp,
    avgDepth,
    minDepth,
    maxDepth,
    sacRate,
    gasConsumed,
    tankId,
    tankName,
    gasMix,
    phase,
    segmentationType,
    gasLiters,
    breathingSeconds,
    ambientBar,
  ];
}

/// Type of segmentation for SAC calculation.
enum SacSegmentationType {
  /// Fixed time intervals (e.g., every 5 minutes)
  timeInterval,

  /// Segments based on depth zones
  depthBased,

  /// Segments divided by gas/tank switches
  gasSwitch,

  /// Segments based on dive phases (descent, bottom, ascent, etc.)
  depthPhase,
}

/// Represents a phase of the dive for depth-phase segmentation.
enum DivePhase {
  /// Descending to depth
  descent,

  /// At bottom depth (within 15% of max depth)
  bottom,

  /// Ascending to surface
  ascent,

  /// Safety stop (3-6m for 3+ minutes)
  safetyStop,

  /// Decompression stop
  deco;

  /// Display name for UI
  String get displayName {
    return switch (this) {
      DivePhase.descent => 'Descent',
      DivePhase.bottom => 'Bottom',
      DivePhase.ascent => 'Ascent',
      DivePhase.safetyStop => 'Safety Stop',
      DivePhase.deco => 'Deco',
    };
  }
}

/// Complete analysis results for a dive profile.
class ProfileAnalysis {
  /// Ascent rate at each profile point
  final List<AscentRatePoint> ascentRates;

  /// Ascent rate statistics
  final AscentRateStats ascentRateStats;

  /// Ascent rate violations
  final List<AscentRateViolation> ascentRateViolations;

  /// Auto-detected and imported events
  final List<ProfileEvent> events;

  /// Holds in the safety stop band that were required decompression, so they
  /// carry no safety stop event. Filled in by `overlayComputerDecoData`, the
  /// first point that knows which deco reading this analysis ends up showing.
  final List<StopWindow> decoStopWindows;

  /// Decompression ceiling at each profile point (meters)
  final List<double> ceilingCurve;

  /// Decompression stop level at each profile point (meters).
  ///
  /// For calculated data this is the deepest stop of the ascent plan from each
  /// point, 0 where the plan holds none even under a ceiling (#5296). The
  /// chart draws it as a stepped band. For
  /// computer-sourced data the overlay in profile_analysis_provider.dart
  /// replaces it with the raw stop depths the computer reported.
  final List<double> decoStopCurve;

  /// NDL at each profile point (seconds, -1 if in deco)
  final List<int> ndlCurve;

  /// Decompression status at each point
  final List<DecoStatus> decoStatuses;

  /// Seconds from the dive's zero point of each sample this analysis was
  /// computed from, one per point of its per-sample curves ([decoStatuses]
  /// among them). A view that puts those curves on a clock reads these, so a
  /// retained analysis is never paired with the times of a profile that has
  /// changed since (issue #4503). Empty for an analysis built outside
  /// [ProfileAnalysisService.analyze].
  final List<int> sampleTimestamps;

  /// Oxygen toxicity exposure
  final O2Exposure o2Exposure;

  /// ppO2 at each profile point (bar)
  final List<double> ppO2Curve;

  /// Individual CCR O2 cell readings at each profile point (bar). Outer list is
  /// indexed by cell (0-based: cell 1, cell 2, ...), inner list is per sample
  /// with null where that cell had no reading. Null when the dive has no cells.
  final List<List<double?>>? o2SensorCurves;

  /// Raw O2 cell output at each profile point (mV), shaped like
  /// [o2SensorCurves]. Derived independently of the ppO2 resolution: a computer
  /// with an untrusted calibration reports these and no bar value at all
  /// (issue #810). Null when no cell reports millivolts.
  final List<List<int?>>? o2CellMvCurves;

  /// True when [ppO2Curve] values are derived from averaging O2 cells (no
  /// computer-supplied ppO2 was available). Used to label the chart tooltip.
  final bool ppO2FromSensorAverage;

  /// True when [decoStopCurve] is the computer's while [ceilingCurve] stays the
  /// calculated curve, so the chart labels the ceiling as calculated, with or
  /// without stops to draw (issues #2552, #5288).
  final bool computerStopsWithCalculatedCeiling;

  /// Whether the recorded data says which stops the computer asked for, none
  /// included; null when no computer data was looked at.
  final bool? hasComputerStopInfo;

  /// True when [decoStopCurve] is the computer's, not the ascent plan's.
  final bool decoStopsFromComputer;

  /// Whether a spent NDL over an empty [decoStopCurve] is the ascent plan
  /// clearing the ceiling on the way up (#5296): the NDL and the stops are
  /// both the calculation's. A computer's band is empty also where it was in
  /// deco and named no stop, and its NDL says nothing of the plan's stops.
  bool get decoIsPlanned => recordedNdlCurve == null && !decoStopsFromComputer;

  /// The calculated stops when [decoStopCurve] is the computer's but the
  /// computer recorded no stops; null otherwise. Never drawn.
  final List<double>? decoStopFallback;

  /// [decoStopCurve], or the calculated stops where the computer recorded none.
  /// For figures, which would otherwise read "no deco".
  List<double> get decoStopCurveWithFallback =>
      decoStopFallback ?? decoStopCurve;

  /// The lines the computer recorded; null when no computer data was looked
  /// at.
  final Set<ComputerMetric>? recordedComputerMetrics;

  /// On DC, the computer's NDL, TTS and CNS with their gaps left empty; null
  /// when calculated. [ndlCurve], [ttsCurve] and [cnsCurve] fill the gaps
  /// from the calculation for the figures (#5299). A short gap holds the
  /// reading before it, so a computer that logs every few samples still
  /// draws one line. When the computer flagged deco but logged no NDL
  /// numbers, [recordedNdlCurve] is the calculated NDL with those flags, as
  /// the profile shows it whichever NDL source the diver picked.
  final List<int?>? recordedNdlCurve;
  final List<int?>? recordedTtsCurve;
  final List<double?>? recordedCnsCurve;

  /// The NDL, TTS and CNS lines as the profile draws them.
  List<int?> get displayNdlCurve => recordedNdlCurve ?? ndlCurve;
  List<int?>? get displayTtsCurve => recordedTtsCurve ?? ttsCurve;
  List<double?>? get displayCnsCurve => recordedCnsCurve ?? cnsCurve;

  /// SAC rate at each point (bar/min at surface) - null if no pressure data
  final List<double>? sacCurve;

  /// Smoothed SAC curve (rolling average, bar/min at surface) - better for visualization
  final List<double>? smoothedSacCurve;

  /// SAC calculated over time-based segments (e.g., 5-minute intervals)
  final List<SacSegment>? sacSegments;

  /// ppN2 (partial pressure of nitrogen) at each profile point (bar)
  final List<double>? ppN2Curve;

  /// ppHe (partial pressure of helium) at each profile point (bar)
  final List<double>? ppHeCurve;

  /// Maximum Operating Depth for current gas at each point (meters)
  final List<double>? modCurve;

  /// Gas density at each profile point (g/L)
  final List<double>? densityCurve;

  /// Gradient Factor % at each profile point (0-100+, percent of M-value used)
  final List<double>? gfCurve;

  /// Surface GF% (what GF would be if surfaced now) at each point (0-100+)
  final List<double>? surfaceGfCurve;

  /// Mean depth from start to each profile point (meters)
  final List<double>? meanDepthCurve;

  /// Time To Surface at each profile point (seconds)
  final List<int>? ttsCurve;

  /// Gas time remaining at each profile point (seconds); null entries are
  /// where an air-integrated computer would blank the display (surface, SAC
  /// window not yet full, pressure not falling, deco ceiling). Null when the
  /// dive has no pressure data. See [calculateGtrCurve].
  final List<int?>? gtrCurve;

  /// Cumulative CNS% at each profile point (includes residual from prior dives)
  final List<double>? cnsCurve;

  /// Cumulative OTU at each profile point
  final List<double>? otuCurve;

  /// Cumulative ESOT (DMAC 35) of this dive alone at each profile point.
  final List<double>? esotCurve;

  /// What the dive breathed, as DMAC 35's diving-day rules read it.
  final EsotGas esotGas;

  /// Maximum depth reached (meters)
  final double maxDepth;

  /// Average depth (meters)
  final double averageDepth;

  /// Timestamp of max depth
  final int maxDepthTimestamp;

  /// Dive duration in seconds
  final int durationSeconds;

  /// The gradient factors this analysis ran with, and where they came from.
  ///
  /// Every deco-derived number here -- [ceilingCurve], [ndlCurve], [ttsCurve],
  /// [gfCurve], [surfaceGfCurve], [decoStatuses] -- is a function of this pair,
  /// so a surface that prints any of them can say what produced them. When the
  /// dive recorded no gradient factors the origin is [GfOrigin.diverSettings],
  /// and displaying the numbers without that qualifier is the #1047 bug.
  ///
  /// Null means unattributed, which is a state rather than a number: an
  /// analysis nobody configured has no business claiming any diver's settings.
  /// [ProfileAnalysisService] always stamps its own, so null in practice means
  /// a directly-constructed [ProfileAnalysis] (chiefly [ProfileAnalysis.empty]
  /// and tests built on it). Consumers fall back to the per-sample
  /// [DecoStatus] pair and show no provenance.
  final GradientFactorSource? gfSource;

  /// The water and surface pressure every pressure-derived number here was
  /// read against: the deco curves and the oxygen and gas curves alike, so a
  /// surface extrapolating one of them back to the surface uses the same
  /// pressures (issue #3958).
  final DiveEnvironment environment;

  /// True when this is a rebreather dive whose loop could not be modelled (no
  /// setpoint, no measured loop ppO2), so tissue loading and everything built
  /// on it (NDL, ceiling, TTS, GF, inert-gas overlays) were deliberately not
  /// computed. Loading the tissues from a cylinder's open-circuit mix instead
  /// would be wrong by an order of magnitude (issue #2593).
  final bool tissueLoadingWithheld;

  /// The `AnalysisSettings.fingerprint` of the diver settings this analysis
  /// ran on, stamped by the analysis pipeline. A result persisted from it
  /// stores this so a later change to those settings can be detected
  /// (issue #2592). Null for an analysis built outside the pipeline.
  final String? inputsFingerprint;

  /// Late and missed deco gas switches against the ideal ascent (#2939).
  /// Null off the open-circuit path or with fewer than two gases. Read-only:
  /// computing it changes no other field.
  final GasSwitchEfficiency? gasSwitchEfficiency;

  /// Where the tissue model shows isobaric counterdiffusion, and the gas
  /// switches that break the rule of fifths (#4530). Read-only like
  /// [gasSwitchEfficiency]; none when tissue loading is withheld.
  final CounterdiffusionAnalysis counterdiffusion;

  /// The deco zone at each sample in meters, negative above the surface
  /// (issue #5275). Empty unless the calculated profile owed deco: every dive
  /// surfaces supersaturated. Never overlaid with computer data.
  final List<double> decoZoneCurve;

  /// Where the final ascent enters the deco zone, if it does.
  final DecoZoneEntry? decoZoneEntry;

  const ProfileAnalysis({
    required this.ascentRates,
    required this.ascentRateStats,
    required this.ascentRateViolations,
    required this.events,
    this.decoStopWindows = const [],
    required this.ceilingCurve,
    this.decoStopCurve = const [],
    this.sampleTimestamps = const [],
    required this.ndlCurve,
    required this.decoStatuses,
    required this.o2Exposure,
    required this.ppO2Curve,
    this.o2SensorCurves,
    this.o2CellMvCurves,
    this.ppO2FromSensorAverage = false,
    this.computerStopsWithCalculatedCeiling = false,
    this.hasComputerStopInfo,
    this.decoStopsFromComputer = false,
    this.decoStopFallback,
    this.recordedComputerMetrics,
    this.recordedNdlCurve,
    this.recordedTtsCurve,
    this.recordedCnsCurve,
    this.sacCurve,
    this.smoothedSacCurve,
    this.sacSegments,
    this.ppN2Curve,
    this.ppHeCurve,
    this.modCurve,
    this.densityCurve,
    this.gfCurve,
    this.surfaceGfCurve,
    this.meanDepthCurve,
    this.ttsCurve,
    this.gtrCurve,
    this.cnsCurve,
    this.otuCurve,
    this.esotCurve,
    this.esotGas = EsotGas.air,
    required this.maxDepth,
    required this.averageDepth,
    required this.maxDepthTimestamp,
    required this.durationSeconds,
    this.gfSource,
    this.environment = DiveEnvironment.standard,
    this.tissueLoadingWithheld = false,
    this.inputsFingerprint,
    this.gasSwitchEfficiency,
    this.counterdiffusion = CounterdiffusionAnalysis.none,
    this.decoZoneCurve = const [],
    this.decoZoneEntry,
  });

  /// Whether diver went into decompression obligation
  bool get hadDecoObligation => ndlCurve.any((ndl) => ndl < 0);

  /// Whether any ascent rate violations occurred
  bool get hadAscentViolations => ascentRateViolations.isNotEmpty;

  /// Whether any critical ascent violations occurred
  bool get hadCriticalAscentViolations =>
      ascentRateViolations.any((v) => v.isCritical);

  /// Whether ppO2 exceeded warning threshold
  bool get hadPpO2Warning => o2Exposure.ppO2Warning;

  /// Whether ppO2 exceeded critical threshold
  bool get hadPpO2Critical => o2Exposure.ppO2Critical;

  /// Get all warning events
  List<ProfileEvent> get warningEvents =>
      events.where((e) => e.severity == EventSeverity.warning).toList();

  /// Get all alert events
  List<ProfileEvent> get alertEvents =>
      events.where((e) => e.severity == EventSeverity.alert).toList();

  /// Whether ppN2 curve data is available
  bool get hasPpN2Data => ppN2Curve != null && ppN2Curve!.isNotEmpty;

  /// Whether ppHe curve data is available (trimix dive)
  bool get hasPpHeData =>
      ppHeCurve != null && ppHeCurve!.any((he) => he > 0.001);

  /// Whether MOD curve data is available
  bool get hasModData => modCurve != null && modCurve!.isNotEmpty;

  /// Whether density curve data is available
  bool get hasDensityData => densityCurve != null && densityCurve!.isNotEmpty;

  /// Whether GF curve data is available
  bool get hasGfData => gfCurve != null && gfCurve!.isNotEmpty;

  /// Whether surface GF curve data is available
  bool get hasSurfaceGfData =>
      surfaceGfCurve != null && surfaceGfCurve!.isNotEmpty;

  /// Whether mean depth curve data is available
  bool get hasMeanDepthData =>
      meanDepthCurve != null && meanDepthCurve!.isNotEmpty;

  /// Whether TTS curve data is available
  bool get hasTtsData => ttsCurve != null && ttsCurve!.isNotEmpty;

  /// Whether any sample carries a gas time remaining value. A curve of
  /// nothing but blanks is not data, and the chart's own availability check
  /// agrees; the two must not disagree about whether to offer the metric.
  bool get hasGtrData => gtrCurve?.any((v) => v != null) ?? false;

  /// Whether CNS curve data is available
  bool get hasCnsData => cnsCurve != null && cnsCurve!.isNotEmpty;

  /// Whether OTU curve data is available
  bool get hasOtuData => otuCurve != null && otuCurve!.isNotEmpty;

  /// Create a copy with optional field overrides.
  ProfileAnalysis copyWith({
    List<AscentRatePoint>? ascentRates,
    AscentRateStats? ascentRateStats,
    List<AscentRateViolation>? ascentRateViolations,
    List<ProfileEvent>? events,
    List<StopWindow>? decoStopWindows,
    List<double>? ceilingCurve,
    List<double>? decoStopCurve,
    List<int>? ndlCurve,
    List<DecoStatus>? decoStatuses,
    List<int>? sampleTimestamps,
    O2Exposure? o2Exposure,
    List<double>? ppO2Curve,
    List<List<double?>>? o2SensorCurves,
    List<List<int?>>? o2CellMvCurves,
    bool? ppO2FromSensorAverage,
    bool? computerStopsWithCalculatedCeiling,
    bool? hasComputerStopInfo,
    bool? decoStopsFromComputer,
    List<double>? decoStopFallback,
    Set<ComputerMetric>? recordedComputerMetrics,
    List<int?>? recordedNdlCurve,
    List<int?>? recordedTtsCurve,
    List<double?>? recordedCnsCurve,
    // Drops the recorded curves this copy is not given, so re-overlaying an
    // analysis on Calc does not keep the DC lines of an earlier overlay.
    bool clearRecordedCurves = false,
    List<double>? sacCurve,
    List<double>? smoothedSacCurve,
    List<SacSegment>? sacSegments,
    List<double>? ppN2Curve,
    List<double>? ppHeCurve,
    List<double>? modCurve,
    List<double>? densityCurve,
    List<double>? gfCurve,
    List<double>? surfaceGfCurve,
    List<double>? meanDepthCurve,
    List<int>? ttsCurve,
    List<int?>? gtrCurve,
    List<double>? cnsCurve,
    List<double>? otuCurve,
    List<double>? esotCurve,
    EsotGas? esotGas,
    double? maxDepth,
    double? averageDepth,
    int? maxDepthTimestamp,
    int? durationSeconds,
    GradientFactorSource? gfSource,
    DiveEnvironment? environment,
    bool? tissueLoadingWithheld,
    String? inputsFingerprint,
    GasSwitchEfficiency? gasSwitchEfficiency,
    CounterdiffusionAnalysis? counterdiffusion,
    List<double>? decoZoneCurve,
    DecoZoneEntry? decoZoneEntry,
  }) {
    return ProfileAnalysis(
      ascentRates: ascentRates ?? this.ascentRates,
      ascentRateStats: ascentRateStats ?? this.ascentRateStats,
      ascentRateViolations: ascentRateViolations ?? this.ascentRateViolations,
      events: events ?? this.events,
      decoStopWindows: decoStopWindows ?? this.decoStopWindows,
      ceilingCurve: ceilingCurve ?? this.ceilingCurve,
      decoStopCurve: decoStopCurve ?? this.decoStopCurve,
      ndlCurve: ndlCurve ?? this.ndlCurve,
      decoStatuses: decoStatuses ?? this.decoStatuses,
      sampleTimestamps: sampleTimestamps ?? this.sampleTimestamps,
      o2Exposure: o2Exposure ?? this.o2Exposure,
      ppO2Curve: ppO2Curve ?? this.ppO2Curve,
      o2SensorCurves: o2SensorCurves ?? this.o2SensorCurves,
      o2CellMvCurves: o2CellMvCurves ?? this.o2CellMvCurves,
      ppO2FromSensorAverage:
          ppO2FromSensorAverage ?? this.ppO2FromSensorAverage,
      computerStopsWithCalculatedCeiling:
          computerStopsWithCalculatedCeiling ??
          this.computerStopsWithCalculatedCeiling,
      hasComputerStopInfo: hasComputerStopInfo ?? this.hasComputerStopInfo,
      decoStopsFromComputer:
          decoStopsFromComputer ??
          (clearRecordedCurves ? false : this.decoStopsFromComputer),
      decoStopFallback: decoStopFallback ?? this.decoStopFallback,
      recordedComputerMetrics:
          recordedComputerMetrics ?? this.recordedComputerMetrics,
      recordedNdlCurve:
          recordedNdlCurve ??
          (clearRecordedCurves ? null : this.recordedNdlCurve),
      recordedTtsCurve:
          recordedTtsCurve ??
          (clearRecordedCurves ? null : this.recordedTtsCurve),
      recordedCnsCurve:
          recordedCnsCurve ??
          (clearRecordedCurves ? null : this.recordedCnsCurve),
      sacCurve: sacCurve ?? this.sacCurve,
      smoothedSacCurve: smoothedSacCurve ?? this.smoothedSacCurve,
      sacSegments: sacSegments ?? this.sacSegments,
      ppN2Curve: ppN2Curve ?? this.ppN2Curve,
      ppHeCurve: ppHeCurve ?? this.ppHeCurve,
      modCurve: modCurve ?? this.modCurve,
      densityCurve: densityCurve ?? this.densityCurve,
      gfCurve: gfCurve ?? this.gfCurve,
      surfaceGfCurve: surfaceGfCurve ?? this.surfaceGfCurve,
      meanDepthCurve: meanDepthCurve ?? this.meanDepthCurve,
      ttsCurve: ttsCurve ?? this.ttsCurve,
      gtrCurve: gtrCurve ?? this.gtrCurve,
      cnsCurve: cnsCurve ?? this.cnsCurve,
      otuCurve: otuCurve ?? this.otuCurve,
      esotCurve: esotCurve ?? this.esotCurve,
      esotGas: esotGas ?? this.esotGas,
      maxDepth: maxDepth ?? this.maxDepth,
      averageDepth: averageDepth ?? this.averageDepth,
      maxDepthTimestamp: maxDepthTimestamp ?? this.maxDepthTimestamp,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      gfSource: gfSource ?? this.gfSource,
      environment: environment ?? this.environment,
      tissueLoadingWithheld:
          tissueLoadingWithheld ?? this.tissueLoadingWithheld,
      inputsFingerprint: inputsFingerprint ?? this.inputsFingerprint,
      gasSwitchEfficiency: gasSwitchEfficiency ?? this.gasSwitchEfficiency,
      counterdiffusion: counterdiffusion ?? this.counterdiffusion,
      decoZoneCurve: decoZoneCurve ?? this.decoZoneCurve,
      decoZoneEntry: decoZoneEntry ?? this.decoZoneEntry,
    );
  }

  /// Create an empty analysis
  factory ProfileAnalysis.empty() {
    return const ProfileAnalysis(
      ascentRates: [],
      ascentRateStats: AscentRateStats(
        maxAscentRate: 0,
        maxDescentRate: 0,
        averageAscentRate: 0,
        averageDescentRate: 0,
        violationCount: 0,
        criticalViolationCount: 0,
        timeInViolation: 0,
      ),
      ascentRateViolations: [],
      events: [],
      ceilingCurve: [],
      ndlCurve: [],
      decoStatuses: [],
      o2Exposure: O2Exposure(),
      ppO2Curve: [],
      maxDepth: 0,
      averageDepth: 0,
      maxDepthTimestamp: 0,
      durationSeconds: 0,
    );
  }
}

/// Service for analyzing dive profiles.
class ProfileAnalysisService {
  final AscentRateCalculator _ascentRateCalculator;
  final O2ToxicityCalculator _o2ToxicityCalculator;
  final BuhlmannAlgorithm _buhlmannAlgorithm;
  final GradientFactorSource _gfSource;
  final DiveEnvironment _environment;
  final Uuid _uuid;

  /// [gfSource] names the gradient factors AND where they came from, and takes
  /// precedence over [gfLow]/[gfHigh] when given (#1047). Passing the pair and
  /// its provenance as one value is what stops the analysis from reporting one
  /// set of numbers while having decompressed on another. Callers that supply
  /// only [gfLow]/[gfHigh] are, by construction, configuring the service from
  /// the diver's own settings, so the derived source says so.
  ProfileAnalysisService({
    double ascentRateWarning = 9.0,
    double ascentRateCritical = 12.0,
    double ppO2WarningThreshold = 1.4,
    double ppO2CriticalThreshold = 1.6,
    int cnsWarningThreshold = 80,
    double gfLow = 0.30,
    double gfHigh = 0.70,
    GradientFactorSource? gfSource,
    double lastStopDepth = 3.0,
    double decoStopIncrement = 3.0,
    DiveEnvironment environment = DiveEnvironment.standard,
    CnsCalculationMethod cnsCalculationMethod = CnsCalculationMethod.shearwater,
  }) : _ascentRateCalculator = AscentRateCalculator(
         warningThreshold: ascentRateWarning,
         criticalThreshold: ascentRateCritical,
       ),
       _o2ToxicityCalculator = O2ToxicityCalculator(
         ppO2WarningThreshold: ppO2WarningThreshold,
         ppO2CriticalThreshold: ppO2CriticalThreshold,
         cnsWarningThreshold: cnsWarningThreshold,
         cnsMethod: cnsCalculationMethod,
         environment: environment,
       ),
       _buhlmannAlgorithm = BuhlmannAlgorithm(
         gfLow: gfSource?.lowFraction ?? gfLow,
         gfHigh: gfSource?.highFraction ?? gfHigh,
         lastStopDepth: lastStopDepth,
         stopIncrement: decoStopIncrement,
         environment: environment,
       ),
       _gfSource =
           gfSource ??
           GradientFactorSource(
             low: (gfLow * 100).round(),
             high: (gfHigh * 100).round(),
             origin: GfOrigin.diverSettings,
           ),
       _environment = environment,
       _uuid = const Uuid();

  /// The gradient factors this service decompresses with, and their origin.
  GradientFactorSource get gfSource => _gfSource;

  /// The decompression statuses [analyze] works out for the same arguments,
  /// one sample at a time: nearly all of what a long dive costs.
  ///
  /// For a caller with no isolate to run on (the browser), which can let the
  /// page respond between samples (#6050). Iterate it once and to the end,
  /// then hand the list to [analyze] as `replayed`, on this same service.
  Iterable<DecoStatus> replayDecoStatuses({
    required List<double> depths,
    required List<int> timestamps,
    double o2Fraction = airO2Fraction,
    double heFraction = 0.0,
    DiveMode diveMode = DiveMode.oc,
    List<TissueCompartment>? startCompartments,
    List<ProfileGasSegment>? gasSegments,
    AscentGasPlan? ascentGasPlan,
  }) {
    // As analyze answers these: with no decompression at all.
    if (depths.isEmpty ||
        depths.length != timestamps.length ||
        diveMode == DiveMode.gauge) {
      return const [];
    }
    return _replay(
      depths: repairDepthOutliers(depths, timestamps),
      timestamps: timestamps,
      o2Fraction: o2Fraction,
      heFraction: heFraction,
      diveMode: diveMode,
      startCompartments: startCompartments,
      gasSegments: gasSegments,
      ascentGasPlan: ascentGasPlan,
    );
  }

  /// [replayDecoStatuses] over depths already repaired.
  Iterable<DecoStatus> _replay({
    required List<double> depths,
    required List<int> timestamps,
    required double o2Fraction,
    required double heFraction,
    required DiveMode diveMode,
    required List<TissueCompartment>? startCompartments,
    required List<ProfileGasSegment>? gasSegments,
    required AscentGasPlan? ascentGasPlan,
  }) {
    if (startCompartments != null) {
      if (startCompartments.length != zhl16CompartmentCount) {
        throw ArgumentError(
          'startCompartments must have exactly $zhl16CompartmentCount '
          'elements, got ${startCompartments.length}',
        );
      }
      _buhlmannAlgorithm.setCompartments(startCompartments);
    } else {
      _buhlmannAlgorithm.reset();
    }
    // Withheld on a rebreather with no loop schedule: see
    // tissueLoadingWithheld in [analyze].
    if (gasSegments == null &&
        (diveMode == DiveMode.ccr || diveMode == DiveMode.scr)) {
      return const [];
    }
    // Gas segments drive the deco integration whenever provided: for OC they
    // carry the recorded tank/switch schedule; for CCR they carry the diluent
    // fractions plus the loop setpoint per segment, which the engine turns into
    // constant-ppO2 loading and a loop-held ascent (issue #455).
    return _buhlmannAlgorithm.replayProfile(
      depths: depths,
      timestamps: timestamps,
      gasSegments:
          gasSegments ??
          [
            ProfileGasSegment(
              startTimestamp: 0,
              fN2: 1.0 - o2Fraction - heFraction,
              fHe: heFraction,
            ),
          ],
      ascentGasPlan: gasSegments == null ? null : ascentGasPlan,
    );
  }

  /// Analyze a complete dive profile.
  ///
  /// [diveId] is the dive's unique identifier.
  /// [depths] is a list of depths in meters.
  /// [timestamps] is a list of timestamps in seconds from dive start.
  /// [o2Fraction] is the oxygen fraction (0.0-1.0), default air.
  /// [heFraction] is the helium fraction (0.0-1.0), default 0.
  /// [startCns] is starting CNS% from previous dives.
  /// [pressures] is optional tank pressure data, for gas time remaining and,
  /// without [consumptionPressures], the SAC curve. [consumptionPressures]
  /// is the cylinders' logged drops laid over the dive, in bar of the
  /// reference cylinder (issue #5308), for the SAC curve.
  /// [diveMode] is the dive mode (OC, CCR, SCR), default OC.
  /// [setpointHigh] is the CCR high setpoint (bar), used for bottom phase.
  /// [setpointLow] is the optional CCR low setpoint (bar), for descent/ascent.
  /// [lowSetpointMaxDepth] is the depth (m) to switch from low to high setpoint.
  /// [scrInjectionRate] is the SCR injection rate (L/min at surface).
  /// [scrSupplyO2Percent] is the SCR supply gas O2 percentage.
  /// [scrVo2] is the assumed metabolic O2 consumption (L/min) for SCR.
  /// [startCompartments] is optional pre-loaded tissue state from a previous
  /// dive (must have exactly [zhl16CompartmentCount] elements if provided).
  /// [startOtu] is cumulative OTU from earlier same-day dives (non-negative).
  /// [gasSegments] optionally provides a time-ordered gas schedule for
  /// decompression calculations across the profile.
  /// [rebreatherPpO2Curve] is the per-sample ppO2 (bar) resolved from O2 cells
  /// or the setpoint for CCR/SCR dives. When provided and aligned with [depths]
  /// it drives the ppO2, CNS, and OTU calculations directly, so they match the
  /// measured loop ppO2 rather than a setpoint or OC depth x FO2 fallback. A
  /// curve whose length does not match [depths] is treated as absent and the
  /// usual setpoint/SCR fallback applies.
  /// [replayed] is every status [replayDecoStatuses] gave on this service for
  /// the same arguments, when the caller already has them; else they are
  /// worked out here.
  ProfileAnalysis analyze({
    required String diveId,
    required List<double> depths,
    required List<int> timestamps,
    double o2Fraction = airO2Fraction,
    double heFraction = 0.0,
    double startCns = 0.0,
    List<double>? pressures,
    List<double>? consumptionPressures,
    DiveMode diveMode = DiveMode.oc,
    double? setpointHigh,
    double? setpointLow,
    double lowSetpointMaxDepth = 6.0,
    double? scrInjectionRate,
    double? scrSupplyO2Percent,
    double scrVo2 = ScrCalculator.defaultVo2,
    List<TissueCompartment>? startCompartments,
    double startOtu = 0.0,
    List<ProfileGasSegment>? gasSegments,
    AscentGasPlan? ascentGasPlan,
    List<double>? rebreatherPpO2Curve,
    double gtrReserveBar = defaultGtrReserveBar,
    List<DecoStatus>? replayed,
  }) {
    if (depths.isEmpty || depths.length != timestamps.length) {
      // Still an answer from a configured service, so it can say which
      // gradient factors it would have used.
      return ProfileAnalysis.empty().copyWith(
        gfSource: _gfSource,
        environment: _environment,
      );
    }

    // Repair implausible single-sample depth readings once, here, so every
    // curve derived below (ascent rates, ceilings, NDL, tissue state, events)
    // sees the same series. Sanitizing further downstream would let the
    // Buhlmann replay and the ascent-rate overlay disagree about the depth at
    // a given sample. The repair preserves length, which consumers rely on to
    // index analysis curves against the raw profile.
    depths = repairDepthOutliers(depths, timestamps);

    if (startOtu < 0) {
      throw ArgumentError('startOtu must be non-negative, got $startOtu');
    }

    final n2Fraction = 1.0 - o2Fraction - heFraction;

    // Calculate ascent rates
    final ascentRates = _ascentRateCalculator.calculateProfileRates(
      depths,
      timestamps,
    );
    final ascentRateStats = _ascentRateCalculator.getStats(ascentRates);
    final ascentRateViolations = _ascentRateCalculator.findViolations(
      ascentRates,
    );

    // Gauge (bottom-timer) dives record depth and time only. No gas is known,
    // so decompression, ppO2, CNS/OTU, MOD, and gas-density analysis are not
    // meaningful and must never be fabricated from an assumed air mix. Surface
    // the depth/time-derived data (ascent rates, depth stats, events) and leave
    // every gas/deco curve empty so panels and chart overlays report "no data".
    if (diveMode == DiveMode.gauge) {
      double maxDepth = 0;
      int maxDepthTimestamp = 0;
      for (int i = 0; i < depths.length; i++) {
        if (depths[i] > maxDepth) {
          maxDepth = depths[i];
          maxDepthTimestamp = timestamps[i];
        }
      }
      final meanDepthCurve = _calculateMeanDepthCurve(depths, timestamps);
      final gaugeEvents = _detectEvents(
        diveId: diveId,
        depths: depths,
        timestamps: timestamps,
        ascentRates: ascentRates,
        ascentRateViolations: ascentRateViolations,
        ndlCurve: const [],
        ppO2Curve: const [],
        maxDepth: maxDepth,
        maxDepthTimestamp: maxDepthTimestamp,
      );
      return ProfileAnalysis(
        ascentRates: ascentRates,
        ascentRateStats: ascentRateStats,
        ascentRateViolations: ascentRateViolations,
        events: gaugeEvents,
        ceilingCurve: const [],
        ndlCurve: const [],
        decoStatuses: const [],
        sampleTimestamps: timestamps,
        o2Exposure: const O2Exposure(),
        ppO2Curve: const [],
        meanDepthCurve: meanDepthCurve,
        esotGas: EsotGas.unknown,
        maxDepth: maxDepth,
        averageDepth: meanDepthCurve.last,
        maxDepthTimestamp: maxDepthTimestamp,
        durationSeconds: timestamps.isNotEmpty
            ? timestamps.last - timestamps.first
            : 0,
        gfSource: _gfSource,
        environment: _environment,
      );
    }

    // The OC gas-aware CNS/OTU/fraction metrics below are OC-only: rebreather
    // CNS/OTU come from the resolved loop ppO2 curve instead.
    final useOcGasSegments = diveMode == DiveMode.oc && gasSegments != null;
    // A rebreather's inspired inert pressure depends on the loop ppO2. With no
    // loop schedule there is nothing to load the tissues from: the first
    // cylinder's open-circuit mix is the O2 supply or a bailout as often as
    // not, and its numbers would be fiction (issue #2593). Withhold them.
    final isRebreather = diveMode == DiveMode.ccr || diveMode == DiveMode.scr;
    final tissueLoadingWithheld = isRebreather && gasSegments == null;
    final decoStatuses =
        replayed ??
        _replay(
          depths: depths,
          timestamps: timestamps,
          o2Fraction: o2Fraction,
          heFraction: heFraction,
          diveMode: diveMode,
          startCompartments: startCompartments,
          gasSegments: gasSegments,
          ascentGasPlan: ascentGasPlan,
        ).toList();
    final ceilingCurve = decoStatuses.map((s) => s.ceilingMeters).toList();
    final decoStopCurve = decoStopCurveFromStatuses(decoStatuses);
    final ndlCurve = decoStatuses.map((s) => s.ndlSeconds).toList();
    final decoZoneCurve = ndlCurve.any((ndl) => ndl < 0)
        ? [
            for (final status in decoStatuses)
              decoZoneMeters(status.compartments, _environment),
          ]
        : const <double>[];

    final ocGasMetrics = useOcGasSegments
        ? _calculateOcGasAwareMetrics(
            depths: depths,
            timestamps: timestamps,
            gasSegments: gasSegments,
            startCns: startCns,
          )
        : null;

    // A measured ppO2 curve (from O2 cells/setpoint) takes priority for
    // rebreather dives: it reflects the actual loop ppO2, unlike the setpoint
    // (which may be absent for imported dives) or the OC depth x FO2 fallback.
    // Resolve to a non-null local once so each dive-mode branch can rely on a
    // plain != null check for promotion.
    final measuredPpO2 =
        rebreatherPpO2Curve != null &&
            rebreatherPpO2Curve.length == depths.length
        ? rebreatherPpO2Curve
        : null;

    // Calculate ppO2 curve based on dive mode
    final List<double> ppO2Curve;
    switch (diveMode) {
      case DiveMode.ccr:
        // CCR ppO2 must come from measured loop data or the setpoint, never the
        // OC depth x FO2 fallback (that uses the diluent/first-tank O2 and
        // grossly overstates CNS). With no ppO2 data at all, leave it unknown
        // (zero) rather than fabricate a value.
        final ccrSetpoint = setpointHigh ?? setpointLow;
        final List<double> loopPpO2;
        if (measuredPpO2 != null) {
          // CCR: measured loop ppO2 from O2 cells / setpoint
          loopPpO2 = measuredPpO2;
        } else if (ccrSetpoint != null) {
          // CCR: ppO2 equals the setpoint (constant or variable by depth phase).
          // Only apply the depth-phased low setpoint when a high setpoint is the
          // working value; an only-low-setpoint dive uses it as a constant.
          loopPpO2 = _o2ToxicityCalculator.calculatePpO2CurveCCR(
            depths,
            setpointHigh: ccrSetpoint,
            setpointLow: setpointHigh != null ? setpointLow : null,
            lowSetpointMaxDepth: lowSetpointMaxDepth,
          );
        } else {
          loopPpO2 = List<double>.filled(depths.length, 0.0);
        }
        // Only a bailout (a segment with no setpoint) changes the curve.
        ppO2Curve = gasSegments == null || !hasOpenCircuitBailout(gasSegments)
            ? loopPpO2
            : _withOpenCircuitPpO2(
                depths: depths,
                timestamps: timestamps,
                gasSegments: gasSegments,
                loopPpO2Curve: loopPpO2,
              );
      case DiveMode.scr:
        if (measuredPpO2 != null) {
          // SCR: measured loop ppO2 from O2 cells / setpoint
          ppO2Curve = measuredPpO2;
        } else if (scrInjectionRate != null && scrSupplyO2Percent != null) {
          // SCR: ppO2 varies with depth based on steady-state loop FO2
          ppO2Curve = _o2ToxicityCalculator.calculatePpO2CurveSCR(
            depths,
            injectionRateLpm: scrInjectionRate,
            supplyO2Percent: scrSupplyO2Percent,
            vo2: scrVo2,
          );
        } else {
          // No loop ppO2 data and no SCR parameters: cannot know the loop ppO2.
          // Leave it unknown (zero) rather than use the wrong OC depth x FO2.
          ppO2Curve = List<double>.filled(depths.length, 0.0);
        }
      case DiveMode.oc:
        // OC: ppO2 = ambient pressure × FO2
        ppO2Curve =
            ocGasMetrics?.ppO2Curve ??
            _o2ToxicityCalculator.calculatePpO2Curve(depths, o2Fraction);
      case DiveMode.gauge:
        // Unreachable: gauge returns early above. Present only so the switch
        // stays exhaustive over DiveMode.
        ppO2Curve = List<double>.filled(depths.length, 0.0);
    }

    // Calculate O2 exposure using the ppO2 curve
    // For CCR/SCR, we need to calculate based on actual ppO2 values
    final O2Exposure rawO2Exposure;
    if (diveMode == DiveMode.oc) {
      rawO2Exposure =
          ocGasMetrics?.o2Exposure ??
          _o2ToxicityCalculator.calculateDiveExposure(
            depths: depths,
            timestamps: timestamps,
            o2Fraction: o2Fraction,
            startCns: startCns,
          );
    } else {
      // For CCR/SCR, calculate O2 exposure from ppO2 curve
      rawO2Exposure = _calculateO2ExposureFromPpO2Curve(
        ppO2Curve: ppO2Curve,
        timestamps: timestamps,
        depths: depths,
        startCns: startCns,
      );
    }

    // Apply cumulative OTU from earlier same-day dives
    final o2Exposure = startOtu > 0
        ? rawO2Exposure.copyWith(otuStart: startOtu)
        : rawO2Exposure;

    // Calculate basic stats
    double maxDepth = 0;
    int maxDepthTimestamp = 0;

    for (int i = 0; i < depths.length; i++) {
      if (depths[i] > maxDepth) {
        maxDepth = depths[i];
        maxDepthTimestamp = timestamps[i];
      }
    }

    final meanDepthCurve = _calculateMeanDepthCurve(depths, timestamps);
    final averageDepth = meanDepthCurve.last;
    final durationSeconds = timestamps.isNotEmpty
        ? timestamps.last - timestamps.first
        : 0;

    // Auto-detect events
    final events = _detectEvents(
      diveId: diveId,
      depths: depths,
      timestamps: timestamps,
      ascentRates: ascentRates,
      ascentRateViolations: ascentRateViolations,
      ndlCurve: ndlCurve,
      ppO2Curve: ppO2Curve,
      maxDepth: maxDepth,
      maxDepthTimestamp: maxDepthTimestamp,
    );

    // Calculate SAC if pressure data available. Not on a rebreather, whose
    // cylinders do not drain with the diver's breathing (issue #3673), as
    // Dive.sac and DerivedMetricsService hold.
    List<double>? sacCurve;
    List<double>? smoothedSacCurve;
    List<SacSegment>? sacSegments;

    // The cylinders' logged drops laid over the dive (issue #5308), when the
    // caller has them: the curve and its segments then add up to the dive's
    // own gas and rate with no rescaling. Else the measured track.
    final consumption =
        consumptionPressures != null &&
            consumptionPressures.length == depths.length
        ? consumptionPressures
        : pressures;
    if (!isRebreather &&
        consumption != null &&
        consumption.length == depths.length) {
      sacCurve = _calculateSacCurve(depths, timestamps, consumption);

      if (sacCurve != null) {
        final depthSeries = PiecewiseLinearSeries(
          times: timestamps,
          values: depths,
        );
        final pressureSeries = PiecewiseLinearSeries(
          times: timestamps,
          values: consumption,
        );

        // Calculate 5-minute segment SAC values first (needed for fallback)
        sacSegments = _calculateSacSegments(
          depthSeries: depthSeries,
          pressureSeries: pressureSeries,
          intervalSeconds: 300, // 5 minutes
        );

        // Calculate smoothed SAC curve using rolling window on raw pressure data
        // This is more accurate than smoothing the noisy point-by-point SAC values
        // Use 60-second window for better accuracy with sparse pressure data
        smoothedSacCurve = _calculateRollingWindowSac(
          depthSeries: depthSeries,
          pressureSeries: pressureSeries,
          windowSeconds: 60, // 60-second rolling window
        );

        // Check if rolling window produced mostly zeros (sparse/noisy data)
        // If so, fall back to interpolating from segment data
        final validShare = TimeWeightedMean();
        for (var i = 0; i < smoothedSacCurve.length; i++) {
          validShare.add(timestamps[i], smoothedSacCurve[i] > 0 ? 1 : 0);
        }
        if (smoothedSacCurve.isNotEmpty &&
            validShare.value! < 0.3 &&
            sacSegments.isNotEmpty) {
          // Valid for less than 30% of the dive - interpolate from segments
          smoothedSacCurve = _interpolateSacFromSegments(
            timestamps: timestamps,
            segments: sacSegments,
          );
        }
      }
    }

    // Per-sample breathed fractions for the gas display curves. OC: the
    // recorded tank/switch schedule. CCR: the loop itself (issue #579), the
    // same model the engine loads tissues with: inspired inert = ambient -
    // loop ppO2, split by the diluent's He:N2 ratio. The loop ppO2 is the
    // displayed ppO2 curve so the ppN2/density overlays agree with it. With
    // no setpoint segments the loop cannot be modeled and the legacy
    // first-tank fractions stand.
    final ccrLoopFractions = isRebreather && gasSegments != null
        ? _calculateCcrLoopFractions(
            depths: depths,
            timestamps: timestamps,
            gasSegments: gasSegments,
            loopPpO2Curve: ppO2Curve,
          )
        : null;
    final pointO2Fractions =
        ocGasMetrics?.o2Fractions ?? ccrLoopFractions?.o2Fractions;
    final pointN2Fractions =
        ocGasMetrics?.n2Fractions ?? ccrLoopFractions?.n2Fractions;
    final pointHeFractions =
        ocGasMetrics?.heFractions ?? ccrLoopFractions?.heFractions;
    // MOD is a property of the gas, not of depth, and the chart draws it as a
    // flat reference that moves only on a gas switch. On a CCR that gas is the
    // diluent (the mix the diver can flush to or bail out on), not the
    // depth-varying effective loop fraction.
    final modO2Fractions =
        ocGasMetrics?.o2Fractions ??
        ccrLoopFractions?.diluentO2Fractions ??
        List.filled(depths.length, o2Fraction);

    // Calculate additional gas/deco curves
    final ppN2Curve = tissueLoadingWithheld
        ? null
        : pointN2Fractions != null
        ? _calculatePpCurve(depths, pointN2Fractions)
        : _calculatePpCurve(depths, List.filled(depths.length, n2Fraction));
    final ppHeCurve = tissueLoadingWithheld
        ? null
        : pointHeFractions != null
        ? (pointHeFractions.any((f) => f > 0.001)
              ? _calculatePpCurve(depths, pointHeFractions)
              : null)
        : heFraction > 0
        ? _calculatePpCurve(depths, List.filled(depths.length, heFraction))
        : null;
    final modCurve = _calculateModCurve(modO2Fractions);
    final densityCurve = tissueLoadingWithheld
        ? null
        : _calculateDensityCurve(
            depths: depths,
            o2Fractions:
                pointO2Fractions ?? List.filled(depths.length, o2Fraction),
            n2Fractions:
                pointN2Fractions ?? List.filled(depths.length, n2Fraction),
            heFractions:
                pointHeFractions ?? List.filled(depths.length, heFraction),
          );
    final gfCurve = _calculateGfCurve(decoStatuses);
    final surfaceGfCurve = _calculateSurfaceGfCurve(decoStatuses);
    final ttsCurve = decoStatuses.map((s) => s.ttsSeconds).toList();
    // Same pressure track as the SAC curve, blanked by this analysis's own
    // ceiling so GTR and the deco band never disagree about deco being in
    // force.
    final gtrCurve = pressures != null && pressures.length == depths.length
        ? calculateGtrCurve(
            depths: depths,
            timestamps: timestamps,
            pressures: pressures,
            reserveBar: gtrReserveBar,
            ceilings: tissueLoadingWithheld ? null : ceilingCurve,
            environment: _environment,
          )
        : null;
    final cnsCurve =
        ocGasMetrics?.cnsCurve ??
        _calculateCnsCurve(
          ppO2Curve: ppO2Curve,
          timestamps: timestamps,
          startCns: startCns,
        );
    final otuCurve =
        ocGasMetrics?.otuCurve ??
        _calculateOtuCurve(ppO2Curve: ppO2Curve, timestamps: timestamps);
    final esotCurve =
        ocGasMetrics?.esotCurve ??
        _calculateEsotCurve(ppO2Curve: ppO2Curve, timestamps: timestamps);
    // A loop with no ppO2 data at all (no cells, no setpoint) reads zero on
    // every sample: its oxygen is unknown, as on a gauge dive.
    final esotGas = isRebreather && ppO2Curve.every((p) => p == 0)
        ? EsotGas.unknown
        : isRebreather
        ? EsotGas.rebreather
        : (ocGasMetrics?.o2Fractions ?? [o2Fraction]).any(
            (fraction) => fraction > airO2Fraction + 1e-6,
          )
        ? EsotGas.enriched
        : EsotGas.air;

    // Read-only technique feedback (#2939): its own engines, after every
    // curve above is final, so no deco value can move.
    final plan = ascentGasPlan;
    final gasSwitchEfficiency = useOcGasSegments && plan is OptimalOcAscentGas
        ? GasSwitchEfficiencyAnalyzer(
            newEngine: _buhlmannAlgorithm.withSameConfig,
            gases: plan.gases,
            maxPpO2: plan.maxPpO2,
            startCompartments: startCompartments,
          ).analyze(
            depths: depths,
            timestamps: timestamps,
            gasSegments: gasSegments,
            ceilingCurve: ceilingCurve,
            ttsCurve: ttsCurve,
          )
        : null;

    // Read-only like the above (#4530): where the tissues counterdiffuse,
    // and the switches that break the rule of fifths.
    final counterdiffusion = _counterdiffusionOf(
      decoStatuses: decoStatuses,
      timestamps: timestamps,
      gasSegments: gasSegments,
    );

    return ProfileAnalysis(
      ascentRates: ascentRates,
      ascentRateStats: ascentRateStats,
      ascentRateViolations: ascentRateViolations,
      events: events,
      ceilingCurve: ceilingCurve,
      decoStopCurve: decoStopCurve,
      ndlCurve: ndlCurve,
      sampleTimestamps: timestamps,
      decoStatuses: decoStatuses,
      o2Exposure: o2Exposure.copyWith(esot: esotCurve.lastOrNull ?? 0),
      ppO2Curve: ppO2Curve,
      sacCurve: sacCurve,
      smoothedSacCurve: smoothedSacCurve,
      sacSegments: sacSegments,
      ppN2Curve: ppN2Curve,
      ppHeCurve: ppHeCurve,
      modCurve: modCurve,
      densityCurve: densityCurve,
      gfCurve: gfCurve,
      surfaceGfCurve: surfaceGfCurve,
      meanDepthCurve: meanDepthCurve,
      ttsCurve: ttsCurve,
      gtrCurve: gtrCurve,
      cnsCurve: cnsCurve,
      otuCurve: otuCurve,
      esotCurve: esotCurve,
      esotGas: esotGas,
      maxDepth: maxDepth,
      averageDepth: averageDepth,
      maxDepthTimestamp: maxDepthTimestamp,
      durationSeconds: durationSeconds,
      gfSource: _gfSource,
      environment: _environment,
      tissueLoadingWithheld: tissueLoadingWithheld,
      gasSwitchEfficiency: gasSwitchEfficiency,
      counterdiffusion: counterdiffusion,
      decoZoneCurve: decoZoneCurve,
      decoZoneEntry: decoZoneCurve.isEmpty
          ? null
          : decoZoneEntryOf([
              for (var i = 0; i < decoZoneCurve.length; i++)
                (
                  seconds: timestamps[i],
                  depthMeters: depths[i],
                  zoneMeters: decoZoneCurve[i],
                ),
            ]),
    );
  }

  /// [CounterdiffusionAnalysis] of the replayed [decoStatuses], with the
  /// rule-of-fifths markers of [gasSegments] when there is a schedule. A
  /// bailout reads the loop's mix at the ambient pressure of the first sample
  /// at or after the switch.
  CounterdiffusionAnalysis _counterdiffusionOf({
    required List<DecoStatus> decoStatuses,
    required List<int> timestamps,
    required List<ProfileGasSegment>? gasSegments,
  }) {
    final tissue = counterdiffusionAnalysisOf(decoStatuses, timestamps);
    if (gasSegments == null || decoStatuses.length != timestamps.length) {
      return tissue;
    }
    final markers = icdSwitchMarkersOf(
      gasSegments,
      ambientPressureAt: (time) {
        for (var i = 0; i < timestamps.length; i++) {
          if (timestamps[i] >= time) return decoStatuses[i].ambientPressureBar;
        }
        return null;
      },
    );
    if (markers.isEmpty) return tissue;
    return tissue.copyWith(switchMarkers: markers, heliumPresent: true);
  }

  /// Detect significant events in the profile.
  List<ProfileEvent> _detectEvents({
    required String diveId,
    required List<double> depths,
    required List<int> timestamps,
    required List<AscentRatePoint> ascentRates,
    required List<AscentRateViolation> ascentRateViolations,
    required List<int> ndlCurve,
    required List<double> ppO2Curve,
    required double maxDepth,
    required int maxDepthTimestamp,
  }) {
    final events = <ProfileEvent>[];
    final now = DateTime.now();

    // Find max depth
    events.add(
      ProfileEvent.maxDepth(
        id: _uuid.v4(),
        diveId: diveId,
        timestamp: maxDepthTimestamp,
        depth: maxDepth,
        createdAt: now,
      ),
    );

    // Find ascent start (last significant depth decrease starting)
    for (int i = depths.length - 1; i > 0; i--) {
      if (depths[i - 1] > depths[i] + 1.0) {
        // Find where this ascent started
        int ascentStart = i;
        for (int j = i - 1; j >= 0; j--) {
          if (depths[j] <= depths[j + 1]) {
            ascentStart = j + 1;
            break;
          }
        }
        events.add(
          ProfileEvent.ascentStart(
            id: _uuid.v4(),
            diveId: diveId,
            timestamp: timestamps[ascentStart],
            depth: depths[ascentStart],
            createdAt: now,
          ),
        );
        break;
      }
    }

    // Detect safety stops (3-6m depth for 2+ minutes)
    // Use lastIndexOf so that mid-dive excursions through shallow depths are
    // treated as bottom-phase activity and not counted as safety stops.
    final maxDepthIndex = depths.lastIndexOf(maxDepth);
    if (maxDepthIndex >= 0) {
      _detectSafetyStops(
        diveId,
        depths,
        timestamps,
        maxDepthIndex,
        events,
        now,
      );
    }

    // Add ascent rate violation events
    for (final violation in ascentRateViolations) {
      events.add(
        ProfileEvent.ascentRateWarning(
          id: _uuid.v4(),
          diveId: diveId,
          timestamp: violation.startTimestamp,
          depth: violation.depthAtMaxRate,
          rate: violation.maxRate,
          createdAt: now,
          isCritical: violation.isCritical,
        ),
      );
    }

    // Detect ppO2 warnings
    for (int i = 0; i < ppO2Curve.length; i++) {
      if (ppO2Curve[i] > 1.6) {
        events.add(
          ProfileEvent(
            id: _uuid.v4(),
            diveId: diveId,
            timestamp: timestamps[i],
            eventType: ProfileEventType.ppO2High,
            severity: EventSeverity.alert,
            depth: depths[i],
            value: ppO2Curve[i],
            source: EventSource.computed,
            createdAt: now,
          ),
        );
        // Skip ahead to avoid duplicate events
        while (i < ppO2Curve.length - 1 && ppO2Curve[i + 1] > 1.6) {
          i++;
        }
      } else if (ppO2Curve[i] > 1.4) {
        events.add(
          ProfileEvent(
            id: _uuid.v4(),
            diveId: diveId,
            timestamp: timestamps[i],
            eventType: ProfileEventType.ppO2High,
            severity: EventSeverity.warning,
            depth: depths[i],
            value: ppO2Curve[i],
            source: EventSource.computed,
            createdAt: now,
          ),
        );
        while (i < ppO2Curve.length - 1 && ppO2Curve[i + 1] > 1.4) {
          i++;
        }
      }
    }

    // Sort events by timestamp
    events.sort((a, b) => a.timestamp.compareTo(b.timestamp));

    return events;
  }

  /// Detect safety stops in the profile.
  ///
  /// Three-layer detection:
  /// 1. Max depth gate: skip dives shallower than 10m
  /// 2. Ascent-phase scan with hysteresis: only samples after the max depth
  ///    point are considered; a stop opens when depth enters the 3-6m band
  ///    and closes only on a clear departure (shallower than 1.5m or deeper
  ///    than 8m), so small drifts across the band edges do not split it
  /// 3. Consolidation: merge stops separated by gaps <= 120s
  void _detectSafetyStops(
    String diveId,
    List<double> depths,
    List<int> timestamps,
    int maxDepthIndex,
    List<ProfileEvent> events,
    DateTime now,
  ) {
    const minDiveDepth = 10.0;
    const minStopDepth = 3.0;
    const maxStopDepth = 6.0;
    // Once a stop has opened, brief drifts just outside the 3-6 m band
    // (buoyancy wobble, small level changes) must not end it. The stop closes
    // only on a *clear* departure: surfacing (shallower than
    // [safetyStopExitShallow]) or descending back down (deeper than
    // [safetyStopExitDeep]). Without this hysteresis a long, gently varying
    // shallow phase gets chopped into many spurious start/end pairs as the
    // depth repeatedly crosses 3 m or 6 m.
    const minStopDuration = 120; // 2 minutes
    const maxConsolidationGap = 120; // seconds -- bridge brief clear departures

    // Layer 1: Skip shallow dives
    if (depths[maxDepthIndex] < minDiveDepth) return;

    // Collect raw stop segments: (startIndex, startTimestamp, endIndex, endTimestamp)
    final rawStops =
        <
          ({int startIndex, int startTimestamp, int endIndex, int endTimestamp})
        >[];

    void addRawStop(int startIndex, int startTimestamp, int endIndex) {
      final duration = timestamps[endIndex] - startTimestamp;
      if (duration >= minStopDuration) {
        rawStops.add((
          startIndex: startIndex,
          startTimestamp: startTimestamp,
          endIndex: endIndex,
          endTimestamp: timestamps[endIndex],
        ));
      }
    }

    int? stopStartIndex;
    int? stopStartTimestamp;

    // Layer 2: Only scan ascent phase (after max depth point)
    for (int i = maxDepthIndex + 1; i < depths.length; i++) {
      final depth = depths[i];

      if (stopStartIndex == null) {
        // Open a stop when the diver settles into the safety-stop band.
        if (depth >= minStopDepth && depth <= maxStopDepth) {
          stopStartIndex = i;
          stopStartTimestamp = timestamps[i];
        }
      } else if (depth < safetyStopExitShallow || depth > safetyStopExitDeep) {
        // Clear departure: close at the previous sample (which may sit
        // between the band edge and the hysteresis threshold, e.g. 7m).
        addRawStop(stopStartIndex, stopStartTimestamp!, i - 1);
        stopStartIndex = null;
        stopStartTimestamp = null;
      }
    }

    // Handle stop that extends to end of profile
    if (stopStartIndex != null) {
      addRawStop(stopStartIndex, stopStartTimestamp!, depths.length - 1);
    }

    if (rawStops.isEmpty) return;

    // Layer 3: Consolidate stops separated by short gaps
    final merged =
        <
          ({int startIndex, int startTimestamp, int endIndex, int endTimestamp})
        >[rawStops.first];

    for (int i = 1; i < rawStops.length; i++) {
      final prev = merged.last;
      final curr = rawStops[i];
      final gap = curr.startTimestamp - prev.endTimestamp;

      if (gap <= maxConsolidationGap) {
        // Merge: replace last with extended range
        merged[merged.length - 1] = (
          startIndex: prev.startIndex,
          startTimestamp: prev.startTimestamp,
          endIndex: curr.endIndex,
          endTimestamp: curr.endTimestamp,
        );
      } else {
        merged.add(curr);
      }
    }

    // Emit events from merged stops
    for (final stop in merged) {
      events.add(
        ProfileEvent.safetyStop(
          id: _uuid.v4(),
          diveId: diveId,
          timestamp: stop.startTimestamp,
          depth: depths[stop.startIndex],
          createdAt: now,
          isStart: true,
        ),
      );
      events.add(
        ProfileEvent.safetyStop(
          id: _uuid.v4(),
          diveId: diveId,
          timestamp: stop.endTimestamp,
          depth: depths[stop.endIndex],
          createdAt: now,
          isStart: false,
        ),
      );
    }
  }

  /// Calculate SAC curve from pressure data.
  List<double>? _calculateSacCurve(
    List<double> depths,
    List<int> timestamps,
    List<double> pressures,
  ) {
    if (pressures.length < 2) return null;

    final sacCurve = <double>[0.0]; // First point has no SAC

    for (int i = 1; i < depths.length; i++) {
      final duration = timestamps[i] - timestamps[i - 1];
      if (duration <= 0) {
        sacCurve.add(0.0);
        continue;
      }

      final pressureDrop = pressures[i - 1] - pressures[i];
      if (pressureDrop <= 0) {
        sacCurve.add(0.0);
        continue;
      }

      // Average depth for segment
      final avgDepth = (depths[i - 1] + depths[i]) / 2.0;
      final ambientPressure = _environment.pressureAtDepth(avgDepth);

      // Gas consumed in bar/min
      final consumptionRate = pressureDrop / (duration / 60.0);

      // Surface consumption rate (SAC)
      final sac = consumptionRate / ambientPressure;

      sacCurve.add(sac);
    }

    return sacCurve;
  }

  /// Calculate SAC using a rolling window on raw pressure data.
  ///
  /// This calculates SAC for each point by looking at the total pressure drop
  /// over a time window centered on that point. This is more accurate than
  /// smoothing noisy point-by-point SAC values because it uses the actual
  /// pressure delta over a meaningful time period (like segments do).
  ///
  /// [windowSeconds] is the time window in seconds (default 60). Depth and
  /// pressure are read at the window's edges, which stop at the ends of the
  /// dive, so sparse samples fill the same window as dense ones.
  List<double> _calculateRollingWindowSac({
    required PiecewiseLinearSeries depthSeries,
    required PiecewiseLinearSeries pressureSeries,
    int windowSeconds = 60,
  }) {
    final timestamps = depthSeries.times;

    // Need at least 2 points to calculate any SAC
    if (timestamps.length < 2) {
      return [];
    }

    final result = <double>[];
    final halfWindow = windowSeconds ~/ 2;

    // Minimum time span required for valid SAC calculation (5 seconds)
    const minDuration = 5;

    var startIdx = 0;
    var endIdx = 0;

    for (int i = 0; i < timestamps.length; i++) {
      final centerTime = timestamps[i];

      final windowStart = math.max(centerTime - halfWindow, timestamps.first);
      final windowEnd = math.min(centerTime + halfWindow, timestamps.last);
      startIdx = depthSeries.advanceTo(windowStart, startIdx);
      endIdx = depthSeries.advanceTo(windowEnd, endIdx);

      // Calculate SAC for this window
      final duration = windowEnd - windowStart;
      final pressureDrop =
          pressureSeries.valueAt(windowStart, startIdx) -
          pressureSeries.valueAt(windowEnd, endIdx);

      if (duration >= minDuration && pressureDrop > 0) {
        // Calculate average depth over the window
        final avgDepth = depthSeries.meanBetween(
          windowStart,
          startIdx,
          windowEnd,
          endIdx,
        );

        // Calculate SAC
        final ambientPressure = _environment.pressureAtDepth(avgDepth);
        final consumptionRate = pressureDrop / (duration / 60.0);
        final sac = consumptionRate / ambientPressure;

        result.add(sac);
      } else {
        // No valid consumption in this window
        result.add(0.0);
      }
    }

    return result;
  }

  /// Interpolate SAC values from segment data.
  ///
  /// This creates a smooth SAC curve by interpolating between segment midpoints.
  /// Used as a fallback when rolling window calculation produces sparse data.
  List<double> _interpolateSacFromSegments({
    required List<int> timestamps,
    required List<SacSegment> segments,
  }) {
    if (timestamps.isEmpty || segments.isEmpty) {
      return [];
    }

    final result = <double>[];

    // Create a list of (timestamp, sac) pairs from segment midpoints
    final sacPoints = segments
        .map((s) => (timestamp: s.midTimestamp, sac: s.sacRate))
        .toList();

    for (final timestamp in timestamps) {
      // Find the two segments this timestamp falls between
      int beforeIdx = -1;
      int afterIdx = -1;

      for (int i = 0; i < sacPoints.length; i++) {
        if (sacPoints[i].timestamp <= timestamp) {
          beforeIdx = i;
        }
        if (sacPoints[i].timestamp >= timestamp && afterIdx == -1) {
          afterIdx = i;
        }
      }

      double sac;
      if (beforeIdx == -1 && afterIdx == -1) {
        // No segment data - use 0
        sac = 0.0;
      } else if (beforeIdx == -1) {
        // Before first segment - use first segment's value
        sac = sacPoints[afterIdx].sac;
      } else if (afterIdx == -1 || beforeIdx == afterIdx) {
        // After last segment or exactly on a segment - use that segment's value
        sac = sacPoints[beforeIdx].sac;
      } else {
        // Interpolate between two segments
        final t1 = sacPoints[beforeIdx].timestamp;
        final t2 = sacPoints[afterIdx].timestamp;
        final s1 = sacPoints[beforeIdx].sac;
        final s2 = sacPoints[afterIdx].sac;

        if (t2 == t1) {
          sac = s1;
        } else {
          final ratio = (timestamp - t1) / (t2 - t1);
          sac = s1 + (s2 - s1) * ratio;
        }
      }

      result.add(sac);
    }

    return result;
  }

  /// Calculate SAC over fixed time intervals.
  ///
  /// [intervalSeconds] is the segment duration (default 300 = 5 minutes).
  /// Depth and pressure are read at each boundary, so segments meet with no
  /// gas between them however the dive was sampled.
  List<SacSegment> _calculateSacSegments({
    required PiecewiseLinearSeries depthSeries,
    required PiecewiseLinearSeries pressureSeries,
    int intervalSeconds = 300,
  }) {
    final timestamps = depthSeries.times;
    final depths = depthSeries.values;
    final segments = <SacSegment>[];
    final endTime = timestamps.last;
    var startIdx = 0;
    var endIdx = 0;

    int segmentStart = timestamps.first;

    while (segmentStart < endTime) {
      final segmentEnd = math.min(segmentStart + intervalSeconds, endTime);
      startIdx = depthSeries.advanceTo(segmentStart, startIdx);
      endIdx = depthSeries.advanceTo(segmentEnd, endIdx);

      final segmentDuration = segmentEnd - segmentStart;

      // Only add segment if we have valid data
      if (segmentDuration > 30) {
        // At least 30 seconds
        final depthStart = depthSeries.valueAt(segmentStart, startIdx);
        final depthEnd = depthSeries.valueAt(segmentEnd, endIdx);
        var minDepth = math.min(depthStart, depthEnd);
        var maxDepth = math.max(depthStart, depthEnd);
        for (int i = startIdx + 1; i <= endIdx; i++) {
          minDepth = math.min(minDepth, depths[i]);
          maxDepth = math.max(maxDepth, depths[i]);
        }

        final avgDepth = depthSeries.meanBetween(
          segmentStart,
          startIdx,
          segmentEnd,
          endIdx,
        );
        final pressureDrop =
            pressureSeries.valueAt(segmentStart, startIdx) -
            pressureSeries.valueAt(segmentEnd, endIdx);

        // Calculate SAC for segment
        double sacRate = 0;
        if (pressureDrop > 0) {
          final ambientPressure = _environment.pressureAtDepth(avgDepth);
          final consumptionRate = pressureDrop / (segmentDuration / 60.0);
          sacRate = consumptionRate / ambientPressure;
        }

        segments.add(
          SacSegment(
            startTimestamp: segmentStart,
            endTimestamp: segmentEnd,
            avgDepth: avgDepth,
            minDepth: minDepth,
            maxDepth: maxDepth,
            sacRate: sacRate,
            gasConsumed: pressureDrop > 0 ? pressureDrop : 0,
          ),
        );
      }

      segmentStart = segmentEnd;
    }

    return segments;
  }

  /// Calculate O2 exposure (CNS and OTU) from a pre-calculated ppO2 curve.
  ///
  /// Used for CCR/SCR dives where ppO2 is known directly rather than
  /// calculated from gas fraction and depth.
  O2Exposure _calculateO2ExposureFromPpO2Curve({
    required List<double> ppO2Curve,
    required List<int> timestamps,
    required List<double> depths,
    required double startCns,
  }) {
    if (ppO2Curve.isEmpty || ppO2Curve.length != timestamps.length) {
      return O2Exposure(cnsStart: startCns, cnsEnd: startCns);
    }

    double totalCns = 0.0;
    double totalOtu = 0.0;
    int timeAboveWarning = 0;
    int timeAboveCritical = 0;

    for (int i = 1; i < ppO2Curve.length; i++) {
      final duration = timestamps[i] - timestamps[i - 1];
      if (duration <= 0) continue;

      // Use average ppO2 for segment
      final avgPpO2 = (ppO2Curve[i - 1] + ppO2Curve[i]) / 2.0;

      // Calculate CNS for this segment
      totalCns += _o2ToxicityCalculator.calculateCnsForSegment(
        avgPpO2,
        duration,
      );

      // Calculate OTU for this segment
      totalOtu += _o2ToxicityCalculator.calculateOtuForSegment(
        avgPpO2,
        duration,
      );

      // Track time above thresholds
      if (avgPpO2 > _o2ToxicityCalculator.ppO2CriticalThreshold) {
        timeAboveCritical += duration;
        timeAboveWarning += duration;
      } else if (avgPpO2 > _o2ToxicityCalculator.ppO2WarningThreshold) {
        timeAboveWarning += duration;
      }
    }

    final peak = O2ToxicityCalculator.peakPpO2(ppO2Curve, depths);

    return O2Exposure(
      cnsStart: startCns,
      cnsEnd: startCns + totalCns,
      otu: totalOtu,
      maxPpO2: peak.ppO2,
      maxPpO2Depth: peak.depth,
      timeAboveWarning: timeAboveWarning,
      timeAboveCritical: timeAboveCritical,
      warningThreshold: _o2ToxicityCalculator.ppO2WarningThreshold,
      criticalThreshold: _o2ToxicityCalculator.ppO2CriticalThreshold,
    );
  }

  ({
    List<double> o2Fractions,
    List<double> n2Fractions,
    List<double> heFractions,
    List<double> ppO2Curve,
    O2Exposure o2Exposure,
    List<double> cnsCurve,
    List<double> otuCurve,
    List<double> esotCurve,
  })
  _calculateOcGasAwareMetrics({
    required List<double> depths,
    required List<int> timestamps,
    required List<ProfileGasSegment> gasSegments,
    required double startCns,
  }) {
    final o2Fractions = <double>[];
    final n2Fractions = <double>[];
    final heFractions = <double>[];

    for (final timestamp in timestamps) {
      final gas = _activeGasSegmentAtTimestamp(timestamp, gasSegments);
      final o2Fraction = (1.0 - gas.fN2 - gas.fHe).clamp(0.0, 1.0);
      o2Fractions.add(o2Fraction);
      n2Fractions.add(gas.fN2);
      heFractions.add(gas.fHe);
    }

    final ppO2Curve = _calculatePpCurve(depths, o2Fractions);
    final cnsCurve = <double>[startCns];
    final otuCurve = <double>[0.0];
    final esotCurve = <double>[0.0];
    double cumulativeCns = startCns;
    double cumulativeOtu = 0.0;
    double cumulativeEsot = 0.0;
    int timeAboveWarning = 0;
    int timeAboveCritical = 0;
    // The curve holds one gas per sample. A switch also needs both gases at
    // the switch itself, which may fall between samples or leave a sample's
    // outgoing gas off the curve.
    final peakPpO2s = [...ppO2Curve];
    final peakDepths = [...depths];

    for (int i = 1; i < depths.length; i++) {
      final intervalStart = timestamps[i - 1];
      final intervalEnd = timestamps[i];

      if (intervalEnd <= intervalStart) {
        cnsCurve.add(cumulativeCns);
        otuCurve.add(cumulativeOtu);
        esotCurve.add(cumulativeEsot);
        continue;
      }

      final intervalBoundaries = <int>[
        intervalStart,
        ...gasSegments
            .where(
              (segment) =>
                  segment.startTimestamp > intervalStart &&
                  segment.startTimestamp < intervalEnd,
            )
            .map((segment) => segment.startTimestamp),
        intervalEnd,
      ];

      for (
        int boundaryIndex = 1;
        boundaryIndex < intervalBoundaries.length;
        boundaryIndex++
      ) {
        final subIntervalStart = intervalBoundaries[boundaryIndex - 1];
        final subIntervalEnd = intervalBoundaries[boundaryIndex];
        final duration = subIntervalEnd - subIntervalStart;
        if (duration <= 0) {
          continue;
        }

        final gas = _activeGasSegmentAtTimestamp(subIntervalStart, gasSegments);
        final o2Fraction = (1.0 - gas.fN2 - gas.fHe).clamp(0.0, 1.0);
        final startDepth = _interpolateDepth(
          startTimestamp: intervalStart,
          endTimestamp: intervalEnd,
          startDepth: depths[i - 1],
          endDepth: depths[i],
          targetTimestamp: subIntervalStart,
        );
        final endDepth = _interpolateDepth(
          startTimestamp: intervalStart,
          endTimestamp: intervalEnd,
          startDepth: depths[i - 1],
          endDepth: depths[i],
          targetTimestamp: subIntervalEnd,
        );
        final avgDepth = (startDepth + endDepth) / 2.0;
        final avgPpO2 = _environment.pressureAtDepth(avgDepth) * o2Fraction;

        // On one gas, ppO2 follows depth, so it peaks at an end of the stretch.
        peakPpO2s
          ..add(_environment.pressureAtDepth(startDepth) * o2Fraction)
          ..add(_environment.pressureAtDepth(endDepth) * o2Fraction);
        peakDepths
          ..add(startDepth)
          ..add(endDepth);

        cumulativeCns += _o2ToxicityCalculator.calculateCnsForSegment(
          avgPpO2,
          duration,
        );
        cumulativeOtu += _o2ToxicityCalculator.calculateOtuForSegment(
          avgPpO2,
          duration,
        );
        cumulativeEsot += EsotCalculator.esotForSegment(avgPpO2, duration);

        if (avgPpO2 > _o2ToxicityCalculator.ppO2CriticalThreshold) {
          timeAboveCritical += duration;
          timeAboveWarning += duration;
        } else if (avgPpO2 > _o2ToxicityCalculator.ppO2WarningThreshold) {
          timeAboveWarning += duration;
        }
      }

      cnsCurve.add(cumulativeCns);
      otuCurve.add(cumulativeOtu);
      esotCurve.add(cumulativeEsot);
    }

    final peak = O2ToxicityCalculator.peakPpO2(peakPpO2s, peakDepths);

    return (
      o2Fractions: o2Fractions,
      n2Fractions: n2Fractions,
      heFractions: heFractions,
      ppO2Curve: ppO2Curve,
      o2Exposure: O2Exposure(
        cnsStart: startCns,
        cnsEnd: cumulativeCns,
        otu: cumulativeOtu,
        maxPpO2: peak.ppO2,
        maxPpO2Depth: peak.depth,
        timeAboveWarning: timeAboveWarning,
        timeAboveCritical: timeAboveCritical,
        warningThreshold: _o2ToxicityCalculator.ppO2WarningThreshold,
        criticalThreshold: _o2ToxicityCalculator.ppO2CriticalThreshold,
      ),
      cnsCurve: cnsCurve,
      otuCurve: otuCurve,
      esotCurve: esotCurve,
    );
  }

  /// Effective breathed fractions on a CCR loop at each sample, plus the
  /// diluent O2 fraction for the MOD line.
  ///
  /// Mirrors the engine's `ClosedCircuit.inspiredAt` without the water-vapor
  /// term, so the curves stay on the same ambient-pressure basis as the OC
  /// partial pressures and the displayed loop ppO2. The loop ppO2 clamps to
  /// ambient (the loop cannot exceed it near the surface) and a sample with no
  /// loop ppO2 information falls back to breathing the diluent open-circuit
  /// rather than reporting a hypoxic loop.
  /// A bailout segment (no setpoint) is breathed open circuit on its own
  /// fractions.
  ({
    List<double> o2Fractions,
    List<double> n2Fractions,
    List<double> heFractions,
    List<double> diluentO2Fractions,
  })
  _calculateCcrLoopFractions({
    required List<double> depths,
    required List<int> timestamps,
    required List<ProfileGasSegment> gasSegments,
    required List<double> loopPpO2Curve,
  }) {
    final o2Fractions = <double>[];
    final n2Fractions = <double>[];
    final heFractions = <double>[];
    final diluentO2Fractions = <double>[];

    for (int i = 0; i < depths.length; i++) {
      final diluent = _activeGasSegmentAtTimestamp(timestamps[i], gasSegments);
      // Inert fractions summing past 1 (import noise) are scaled back to 1
      // together so the recorded He:N2 ratio survives; the diluent then has
      // no O2 left and its MOD reads as unavailable.
      final rawFN2 = math.max(diluent.fN2, 0.0);
      final rawFHe = math.max(diluent.fHe, 0.0);
      final rawInert = rawFN2 + rawFHe;
      final overFull = rawInert > 1.0;
      final diluentFN2 = overFull ? rawFN2 / rawInert : rawFN2;
      final diluentFHe = overFull ? rawFHe / rawInert : rawFHe;
      final diluentInert = overFull ? 1.0 : rawInert;
      diluentO2Fractions.add(1.0 - diluentInert);

      // Bailed out: the diver breathes this cylinder open circuit, not the
      // loop (issue #577).
      if (diluent.setpoint == null) {
        o2Fractions.add(1.0 - diluentInert);
        n2Fractions.add(diluentFN2);
        heFractions.add(diluentFHe);
        continue;
      }

      final ambientPressure = _environment.pressureAtDepth(depths[i]);
      final loopPpO2 = i < loopPpO2Curve.length ? loopPpO2Curve[i] : 0.0;
      if (loopPpO2 <= 0 || diluentInert <= 0) {
        o2Fractions.add(1.0 - diluentInert);
        n2Fractions.add(diluentFN2);
        heFractions.add(diluentFHe);
        continue;
      }

      final pO2 = math.min(loopPpO2, ambientPressure);
      final inertFraction = (ambientPressure - pO2) / ambientPressure;
      final n2Share = diluentFN2 / diluentInert;
      o2Fractions.add(pO2 / ambientPressure);
      n2Fractions.add(inertFraction * n2Share);
      heFractions.add(inertFraction * (1.0 - n2Share));
    }

    return (
      o2Fractions: o2Fractions,
      n2Fractions: n2Fractions,
      heFractions: heFractions,
      diluentO2Fractions: diluentO2Fractions,
    );
  }

  /// The loop ppO2 on samples breathed on the loop, and ambient x FO2 on
  /// samples breathed open circuit after a bailout (issue #577): the O2 cells
  /// keep reading a loop the diver is no longer breathing.
  List<double> _withOpenCircuitPpO2({
    required List<double> depths,
    required List<int> timestamps,
    required List<ProfileGasSegment> gasSegments,
    required List<double> loopPpO2Curve,
  }) {
    return List<double>.generate(depths.length, (i) {
      final gas = _activeGasSegmentAtTimestamp(timestamps[i], gasSegments);
      if (gas.setpoint != null) return loopPpO2Curve[i];
      final fO2 = (1.0 - gas.fN2 - gas.fHe).clamp(0.0, 1.0);
      return _environment.pressureAtDepth(depths[i]) * fO2;
    });
  }

  /// Calculate partial pressure curve from per-point gas fractions.
  List<double> _calculatePpCurve(List<double> depths, List<double> fractions) {
    return List<double>.generate(
      depths.length,
      (i) => _environment.pressureAtDepth(depths[i]) * fractions[i],
    );
  }

  /// Calculate MOD (Maximum Operating Depth) curve.
  ///
  /// The depth in this dive's water where the gas reaches 1.4 bar, the
  /// standard recreational MOD limit.
  List<double> _calculateModCurve(List<double> o2Fractions) {
    return o2Fractions.map((o2Fraction) {
      return maxOperatingDepthMeters(
        o2Fraction,
        maxPpO2: 1.4,
        environment: _environment,
      );
    }).toList();
  }

  /// Calculate gas density curve (g/L).
  ///
  /// Density at depth is critical for work of breathing.
  /// High density (>5.7 g/L) increases CO2 retention risk.
  /// Formula: density = ambient_pressure × sum(fraction × molecular_weight) / 24.04
  ///
  /// Molecular weights (g/mol): O2=32, N2=28, He=4
  /// At STP, 1 mole of gas = 24.04 L
  List<double> _calculateDensityCurve({
    required List<double> depths,
    required List<double> o2Fractions,
    required List<double> n2Fractions,
    required List<double> heFractions,
  }) {
    return List<double>.generate(depths.length, (i) {
      return gasDensityGPerL(
        fO2: o2Fractions[i],
        fHe: heFractions[i],
        ambientPressureBar: _environment.pressureAtDepth(depths[i]),
      );
    });
  }

  ProfileGasSegment _activeGasSegmentAtTimestamp(
    int timestamp,
    List<ProfileGasSegment> gasSegments,
  ) {
    var active = gasSegments.first;
    for (final segment in gasSegments) {
      if (segment.startTimestamp <= timestamp) {
        active = segment;
      } else {
        break;
      }
    }
    return active;
  }

  double _interpolateDepth({
    required int startTimestamp,
    required int endTimestamp,
    required double startDepth,
    required double endDepth,
    required int targetTimestamp,
  }) {
    if (endTimestamp == startTimestamp) {
      return endDepth;
    }

    final progress =
        (targetTimestamp - startTimestamp) / (endTimestamp - startTimestamp);
    return startDepth + ((endDepth - startDepth) * progress);
  }

  /// Calculate GF99 curve at current depth.
  ///
  /// Uses DecoStatus.gf99 which correctly finds the maximum gradient factor
  /// across all 16 compartments at the current ambient pressure.
  List<double> _calculateGfCurve(List<DecoStatus> decoStatuses) {
    return decoStatuses.map((status) => status.gf99.clamp(0.0, 200.0)).toList();
  }

  /// Calculate Surface GF curve (what GF would be if surfaced now).
  ///
  /// Uses DecoStatus.surfGf which correctly finds the maximum surface
  /// gradient factor across all 16 compartments.
  /// Values >100% indicate deco obligation. No upper clamp: DecoStatus.surfGf
  /// is itself unbounded above (only clamped at 0, where negative values mean
  /// undersaturation and are not meaningful to display) and every other
  /// consumer of that same raw value -- the compact status card, the deco
  /// info panel, the safety review warning -- already shows it unclamped, so
  /// clamping only this curve made a dive with a genuinely extreme SrfGF read
  /// differently on the chart than everywhere else it appears.
  List<double> _calculateSurfaceGfCurve(List<DecoStatus> decoStatuses) {
    return decoStatuses.map((status) => status.surfGf).toList();
  }

  /// Calculate mean depth curve (running average from start).
  ///
  /// Shows the time-weighted average depth from dive start to each point.
  /// Useful for gas consumption calculations.
  List<double> _calculateMeanDepthCurve(
    List<double> depths,
    List<int> timestamps,
  ) {
    final meanDepths = <double>[];
    final runningMean = TimeWeightedMean();

    for (int i = 0; i < depths.length; i++) {
      runningMean.add(timestamps[i], depths[i]);
      meanDepths.add(runningMean.value!);
    }

    return meanDepths;
  }

  /// Calculate cumulative CNS% curve from ppO2 data.
  ///
  /// Returns a list where each value is the total CNS% accumulated
  /// from dive start (including residual from prior dives) to that point.
  List<double> _calculateCnsCurve({
    required List<double> ppO2Curve,
    required List<int> timestamps,
    required double startCns,
  }) {
    if (ppO2Curve.isEmpty || ppO2Curve.length != timestamps.length) {
      return [];
    }

    final cnsCurve = <double>[startCns];
    double cumulativeCns = startCns;

    for (int i = 1; i < ppO2Curve.length; i++) {
      final duration = timestamps[i] - timestamps[i - 1];
      if (duration <= 0) {
        cnsCurve.add(cumulativeCns);
        continue;
      }

      final avgPpO2 = (ppO2Curve[i - 1] + ppO2Curve[i]) / 2.0;
      cumulativeCns += _o2ToxicityCalculator.calculateCnsForSegment(
        avgPpO2,
        duration,
      );
      cnsCurve.add(cumulativeCns);
    }

    return cnsCurve;
  }

  /// Calculate cumulative OTU curve from ppO2 data.
  ///
  /// Returns a list where each value is the total OTU accumulated
  /// from dive start to that point.
  List<double> _calculateOtuCurve({
    required List<double> ppO2Curve,
    required List<int> timestamps,
  }) {
    if (ppO2Curve.isEmpty || ppO2Curve.length != timestamps.length) {
      return [];
    }

    final otuCurve = <double>[0.0];
    double cumulativeOtu = 0.0;

    for (int i = 1; i < ppO2Curve.length; i++) {
      final duration = timestamps[i] - timestamps[i - 1];
      if (duration <= 0) {
        otuCurve.add(cumulativeOtu);
        continue;
      }

      final avgPpO2 = (ppO2Curve[i - 1] + ppO2Curve[i]) / 2.0;
      cumulativeOtu += _o2ToxicityCalculator.calculateOtuForSegment(
        avgPpO2,
        duration,
      );
      otuCurve.add(cumulativeOtu);
    }

    return otuCurve;
  }

  /// Calculate the cumulative ESOT curve (DMAC 35) from ppO2 data, one value
  /// per sample, the way [_calculateOtuCurve] builds OTU. [analyze] returns
  /// before this for an empty or mismatched profile, and every dive mode
  /// builds [ppO2Curve] one value per sample, so the two always line up.
  List<double> _calculateEsotCurve({
    required List<double> ppO2Curve,
    required List<int> timestamps,
  }) {
    final esotCurve = <double>[0.0];
    double cumulativeEsot = 0.0;

    for (int i = 1; i < ppO2Curve.length; i++) {
      final duration = timestamps[i] - timestamps[i - 1];
      if (duration > 0) {
        final avgPpO2 = (ppO2Curve[i - 1] + ppO2Curve[i]) / 2.0;
        cumulativeEsot += EsotCalculator.esotForSegment(avgPpO2, duration);
      }
      esotCurve.add(cumulativeEsot);
    }

    return esotCurve;
  }

  /// Get analysis at a specific timestamp.
  ///
  /// Returns null if timestamp not found in profile.
  ({
    AscentRatePoint? ascentRate,
    double? ceiling,
    int? ndl,
    double? ppO2,
    DecoStatus? decoStatus,
  })?
  getAnalysisAt(ProfileAnalysis analysis, int timestamp) {
    // Find index of timestamp
    int? index;
    for (int i = 0; i < analysis.ascentRates.length; i++) {
      if (analysis.ascentRates[i].timestamp == timestamp) {
        index = i;
        break;
      }
    }

    if (index == null) return null;

    return (
      ascentRate: analysis.ascentRates[index],
      ceiling: analysis.ceilingCurve[index],
      ndl: analysis.ndlCurve[index],
      ppO2: analysis.ppO2Curve[index],
      decoStatus: index < analysis.decoStatuses.length
          ? analysis.decoStatuses[index]
          : null,
    );
  }
}
