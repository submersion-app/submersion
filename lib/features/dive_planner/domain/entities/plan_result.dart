import 'package:equatable/equatable.dart';

import 'package:submersion/features/planner/domain/entities/plan_annotation.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/core/deco/entities/esot_dose.dart';
import 'package:submersion/core/deco/entities/esot_run.dart';
import 'package:submersion/core/deco/entities/tissue_compartment.dart';
import 'package:submersion/core/deco/schedule_policy.dart' show AirBreakPolicy;
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/equipment/domain/entities/gear_provenance.dart';
import 'package:submersion/features/planner/domain/entities/mission/dpv_mission.dart';
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    show PlanMode, TurnPressureRule;

/// Types of warnings that can occur during dive planning.
enum PlanWarningType {
  /// ppO₂ exceeds safe working limit (typically 1.4 bar)
  ppO2High,

  /// ppO₂ exceeds deco limit (typically 1.6 bar)
  ppO2Critical,

  /// NDL exceeded, dive has deco obligation
  ndlExceeded,

  /// Tank pressure running low
  gasLow,

  /// Tank will be empty before end of segment
  gasOut,

  /// CNS% approaching warning threshold
  cnsWarning,

  /// CNS% exceeds safe limit
  cnsCritical,

  /// OTU accumulation high
  otuWarning,

  /// Ascent rate exceeds safe limit
  ascentRateHigh,

  /// Equivalent Narcotic Depth too high
  endHigh,

  /// Minimum gas reserve not maintained
  minGasViolation,

  /// Gas switch attempted above MOD
  modViolation,
}

/// Severity levels for plan warnings.
enum PlanWarningSeverity {
  /// Informational - no action required
  info,

  /// Warning - plan should be reviewed
  warning,

  /// Alert - plan has safety issues that should be addressed
  alert,

  /// Critical - plan has serious safety problems
  critical,
}

/// A warning or issue detected in the dive plan.
class PlanWarning extends Equatable {
  /// Type of warning.
  final PlanWarningType type;

  /// Severity level.
  final PlanWarningSeverity severity;

  /// Human-readable warning message.
  final String message;

  /// Runtime (seconds from dive start) when warning occurs, if applicable.
  final int? atRuntime;

  /// Depth at which warning occurs, if applicable.
  final double? atDepth;

  /// Segment ID where warning occurs, if applicable.
  final String? segmentId;

  /// The problematic value (e.g., ppO₂ value, CNS%).
  final double? value;

  /// The threshold that was exceeded.
  final double? threshold;

  const PlanWarning({
    required this.type,
    required this.severity,
    required this.message,
    this.atRuntime,
    this.atDepth,
    this.segmentId,
    this.value,
    this.threshold,
  });

  /// Icon to display for this warning type.
  String get icon {
    switch (severity) {
      case PlanWarningSeverity.info:
        return 'ℹ️';
      case PlanWarningSeverity.warning:
        return '⚠️';
      case PlanWarningSeverity.alert:
        return '🚨';
      case PlanWarningSeverity.critical:
        return '🛑';
    }
  }

  @override
  List<Object?> get props => [
    type,
    severity,
    message,
    atRuntime,
    atDepth,
    segmentId,
    value,
    threshold,
  ];
}

/// Gas consumption projection for a single tank.
class GasConsumption extends Equatable {
  /// Tank ID this consumption applies to.
  final String tankId;

  /// Tank name for display.
  final String? tankName;

  /// Gas mix in this tank.
  final GasMix gasMix;

  /// Total gas used in liters at surface pressure.
  final double gasUsedLiters;

  /// Pressure used in bar.
  final double gasUsedBar;

  /// Starting pressure in bar.
  final double? startPressure;

  /// Projected remaining pressure at end of dive.
  final double? remainingPressure;

  /// Percentage of tank used.
  final double percentUsed;

  /// Minimum gas reserve required for this tank (bar).
  final double? minGasReserve;

  /// Whether reserve is violated.
  final bool reserveViolation;

  const GasConsumption({
    required this.tankId,
    this.tankName,
    required this.gasMix,
    required this.gasUsedLiters,
    required this.gasUsedBar,
    this.startPressure,
    this.remainingPressure,
    required this.percentUsed,
    this.minGasReserve,
    this.reserveViolation = false,
  });

  /// Formatted remaining pressure.
  String get remainingFormatted {
    if (remainingPressure == null) return '--';
    if (remainingPressure! <= 0) return 'EMPTY';
    return '${remainingPressure!.round()}bar';
  }

  /// Formatted percentage used.
  String get percentFormatted => '${percentUsed.toStringAsFixed(0)}%';

  @override
  List<Object?> get props => [
    tankId,
    tankName,
    gasMix,
    gasUsedLiters,
    gasUsedBar,
    startPressure,
    remainingPressure,
    percentUsed,
    minGasReserve,
    reserveViolation,
  ];
}

/// A decompression stop in the plan.
class DecoStop extends Equatable {
  /// Stop depth in meters.
  final double depth;

  /// Duration at this stop in seconds.
  final int durationSeconds;

  /// Gas to breathe at this stop.
  final GasMix gasMix;

  /// Tank ID to use at this stop.
  final String? tankId;

  /// Runtime when arriving at this stop.
  final int arrivalRuntime;

  const DecoStop({
    required this.depth,
    required this.durationSeconds,
    required this.gasMix,
    this.tankId,
    required this.arrivalRuntime,
  });

  /// Duration formatted as minutes.
  String get durationFormatted => '${(durationSeconds / 60).ceil()} min';

  @override
  List<Object?> get props => [
    depth,
    durationSeconds,
    gasMix,
    tankId,
    arrivalRuntime,
  ];
}

/// Results calculated for a single segment.
class SegmentResult extends Equatable {
  /// The segment these results apply to.
  final String segmentId;

  /// Runtime at start of segment (seconds).
  final int startRuntime;

  /// Runtime at end of segment (seconds).
  final int endRuntime;

  /// NDL at end of segment (seconds), -1 if in deco.
  final int ndlAtEnd;

  /// Ceiling at end of segment (meters).
  final double ceilingAtEnd;

  /// TTS at end of segment (seconds).
  final int ttsAtEnd;

  /// CNS% at end of segment.
  final double cnsAtEnd;

  /// OTU accumulated during segment.
  final double otuAccumulated;

  /// Gas consumed during segment (liters at surface).
  final double gasConsumedLiters;

  /// Maximum ppO₂ during segment.
  final double maxPpO2;

  /// Average depth during segment.
  final double avgDepth;

  const SegmentResult({
    required this.segmentId,
    required this.startRuntime,
    required this.endRuntime,
    required this.ndlAtEnd,
    required this.ceilingAtEnd,
    required this.ttsAtEnd,
    required this.cnsAtEnd,
    required this.otuAccumulated,
    required this.gasConsumedLiters,
    required this.maxPpO2,
    required this.avgDepth,
  });

  /// Whether dive is in deco obligation at end of segment.
  bool get inDeco => ndlAtEnd < 0;

  @override
  List<Object?> get props => [
    segmentId,
    startRuntime,
    endRuntime,
    ndlAtEnd,
    ceilingAtEnd,
    ttsAtEnd,
    cnsAtEnd,
    otuAccumulated,
    gasConsumedLiters,
    maxPpO2,
    avgDepth,
  ];
}

/// Complete results of dive plan calculations.
///
/// This contains all decompression data, gas consumption projections,
/// warnings, and tissue state for a planned dive.
class PlanResult extends Equatable {
  /// Total runtime of the plan in seconds.
  final int totalRuntime;

  /// Time To Surface at the deepest point in seconds.
  final int ttsAtBottom;

  /// NDL at the deepest point in seconds, -1 if deco.
  final int ndlAtBottom;

  /// Maximum depth reached in the plan.
  final double maxDepth;

  /// Maximum ceiling during the dive (meters).
  final double maxCeiling;

  /// Average depth of the dive.
  final double avgDepth;

  /// Decompression schedule (may be empty for NDL dives).
  final List<DecoStop> decoSchedule;

  /// Gas consumption per tank.
  final List<GasConsumption> gasConsumptions;

  /// Warnings and alerts detected in the plan.
  final List<PlanWarning> warnings;

  /// Tissue compartment state at end of dive.
  /// Can be used for repetitive dive planning.
  final List<TissueCompartment> endTissueState;

  /// Per-segment calculation results.
  final Map<String, SegmentResult> segmentResults;

  /// Final CNS% at end of dive.
  final double cnsEnd;

  /// Total OTU accumulated.
  final double otuTotal;

  /// Maximum ppO₂ during the dive.
  final double maxPpO2;

  /// Whether the dive has any deco obligation.
  final bool hasDecoObligation;

  const PlanResult({
    required this.totalRuntime,
    required this.ttsAtBottom,
    required this.ndlAtBottom,
    required this.maxDepth,
    required this.maxCeiling,
    required this.avgDepth,
    required this.decoSchedule,
    required this.gasConsumptions,
    required this.warnings,
    required this.endTissueState,
    required this.segmentResults,
    required this.cnsEnd,
    required this.otuTotal,
    required this.maxPpO2,
    required this.hasDecoObligation,
  });

  /// Create an empty result for initial state.
  factory PlanResult.empty() {
    return const PlanResult(
      totalRuntime: 0,
      ttsAtBottom: 0,
      ndlAtBottom: 0,
      maxDepth: 0,
      maxCeiling: 0,
      avgDepth: 0,
      decoSchedule: [],
      gasConsumptions: [],
      warnings: [],
      endTissueState: [],
      segmentResults: {},
      cnsEnd: 0,
      otuTotal: 0,
      maxPpO2: 0,
      hasDecoObligation: false,
    );
  }

  /// Total runtime formatted as MM:SS or HH:MM:SS.
  String get runtimeFormatted {
    final hours = totalRuntime ~/ 3600;
    final minutes = (totalRuntime % 3600) ~/ 60;
    final seconds = totalRuntime % 60;

    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  /// TTS at bottom formatted as MM:SS.
  String get ttsFormatted {
    if (ttsAtBottom <= 0) return '--';
    final minutes = ttsAtBottom ~/ 60;
    final seconds = ttsAtBottom % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  /// NDL at bottom formatted as minutes or "DECO".
  String get ndlFormatted {
    if (ndlAtBottom < 0) return 'DECO';
    if (ndlAtBottom > 99 * 60) return '>99 min';
    final minutes = ndlAtBottom ~/ 60;
    return '$minutes min';
  }

  /// Whether the plan has any critical warnings.
  bool get hasCriticalWarnings =>
      warnings.any((w) => w.severity == PlanWarningSeverity.critical);

  /// Whether the plan has any alert-level warnings.
  bool get hasAlertWarnings =>
      warnings.any((w) => w.severity == PlanWarningSeverity.alert);

  /// Count of warnings by severity.
  int warningCount(PlanWarningSeverity severity) =>
      warnings.where((w) => w.severity == severity).length;

  /// Total deco time in seconds.
  int get totalDecoTime =>
      decoSchedule.fold(0, (sum, stop) => sum + stop.durationSeconds);

  /// Total deco time formatted.
  String get totalDecoTimeFormatted {
    if (totalDecoTime == 0) return 'None';
    final minutes = totalDecoTime ~/ 60;
    return '$minutes min';
  }

  @override
  List<Object?> get props => [
    totalRuntime,
    ttsAtBottom,
    ndlAtBottom,
    maxDepth,
    maxCeiling,
    avgDepth,
    decoSchedule,
    gasConsumptions,
    warnings,
    endTissueState,
    segmentResults,
    cnsEnd,
    otuTotal,
    maxPpO2,
    hasDecoObligation,
  ];
}

/// State of a dive plan being edited.
class DivePlanState extends Equatable {
  /// Default reserve pressure in bar.
  static const double kDefaultReservePressureBar = 50;

  /// Unique ID for this plan.
  final String id;

  /// Name/title of the plan.
  final String name;

  /// Segments that make up the plan.
  final List<PlanSegment> segments;

  /// Tanks available for the plan.
  final List<DiveTank> tanks;

  /// Gradient factor low (0-100). Null = use the diver's Settings default
  /// (issue #3552). Mirrors [DivePlan.gfLow].
  final int? gfLow;

  /// Gradient factor high (0-100). Null = use the diver's Settings default
  /// (issue #3552). Mirrors [DivePlan.gfHigh].
  final int? gfHigh;

  /// Surface air consumption rate in L/min. Null = use the diver's Settings
  /// default (issue #3552). Mirrors [DivePlan.sacBottom].
  final double? sacRate;

  /// Deco SAC in L/min; null = use the diver's Settings default (issue
  /// #3552). Mirrors [DivePlan.sacDeco].
  final double? sacDeco;

  /// Stressed/bailout SAC in L/min; null = derive from [sacRate] and the
  /// diver's Settings stressed-SAC factor (issue #3552). Mirrors
  /// [DivePlan.sacStressed].
  final double? sacStressed;

  /// Working ascent rate in meters per minute: off the bottom, up to the
  /// first decompression stop. Null = use the diver's Settings default
  /// (issue #3552).
  final double? ascentRate;

  /// Ascent rate in meters per minute between intermediate stops, deeper
  /// than 9 m. Null = use the diver's Settings default (issue #3552).
  final double? intermediateAscentRate;

  /// Ascent rate in meters per minute between shallow stops, 9 m and above.
  /// Null = use the diver's Settings default (issue #3552).
  final double? shallowAscentRate;

  /// Ascent rate in meters per minute from the last stop to the surface.
  /// Null = use the diver's Settings default (issue #3552).
  final double? finalAscentRate;

  /// Shallowest decompression stop in meters (3 or 6), which is also where
  /// [finalAscentRate] takes over from the other ascent rates. Null = use
  /// the diver's Settings default (issue #3552).
  final double? lastStopDepth;

  /// Descent rate in meters per minute. Null = use the diver's Settings
  /// default (issue #3552).
  final double? descentRate;

  /// Air-break (back-gas break) policy for long O2 deco stops; null and
  /// [airBreaksExplicitlyOff] false = use the diver's Settings default
  /// (issue #3552).
  final AirBreakPolicy? airBreaks;

  /// True = no air breaks for this plan, regardless of the diver's
  /// Settings default (issue #3552).
  final bool airBreaksExplicitlyOff;

  /// Surface interval before this dive (for repetitive diving).
  final Duration? surfaceInterval;

  /// Initial tissue state from previous dive.
  final List<TissueCompartment>? initialTissueState;

  /// The conditions [initialTissueState] ended in, for the surface the
  /// [surfaceInterval] off-gasses it at. Null = not known, and the plan's own
  /// surface stands. Goes with the tissues: `clearInitialTissueState` clears
  /// this too.
  final DiveEnvironment? initialTissueEnvironment;

  /// CNS% at the end of the previous dive in a repetitive series, before
  /// the [surfaceInterval] decays it (issue #3565). Null = none carried.
  final double? initialCns;

  /// OTU carried in from earlier dives in a repetitive series (issue
  /// #3565). Null = none carried.
  final double? initialOtu;

  /// Days in the run of consecutive diving days this dive joins, its own day
  /// included (#5215). Null = one.
  final int? initialOtuRunDays;

  /// OTU from that run's earlier dives not already in [initialOtu]. Null =
  /// none.
  final double? initialOtuRunPrior;

  /// The part of [initialOtu] from earlier calendar days than this dive's.
  /// Null = none.
  final double? initialOtuEarlierDays;

  /// ESOT (DMAC 35) carried in from the chain of earlier dives, already
  /// recovered over the surface interval (#5254). Null = none carried.
  final EsotDose? initialEsot;

  /// The run of diving days this dive joins, read for its day (#5254).
  /// Null = day one of a run.
  final EsotRun? initialEsotRun;

  /// Logged dive this plan follows (tissue seeding source).
  final String? sourceDiveId;

  /// Dive created from this plan via convert-to-dive.
  final String? linkedDiveId;

  /// Dive site for the plan.
  final String? siteId;

  /// Altitude above sea level in meters (for altitude diving).
  final double? altitude;

  /// Water type for decompression (density). Null falls back to salt water,
  /// the planner default - not EN13319 - and is overridden by [salinityPpt].
  final WaterType? waterType;

  /// Custom salinity in ppt. When set, this wins over [waterType] for deco
  /// density.
  final double? salinityPpt;

  /// Planned start time; null = "now". Drives repetitive tissue init (v120).
  final DateTime? startDateTime;

  /// Breathing mode (open circuit, CCR, or SCR).
  final PlanMode mode;

  /// CCR setpoints in bar; null = the engine's defaults (0.7 / 1.3).
  final double? setpointLow;
  final double? setpointHigh;

  /// Depth below which the high setpoint is in force; null follows the
  /// diver's Settings through `PlanEngineConfig.setpointSwitchDepthFor`
  /// (issue #3793).
  final double? setpointSwitchDepth;

  /// No switch by depth on this plan (issue #3793): the low setpoint
  /// holds throughout. Wins over [setpointSwitchDepth], which is kept so
  /// switching back to a custom depth restores it.
  final bool setpointSwitchOff;

  /// Semi-closed loop flow, surface L/min (issue #4660): the CMF supply
  /// injection rate and VO2, and the passive (pSCR) loop's VO2. Null = use
  /// the diver's Settings default, resolved by `PlanEngineConfig.resolvedFor`.
  final double? scrInjectionRate;
  final double? scrVo2;
  final double? pscrVo2;

  /// Contingency deviation deltas (Phase 5). Null = use the diver's
  /// Settings default (issue #3552).
  final double? deviationDepthDelta;
  final int? deviationTimeMinutes;

  /// Turn-pressure rule for penetration planning; null = none.
  final TurnPressureRule? turnPressureRule;
  final double? turnPressureFraction;

  /// Reserve pressure in bar. Null = use the diver's Settings default
  /// (issue #3552). Mirrors [DivePlan.reservePressure].
  final double? reservePressure;

  /// Multiplier on the stressed-SAC fallback for the minimum-gas / rock-
  /// bottom calculation. Null = use the diver's Settings default (issue
  /// #3552). Mirrors [DivePlan.sacFactor].
  final double? sacFactor;

  /// Minutes at max depth at the stressed SAC before the ascent begins, in
  /// the minimum-gas calculation. Null = use the diver's Settings default
  /// (issue #3552). Mirrors [DivePlan.problemSolvingMinutes].
  final int? problemSolvingMinutes;

  /// Minimum stop time in seconds enforced wherever the gas actually
  /// switches (main table and bailout alike); 0 = no floor, null = use the
  /// diver's Settings default (issue #3552). Mirrors
  /// [DivePlan.gasSwitchStopSeconds].
  final int? gasSwitchStopSeconds;

  /// ppO2 ceiling for the working part of the dive; null = use the app-wide
  /// setting. Mirrors [DivePlan.ppO2Bottom].
  final double? ppO2Bottom;

  /// ppO2 ceiling for deco gas switch depths and stop gas selection; null =
  /// use the app-wide setting. Mirrors [DivePlan.ppO2Deco].
  final double? ppO2Deco;

  /// Per-O2-band deco ppO2 ceilings for this plan (issue #3580); null = use
  /// the app-wide band. Mirrors [DivePlan.ppO2DecoBand1]/2/3.
  final double? ppO2DecoBand1;
  final double? ppO2DecoBand2;
  final double? ppO2DecoBand3;

  /// Mirrors [DivePlan.ppO2DecoBandsExplicitlyOff].
  final bool ppO2DecoBandsExplicitlyOff;

  /// Explicit MOD for 100% O2 for this plan (issue #3580); null = use the
  /// app-wide value. Mirrors [DivePlan.maxO2DepthMeters].
  final double? maxO2DepthMeters;

  /// Mirrors [DivePlan.maxO2DepthExplicitlyOff].
  final bool maxO2DepthExplicitlyOff;

  /// Hypercapnia-bailout overrides for this plan (issue #3743); null =
  /// derive from this plan's own base SAC and the diver's Settings
  /// hypercapnia factor/duration. Mirrors
  /// [DivePlan.hypercapniaAmv]/[DivePlan.hypercapniaMinutes].
  final double? hypercapniaAmv;
  final int? hypercapniaMinutes;

  /// Mirrors [DivePlan.hypercapniaExplicitlyOff].
  final bool hypercapniaExplicitlyOff;

  /// Equivalent narcotic depth target for best-mix suggestions. Null = use
  /// the diver's Settings default (issue #3552). Mirrors
  /// [DivePlan.bestMixEndMeters].
  final double? bestMixEndMeters;

  /// Whether O2 counts as narcotic in END for this plan; null = use the
  /// app-wide setting. Mirrors [DivePlan.o2Narcotic].
  final bool? o2Narcotic;

  /// Diver-authored minimum hold time in seconds, keyed by whole-metre stop
  /// depth. Mirrors [DivePlan.stopMinimums]; wired into the engine via
  /// [SchedulePolicy.minStopSecondsByDepth] rather than baking a fixed stop
  /// into [segments].
  final Map<int, int> stopMinimums;

  /// Notes pinned to points of the profile (issue #3533), in runtime
  /// order. Never read by the engine.
  final List<PlanAnnotation> annotations;

  /// Equipment attached to the plan (Gear & Weights, v104).
  final List<String> equipmentIds;

  /// Where each id in [equipmentIds] came from (issue #1487): the assembly
  /// it was attached through and the set applied.
  final List<GearProvenance> gearProvenance;

  /// One provenance row per attached id, in [equipmentIds] order. An id
  /// with no row (a state assembled before provenance existed) is a loose
  /// top-level row. Readers that walk the tree must use this rather than
  /// [gearProvenance]: a missing assembly row would leave its parts as
  /// orphans with nothing rolled up, and buoyancy would count the assembly
  /// and its parts.
  List<GearProvenance> get fullGearProvenance {
    final byId = {for (final p in gearProvenance) p.equipmentId: p};
    return [
      for (final id in equipmentIds)
        byId[id] ?? GearProvenance(equipmentId: id),
    ];
  }

  /// Accepted weight-prediction snapshot; placement keyed by
  /// WeightType.name -> kg.
  final double? plannedWeightKg;
  final Map<String, double>? plannedWeightPlacement;

  /// The DPV mission being planned, or null. Travels with the state so
  /// turning the mission off clears it on save.
  final DpvMission? mission;

  /// The overhead (cave) settings, or null (issue #5534). [segments] holds
  /// only the diver's segments; the planner's returns and the exit are
  /// generated from these settings when the plan is built.
  final PlanOverhead? overhead;

  /// Whether the profile has the planner's returns from side passages
  /// between the diver's segments: then the chart's time no longer matches
  /// [segments], and its waypoints are edited in the segment list only. A
  /// "back to" after a segment the plan no longer has puts nothing there,
  /// and neither does one no junction before it leads to, which the route
  /// ignores.
  bool get overheadReturnsInProfile {
    final o = overhead;
    if (o == null || !o.enabled || mode != PlanMode.oc || mission != null) {
      return false;
    }
    final index = {for (final (i, s) in segments.indexed) s.id: i};
    // Where a marker lies along the way in: by its segment, then by its
    // place among the markers on that segment.
    (int, int)? place(RouteMarker m) => switch (index[m.afterSegmentId]) {
      final at? => (at, o.markers.indexOf(m)),
      null => null,
    };
    bool before((int, int) a, (int, int) b) =>
        a.$1 < b.$1 || (a.$1 == b.$1 && a.$2 < b.$2);
    return o.markers.any((m) {
      if (m.kind != RouteMarkerKind.turnBack) return false;
      final at = place(m);
      if (at == null) return false;
      return o.markers.any((j) {
        if (j.kind != RouteMarkerKind.junction || j.label != m.label) {
          return false;
        }
        final jAt = place(j);
        return jAt != null && before(jAt, at);
      });
    });
  }

  /// Notes for the plan.
  final String notes;

  /// Whether the plan has been modified since last save.
  final bool isDirty;

  /// Timestamp when plan was created.
  final DateTime createdAt;

  /// Timestamp when plan was last modified.
  final DateTime updatedAt;

  const DivePlanState({
    required this.id,
    required this.name,
    required this.segments,
    required this.tanks,
    this.gfLow,
    this.gfHigh,
    this.sacRate,
    this.sacDeco,
    this.sacStressed,
    this.ascentRate,
    this.intermediateAscentRate,
    this.shallowAscentRate,
    this.finalAscentRate,
    this.lastStopDepth,
    this.descentRate,
    this.airBreaks,
    this.airBreaksExplicitlyOff = false,
    this.surfaceInterval,
    this.initialTissueState,
    this.initialTissueEnvironment,
    this.initialCns,
    this.initialOtu,
    this.initialOtuRunDays,
    this.initialOtuRunPrior,
    this.initialOtuEarlierDays,
    this.initialEsot,
    this.initialEsotRun,
    this.sourceDiveId,
    this.linkedDiveId,
    this.siteId,
    this.altitude,
    this.waterType,
    this.salinityPpt,
    this.startDateTime,
    this.mode = PlanMode.oc,
    this.setpointLow,
    this.setpointHigh,
    this.setpointSwitchDepth,
    this.setpointSwitchOff = false,
    this.scrInjectionRate,
    this.scrVo2,
    this.pscrVo2,
    this.deviationDepthDelta,
    this.deviationTimeMinutes,
    this.turnPressureRule,
    this.turnPressureFraction,
    this.reservePressure,
    this.sacFactor,
    this.problemSolvingMinutes,
    this.gasSwitchStopSeconds,
    this.ppO2Bottom,
    this.ppO2Deco,
    this.ppO2DecoBand1,
    this.ppO2DecoBand2,
    this.ppO2DecoBand3,
    this.ppO2DecoBandsExplicitlyOff = false,
    this.maxO2DepthMeters,
    this.maxO2DepthExplicitlyOff = false,
    this.hypercapniaAmv,
    this.hypercapniaMinutes,
    this.hypercapniaExplicitlyOff = false,
    this.bestMixEndMeters,
    this.o2Narcotic,
    this.stopMinimums = const {},
    this.annotations = const [],
    this.equipmentIds = const [],
    this.gearProvenance = const [],
    this.plannedWeightKg,
    this.plannedWeightPlacement,
    this.mission,
    this.overhead,
    this.notes = '',
    this.isDirty = false,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Create a new empty plan state.
  factory DivePlanState.empty() {
    final now = DateTime.now();
    return DivePlanState(
      id: '',
      name: 'New Dive Plan',
      segments: const [],
      tanks: const [],
      createdAt: now,
      updatedAt: now,
    );
  }

  /// Maximum depth in the plan.
  ///
  /// Only targets need checking: every leg starts where the previous one
  /// finished, so a start depth is always some earlier segment's target.
  double get maxDepth {
    if (segments.isEmpty) return 0;
    double max = 0;
    for (final seg in segments) {
      if (seg.targetDepth > max) max = seg.targetDepth;
    }
    return max;
  }

  /// Total planned time in seconds.
  int get totalTimeSeconds =>
      segments.fold(0, (sum, seg) => sum + seg.durationSeconds);

  DivePlanState copyWith({
    String? id,
    String? name,
    List<PlanSegment>? segments,
    List<DiveTank>? tanks,
    int? gfLow,
    bool clearGfLow = false,
    int? gfHigh,
    bool clearGfHigh = false,
    double? sacRate,
    bool clearSacRate = false,
    double? sacDeco,
    bool clearSacDeco = false,
    double? sacStressed,
    bool clearSacStressed = false,
    double? ascentRate,
    bool clearAscentRate = false,
    double? intermediateAscentRate,
    bool clearIntermediateAscentRate = false,
    double? shallowAscentRate,
    bool clearShallowAscentRate = false,
    double? finalAscentRate,
    bool clearFinalAscentRate = false,
    double? lastStopDepth,
    bool clearLastStopDepth = false,
    double? descentRate,
    bool clearDescentRate = false,
    AirBreakPolicy? airBreaks,
    bool? airBreaksExplicitlyOff,
    Duration? surfaceInterval,
    List<TissueCompartment>? initialTissueState,
    DiveEnvironment? initialTissueEnvironment,
    double? initialCns,
    double? initialOtu,
    int? initialOtuRunDays,
    double? initialOtuRunPrior,
    double? initialOtuEarlierDays,
    EsotDose? initialEsot,
    EsotRun? initialEsotRun,
    bool clearInitialEsotRun = false,
    String? sourceDiveId,
    String? linkedDiveId,
    String? siteId,
    double? altitude,
    WaterType? waterType,
    double? salinityPpt,
    DateTime? startDateTime,
    bool clearStartDateTime = false,
    PlanMode? mode,
    double? setpointLow,
    bool clearSetpointLow = false,
    double? setpointHigh,
    bool clearSetpointHigh = false,
    double? setpointSwitchDepth,
    bool clearSetpointSwitchDepth = false,
    bool? setpointSwitchOff,
    double? scrInjectionRate,
    bool clearScrInjectionRate = false,
    double? scrVo2,
    bool clearScrVo2 = false,
    double? pscrVo2,
    bool clearPscrVo2 = false,
    double? deviationDepthDelta,
    bool clearDeviationDepthDelta = false,
    int? deviationTimeMinutes,
    bool clearDeviationTimeMinutes = false,
    TurnPressureRule? turnPressureRule,
    double? turnPressureFraction,
    bool clearTurnPressureRule = false,
    double? reservePressure,
    bool clearReservePressure = false,
    double? sacFactor,
    bool clearSacFactor = false,
    int? problemSolvingMinutes,
    bool clearProblemSolvingMinutes = false,
    int? gasSwitchStopSeconds,
    bool clearGasSwitchStopSeconds = false,
    double? ppO2Bottom,
    bool clearPpO2Bottom = false,
    double? ppO2Deco,
    bool clearPpO2Deco = false,
    double? ppO2DecoBand1,
    bool clearPpO2DecoBand1 = false,
    double? ppO2DecoBand2,
    bool clearPpO2DecoBand2 = false,
    double? ppO2DecoBand3,
    bool clearPpO2DecoBand3 = false,
    bool? ppO2DecoBandsExplicitlyOff,
    double? maxO2DepthMeters,
    bool clearMaxO2DepthMeters = false,
    bool? maxO2DepthExplicitlyOff,
    double? hypercapniaAmv,
    bool clearHypercapniaAmv = false,
    int? hypercapniaMinutes,
    bool clearHypercapniaMinutes = false,
    bool? hypercapniaExplicitlyOff,
    double? bestMixEndMeters,
    bool clearBestMixEndMeters = false,
    bool? o2Narcotic,
    bool clearO2Narcotic = false,
    Map<int, int>? stopMinimums,
    List<PlanAnnotation>? annotations,
    List<String>? equipmentIds,
    List<GearProvenance>? gearProvenance,
    double? plannedWeightKg,
    Map<String, double>? plannedWeightPlacement,
    bool clearPlannedWeight = false,
    DpvMission? mission,
    bool clearMission = false,
    PlanOverhead? overhead,
    bool clearOverhead = false,
    String? notes,
    bool? isDirty,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool clearSurfaceInterval = false,
    bool clearInitialTissueState = false,
    bool clearInitialExposure = false,
    bool clearSourceDiveId = false,
    bool clearLinkedDiveId = false,
    bool clearSiteId = false,
    bool clearAltitude = false,
    bool clearWaterType = false,
    bool clearSalinityPpt = false,
    bool clearAirBreaks = false,
  }) {
    return DivePlanState(
      id: id ?? this.id,
      name: name ?? this.name,
      segments: segments ?? this.segments,
      tanks: tanks ?? this.tanks,
      gfLow: clearGfLow ? null : (gfLow ?? this.gfLow),
      gfHigh: clearGfHigh ? null : (gfHigh ?? this.gfHigh),
      sacRate: clearSacRate ? null : (sacRate ?? this.sacRate),
      sacDeco: clearSacDeco ? null : (sacDeco ?? this.sacDeco),
      sacStressed: clearSacStressed ? null : (sacStressed ?? this.sacStressed),
      ascentRate: clearAscentRate ? null : (ascentRate ?? this.ascentRate),
      intermediateAscentRate: clearIntermediateAscentRate
          ? null
          : (intermediateAscentRate ?? this.intermediateAscentRate),
      shallowAscentRate: clearShallowAscentRate
          ? null
          : (shallowAscentRate ?? this.shallowAscentRate),
      finalAscentRate: clearFinalAscentRate
          ? null
          : (finalAscentRate ?? this.finalAscentRate),
      lastStopDepth: clearLastStopDepth
          ? null
          : (lastStopDepth ?? this.lastStopDepth),
      descentRate: clearDescentRate ? null : (descentRate ?? this.descentRate),
      airBreaks: clearAirBreaks ? null : (airBreaks ?? this.airBreaks),
      airBreaksExplicitlyOff:
          airBreaksExplicitlyOff ?? this.airBreaksExplicitlyOff,
      surfaceInterval: clearSurfaceInterval
          ? null
          : (surfaceInterval ?? this.surfaceInterval),
      initialTissueState: clearInitialTissueState
          ? null
          : (initialTissueState ?? this.initialTissueState),
      initialTissueEnvironment: clearInitialTissueState
          ? null
          : (initialTissueEnvironment ?? this.initialTissueEnvironment),
      initialCns: clearInitialExposure ? null : (initialCns ?? this.initialCns),
      initialOtu: clearInitialExposure ? null : (initialOtu ?? this.initialOtu),
      initialOtuRunDays: clearInitialExposure
          ? null
          : (initialOtuRunDays ?? this.initialOtuRunDays),
      initialOtuRunPrior: clearInitialExposure
          ? null
          : (initialOtuRunPrior ?? this.initialOtuRunPrior),
      initialOtuEarlierDays: clearInitialExposure
          ? null
          : (initialOtuEarlierDays ?? this.initialOtuEarlierDays),
      initialEsot: clearInitialExposure
          ? null
          : (initialEsot ?? this.initialEsot),
      initialEsotRun: clearInitialExposure || clearInitialEsotRun
          ? null
          : (initialEsotRun ?? this.initialEsotRun),
      sourceDiveId: clearSourceDiveId
          ? null
          : (sourceDiveId ?? this.sourceDiveId),
      linkedDiveId: clearLinkedDiveId
          ? null
          : (linkedDiveId ?? this.linkedDiveId),
      siteId: clearSiteId ? null : (siteId ?? this.siteId),
      altitude: clearAltitude ? null : (altitude ?? this.altitude),
      waterType: clearWaterType ? null : (waterType ?? this.waterType),
      salinityPpt: clearSalinityPpt ? null : (salinityPpt ?? this.salinityPpt),
      startDateTime: clearStartDateTime
          ? null
          : (startDateTime ?? this.startDateTime),
      mode: mode ?? this.mode,
      setpointLow: clearSetpointLow ? null : (setpointLow ?? this.setpointLow),
      setpointHigh: clearSetpointHigh
          ? null
          : (setpointHigh ?? this.setpointHigh),
      setpointSwitchDepth: clearSetpointSwitchDepth
          ? null
          : (setpointSwitchDepth ?? this.setpointSwitchDepth),
      setpointSwitchOff: setpointSwitchOff ?? this.setpointSwitchOff,
      scrInjectionRate: clearScrInjectionRate
          ? null
          : (scrInjectionRate ?? this.scrInjectionRate),
      scrVo2: clearScrVo2 ? null : (scrVo2 ?? this.scrVo2),
      pscrVo2: clearPscrVo2 ? null : (pscrVo2 ?? this.pscrVo2),
      deviationDepthDelta: clearDeviationDepthDelta
          ? null
          : (deviationDepthDelta ?? this.deviationDepthDelta),
      deviationTimeMinutes: clearDeviationTimeMinutes
          ? null
          : (deviationTimeMinutes ?? this.deviationTimeMinutes),
      turnPressureRule: clearTurnPressureRule
          ? null
          : (turnPressureRule ?? this.turnPressureRule),
      turnPressureFraction: clearTurnPressureRule
          ? null
          : (turnPressureFraction ?? this.turnPressureFraction),
      reservePressure: clearReservePressure
          ? null
          : (reservePressure ?? this.reservePressure),
      sacFactor: clearSacFactor ? null : (sacFactor ?? this.sacFactor),
      problemSolvingMinutes: clearProblemSolvingMinutes
          ? null
          : (problemSolvingMinutes ?? this.problemSolvingMinutes),
      gasSwitchStopSeconds: clearGasSwitchStopSeconds
          ? null
          : (gasSwitchStopSeconds ?? this.gasSwitchStopSeconds),
      ppO2Bottom: clearPpO2Bottom ? null : (ppO2Bottom ?? this.ppO2Bottom),
      ppO2Deco: clearPpO2Deco ? null : (ppO2Deco ?? this.ppO2Deco),
      ppO2DecoBand1: clearPpO2DecoBand1
          ? null
          : (ppO2DecoBand1 ?? this.ppO2DecoBand1),
      ppO2DecoBand2: clearPpO2DecoBand2
          ? null
          : (ppO2DecoBand2 ?? this.ppO2DecoBand2),
      ppO2DecoBand3: clearPpO2DecoBand3
          ? null
          : (ppO2DecoBand3 ?? this.ppO2DecoBand3),
      ppO2DecoBandsExplicitlyOff:
          ppO2DecoBandsExplicitlyOff ?? this.ppO2DecoBandsExplicitlyOff,
      maxO2DepthMeters: clearMaxO2DepthMeters
          ? null
          : (maxO2DepthMeters ?? this.maxO2DepthMeters),
      maxO2DepthExplicitlyOff:
          maxO2DepthExplicitlyOff ?? this.maxO2DepthExplicitlyOff,
      hypercapniaAmv: clearHypercapniaAmv
          ? null
          : (hypercapniaAmv ?? this.hypercapniaAmv),
      hypercapniaMinutes: clearHypercapniaMinutes
          ? null
          : (hypercapniaMinutes ?? this.hypercapniaMinutes),
      hypercapniaExplicitlyOff:
          hypercapniaExplicitlyOff ?? this.hypercapniaExplicitlyOff,
      bestMixEndMeters: clearBestMixEndMeters
          ? null
          : (bestMixEndMeters ?? this.bestMixEndMeters),
      o2Narcotic: clearO2Narcotic ? null : (o2Narcotic ?? this.o2Narcotic),
      stopMinimums: stopMinimums ?? this.stopMinimums,
      annotations: annotations ?? this.annotations,
      equipmentIds: equipmentIds ?? this.equipmentIds,
      gearProvenance: gearProvenance ?? this.gearProvenance,
      plannedWeightKg: clearPlannedWeight
          ? null
          : (plannedWeightKg ?? this.plannedWeightKg),
      plannedWeightPlacement: clearPlannedWeight
          ? null
          : (plannedWeightPlacement ?? this.plannedWeightPlacement),
      mission: clearMission ? null : (mission ?? this.mission),
      overhead: clearOverhead ? null : (overhead ?? this.overhead),
      notes: notes ?? this.notes,
      isDirty: isDirty ?? this.isDirty,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  List<Object?> get props => [
    id,
    name,
    segments,
    tanks,
    gfLow,
    gfHigh,
    sacRate,
    sacDeco,
    sacStressed,
    ascentRate,
    intermediateAscentRate,
    shallowAscentRate,
    finalAscentRate,
    lastStopDepth,
    descentRate,
    airBreaks?.o2Seconds,
    airBreaks?.breakSeconds,
    airBreaksExplicitlyOff,
    surfaceInterval,
    initialTissueState,
    initialTissueEnvironment,
    initialCns,
    initialOtu,
    initialOtuRunDays,
    initialOtuRunPrior,
    initialOtuEarlierDays,
    initialEsot,
    initialEsotRun,
    sourceDiveId,
    linkedDiveId,
    siteId,
    altitude,
    waterType,
    salinityPpt,
    startDateTime,
    mode,
    setpointLow,
    setpointHigh,
    setpointSwitchDepth,
    setpointSwitchOff,
    scrInjectionRate,
    scrVo2,
    pscrVo2,
    deviationDepthDelta,
    deviationTimeMinutes,
    turnPressureRule,
    turnPressureFraction,
    reservePressure,
    sacFactor,
    problemSolvingMinutes,
    gasSwitchStopSeconds,
    ppO2Bottom,
    ppO2Deco,
    ppO2DecoBand1,
    ppO2DecoBand2,
    ppO2DecoBand3,
    ppO2DecoBandsExplicitlyOff,
    maxO2DepthMeters,
    maxO2DepthExplicitlyOff,
    hypercapniaAmv,
    hypercapniaMinutes,
    hypercapniaExplicitlyOff,
    bestMixEndMeters,
    o2Narcotic,
    stopMinimums,
    annotations,
    equipmentIds,
    gearProvenance,
    plannedWeightKg,
    plannedWeightPlacement,
    mission,
    overhead,
    notes,
    isDirty,
    createdAt,
    updatedAt,
  ];
}
