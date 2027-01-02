import 'package:equatable/equatable.dart';

import 'package:submersion/features/planner/domain/entities/plan_annotation.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/deco/entities/esot_dose.dart';
import 'package:submersion/core/deco/entities/esot_run.dart';
import 'package:submersion/core/deco/entities/setpoint_stage.dart';
import 'package:submersion/core/deco/schedule_policy.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/equipment/domain/entities/gear_provenance.dart';
import 'package:submersion/features/planner/domain/entities/mission/dpv_mission.dart';
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/domain/services/schedule_lines.dart';

/// Breathing mode of a saved dive plan.
///
/// [scr] is a constant-mass-flow semi-closed rebreather; [pscr] is a
/// passive-addition semi-closed rebreather (ventilation-coupled fresh gas).
enum PlanMode { oc, ccr, scr, pscr }

/// Gas turn-pressure rule for penetration planning (Phase 5).
///
/// [off] is an explicit "no turn-pressure tracking" choice, distinct from a
/// plan's [DivePlan.turnPressureRule] being unset (which follows the diver's
/// Settings default - issue #3552, where the default itself may resolve to
/// no tracking). Without [off], a plan would have no way to turn tracking
/// off for itself once the diver has set a non-null global default.
enum TurnPressureRule { off, allUsable, halves, thirds, custom }

/// The persisted dive plan aggregate (planner redesign Phase 2).
///
/// Inputs only — schedules, consumption, and issues are always recomputed by
/// the PlanEngine. Segments describe the user-authored bottom portion of the
/// dive; ascent and deco are computed.
class DivePlan extends Equatable {
  // Identity / meta
  final String id;
  final String name;
  final String notes;
  final String? siteId;

  /// The diver who first saved the plan, or null for one saved before plans
  /// had an owner (issue #4074). The saved plans list shows a diver their
  /// own plans and the unowned ones. A later save keeps the stored owner,
  /// whatever this holds; see `DivePlanRepository.savePlan`.
  final String? diverId;
  final DateTime createdAt;
  final DateTime updatedAt;

  // Mode + environment
  final PlanMode mode;
  final double? altitude;
  final WaterType? waterType;

  /// Custom salinity in ppt. When set, this wins over [waterType] for deco
  /// density - including when [waterType] is null. With both null the planner
  /// falls back to salt water, its default for a new plan.
  final double? salinityPpt;

  /// Planned start time; null = "now" at planning. Drives repetitive tissue
  /// init and overlap detection (v120).
  final DateTime? startDateTime;

  // Deco settings
  /// Null = use the diver's Settings default (issue #3552). Was
  /// snapshot-on-create until this follow-up reconsidered it: the diver's
  /// Settings default already existed ([gfLowProvider]/[gfHighProvider]),
  /// it just never reached a plan again once copied in at creation.
  final int? gfLow;
  final int? gfHigh;

  /// Gradient factors (0-100) of the open-circuit bailout on a loop plan
  /// (issue #5924). Null = use the diver's Settings default, resolved by
  /// `PlanEngineConfig.resolvedFor`.
  final int? bailoutGfLow;
  final int? bailoutGfHigh;

  /// Descent rate in m/min. Null = use the diver's Settings default
  /// (issue #3552).
  final double? descentRate;

  /// Working ascent rate in m/min: leaving the bottom for the first stop.
  /// Null = use the diver's Settings default (issue #3552).
  final double? ascentRate;

  /// Ascent rate in m/min between intermediate (deeper than 9 m) stops -
  /// slower than [ascentRate], because a diver climbing the stop grid is not
  /// leaving the bottom. Null = use the diver's Settings default
  /// (issue #3552).
  final double? intermediateAscentRate;

  /// Ascent rate in m/min between shallow (9 m and above) stops. Null = use
  /// the diver's Settings default (issue #3552).
  final double? shallowAscentRate;

  /// Ascent rate in m/min from the last stop to the surface. The shallowest
  /// part of the ascent is where a depth change costs the most pressure
  /// change, so it is the slowest of the four. Null = use the diver's
  /// Settings default (issue #3552).
  final double? finalAscentRate;

  /// Null = use the diver's Settings default (issue #3552).
  final double? lastStopDepth;

  /// Null = use the diver's Settings default (issue #3552).
  final int? gasSwitchStopSeconds;

  /// Null and [airBreaksExplicitlyOff] false = use the diver's Settings
  /// default air-break policy (issue #3552; itself may be no policy). A
  /// value here is always an explicit custom policy, never the default.
  final AirBreakPolicy? airBreaks;

  /// True = no air breaks for this plan, regardless of the diver's Settings
  /// default. Distinct from [airBreaks] being unset, which follows that
  /// default instead of forcing it off (issue #3552).
  final bool airBreaksExplicitlyOff;

  /// Diver-authored minimum hold time in seconds, keyed by whole-metre stop
  /// depth. Passed straight through to [SchedulePolicy.minStopSecondsByDepth]
  /// so the engine's own stop-time computation honours it, rather than
  /// baking a fixed stop into the plan's segments.
  final Map<int, int> stopMinimums;

  /// Notes pinned to points of the profile (issue #3533), in runtime
  /// order. Never read by the engine.
  final List<PlanAnnotation> annotations;

  // Gas planning
  /// Null = use the diver's Settings default (issue #3552).
  final double? sacBottom;

  /// Null = use the diver's Settings default (issue #3552; was "0.8x of
  /// bottom" before it had one - see [sacDecoEffective]).
  final double? sacDeco;

  /// Null = derive from [sacBottom] and the diver's Settings stressed-SAC
  /// factor (issue #3552) - see [sacStressedEffective].
  final double? sacStressed;

  /// Null = use the diver's Settings default (issue #3552).
  final double? reservePressure;

  /// Residual pressure retained in each cylinder used for a calculated
  /// bailout. Null = use the diver's bailout Settings default.
  final double? bailoutResidualPressure;

  /// Additional percentage of modeled bailout demand. Null = no margin (or
  /// the diver's Settings default when a global policy is configured).
  final double? bailoutDemandMarginPercent;

  // Gas options (Subsurface-style; issue-driven G-series follow-up).
  /// Multiplier on [sacStressedEffective]'s fallback for the minimum-gas /
  /// rock-bottom calculation, standing in for the app-wide
  /// `PlanEngineConfig.buddyFactor` default (2.0) once a plan sets it. Null
  /// = use the diver's Settings default (issue #3552).
  final double? sacFactor;

  /// Minutes spent at max depth at the stressed SAC before the ascent
  /// begins, in the minimum-gas calculation. Null = use the diver's
  /// Settings default (issue #3552; Subsurface default: 2).
  final int? problemSolvingMinutes;

  /// ppO2 ceiling for gas selection / MOD warnings during the working part
  /// of the dive. Null = use the app-wide setting.
  final double? ppO2Bottom;

  /// ppO2 ceiling for deco gas switch depths (MOD) and stop gas selection.
  /// Null = use the app-wide setting.
  final double? ppO2Deco;

  /// Per-O2-band deco ppO2 ceilings (issue #3580), overriding the diver's
  /// Settings band for this plan only: [ppO2DecoBand1] for a deco gas up to
  /// 28% O2, [ppO2DecoBand2] for 28-45%, [ppO2DecoBand3] for 45-99%. Null =
  /// use the app-wide band, unless [ppO2DecoBandsExplicitlyOff] forces band
  /// mode off for this plan regardless.
  final double? ppO2DecoBand1;
  final double? ppO2DecoBand2;
  final double? ppO2DecoBand3;

  /// True = this plan never uses per-band deco ppO2 limits, regardless of
  /// the diver's Settings band toggle. Distinct from the bands being unset,
  /// which follows that toggle instead of forcing it off (issue #3580,
  /// matching [airBreaksExplicitlyOff]'s shape).
  final bool ppO2DecoBandsExplicitlyOff;

  /// Explicit MOD for 100% O2 (issue #3580), overriding the diver's
  /// Settings value for this plan only. Null = use the app-wide value,
  /// unless [maxO2DepthExplicitlyOff] forces it off for this plan
  /// regardless.
  final double? maxO2DepthMeters;

  /// True = this plan never uses an explicit MOD for 100% O2, regardless of
  /// the diver's Settings toggle. Distinct from [maxO2DepthMeters] being
  /// unset, which follows that toggle instead of forcing it off (issue
  /// #3580, matching [airBreaksExplicitlyOff]'s shape).
  final bool maxO2DepthExplicitlyOff;

  /// Hypercapnia-bailout AMV override for this plan (issue #3743), L/min:
  /// the elevated breathing rate charged for [hypercapniaMinutes] at the
  /// start of an OC bailout. Null = derive from this plan's own base SAC
  /// and the diver's Settings hypercapnia factor, unless
  /// [hypercapniaExplicitlyOff] forces the phase off for this plan
  /// regardless.
  final double? hypercapniaAmv;

  /// Hypercapnia-bailout phase duration override for this plan (issue
  /// #3743), minutes from the bailout instant. Null = use the diver's
  /// Settings default, unless [hypercapniaExplicitlyOff] forces the phase
  /// off for this plan regardless.
  final int? hypercapniaMinutes;

  /// True = this plan's OC bailout never uses a hypercapnia phase,
  /// regardless of the diver's Settings toggle. Distinct from
  /// [hypercapniaAmv]/[hypercapniaMinutes] being unset, which follows that
  /// toggle instead of forcing it off (issue #3743, matching
  /// [airBreaksExplicitlyOff]'s shape).
  final bool hypercapniaExplicitlyOff;

  /// Equivalent narcotic depth target used when suggesting a best mix for a
  /// depth. Null = use the diver's Settings default (issue #3552;
  /// Subsurface default: 30 m, its UI shows 28 m).
  final double? bestMixEndMeters;

  /// Whether O2 counts as narcotic in END for this plan. Null = use the
  /// app-wide setting.
  final bool? o2Narcotic;

  // Repetitive context
  final Duration? surfaceInterval;
  final String? sourceDiveId;
  final String? linkedDiveId;

  /// CNS% this dive starts with: the exposure earlier dives in a repetitive
  /// series leave behind, already decayed over [surfaceInterval] (issue
  /// #3565). An engine input only: not persisted, 0 for a fresh diver.
  final double startCns;

  /// OTU this dive starts with: the day's exposure from earlier dives in a
  /// repetitive series (issue #3565). An engine input only: not persisted,
  /// 0 for a fresh diver.
  final double startOtu;

  /// Days in the run of consecutive diving days this dive joins, its own
  /// day included (#5215). An engine input only.
  final int startOtuRunDays;

  /// OTU from that run's earlier dives not already in [startOtu]. An engine
  /// input only.
  final double startOtuRunPrior;

  /// The part of [startOtu] from earlier calendar days than this dive's, so
  /// not its day's. An engine input only.
  final double startOtuEarlierDays;

  /// ESOT (DMAC 35) this dive starts with: the chain's dose, already
  /// recovered over the surface interval (#5254). An engine input only.
  final EsotDose startEsot;

  /// The run of diving days this dive joins, read for its day; null for a
  /// dive with no history, which is day one of a run. An engine input only.
  final EsotRun? startEsotRun;

  // CCR config (Phase 4 UI; persisted now)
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

  /// The setpoints the loop rises to on the ascent, each from its own depth
  /// up (issue #5923); null follows the diver's Settings through
  /// `PlanEngineConfig.ascentSetpointStagesFor`, and an empty list turns
  /// them off for this plan.
  final List<SetpointStage>? ascentSetpointStages;

  /// Semi-closed loop flow, surface L/min (issue #4660): the CMF supply
  /// injection rate and VO2, and the passive (pSCR) loop's VO2. Null = use
  /// the diver's Settings default, resolved by `PlanEngineConfig.resolvedFor`.
  final double? scrInjectionRate;
  final double? scrVo2;
  final double? pscrVo2;

  // Contingency config (Phase 5 UI; persisted now)
  /// Null = use the diver's Settings default (issue #3552).
  final double? deviationDepthDelta;

  /// Null = use the diver's Settings default (issue #3552).
  final int? deviationTimeMinutes;

  /// Null = use the diver's Settings default (issue #3552; itself may
  /// resolve to no rule). [TurnPressureRule.off] is the explicit "no
  /// tracking for this plan" choice, distinct from unset.
  final TurnPressureRule? turnPressureRule;
  final double? turnPressureFraction;

  // Content
  final List<PlanSegment> segments;
  final List<DiveTank> tanks;

  // Gear & Weights (v104): equipment attached to the plan plus the accepted
  // weight-prediction snapshot (placement keyed by WeightType.name -> kg).
  final List<String> equipmentIds;

  /// Where each id in [equipmentIds] came from (issue #1487): the assembly
  /// it was attached through and the set applied. An id with no entry is a
  /// top-level row added by hand.
  final List<GearProvenance> gearProvenance;
  final double? plannedWeightKg;
  final Map<String, double>? plannedWeightPlacement;

  /// The DPV mission layered on this plan, or null for a plan without one.
  /// When present, [segments] are generated from the mission's route and
  /// must be treated as a cache of it, never edited by hand.
  final DpvMission? mission;

  /// The overhead (cave) settings of an open-circuit plan (issue #5534), or
  /// null for a plan without them. When enabled, the segments whose id
  /// starts with `overhead-` are generated from them and the diver's
  /// segments: a cache for older builds, never edited by hand.
  final PlanOverhead? overhead;

  const DivePlan({
    required this.id,
    required this.name,
    this.notes = '',
    this.siteId,
    this.diverId,
    required this.createdAt,
    required this.updatedAt,
    this.mode = PlanMode.oc,
    this.altitude,
    this.waterType,
    this.salinityPpt,
    this.startDateTime,
    this.gfLow,
    this.gfHigh,
    this.bailoutGfLow,
    this.bailoutGfHigh,
    this.descentRate,
    this.ascentRate,
    this.intermediateAscentRate,
    this.shallowAscentRate,
    this.finalAscentRate,
    this.lastStopDepth,
    this.gasSwitchStopSeconds,
    this.airBreaks,
    this.airBreaksExplicitlyOff = false,
    this.stopMinimums = const {},
    this.annotations = const [],
    this.sacBottom,
    this.sacDeco,
    this.sacStressed,
    this.reservePressure,
    this.bailoutResidualPressure,
    this.bailoutDemandMarginPercent,
    this.sacFactor,
    this.problemSolvingMinutes,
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
    this.surfaceInterval,
    this.sourceDiveId,
    this.linkedDiveId,
    this.startCns = 0,
    this.startOtu = 0,
    this.startOtuRunDays = 1,
    this.startOtuRunPrior = 0,
    this.startOtuEarlierDays = 0,
    this.startEsot = EsotDose.zero,
    this.startEsotRun,
    this.setpointLow,
    this.setpointHigh,
    this.setpointSwitchDepth,
    this.setpointSwitchOff = false,
    this.ascentSetpointStages,
    this.scrInjectionRate,
    this.scrVo2,
    this.pscrVo2,
    this.deviationDepthDelta,
    this.deviationTimeMinutes,
    this.turnPressureRule,
    this.turnPressureFraction,
    this.segments = const [],
    this.tanks = const [],
    this.equipmentIds = const [],
    this.gearProvenance = const [],
    this.plannedWeightKg,
    this.plannedWeightPlacement,
    this.mission,
    this.overhead,
  });

  /// Pure spec defaults (0.7 shallow, 1.3 below 10 m), the last resort for
  /// a caller with no access to the diver's CCR ppO2 Settings. An unset
  /// [setpointLow] / [setpointHigh] resolves through
  /// `PlanEngineConfig.setpointLowFor` / `setpointHighFor`, which carry the
  /// diver's Settings and default to these constants; there is deliberately
  /// no getter here that falls back to them directly, because one would
  /// skip the Settings (issue #2801).
  ///
  /// [specSetpointSwitchDepth] is the same last resort for the depth where
  /// the loop changes from the high to the low setpoint (10 m). An unset
  /// [setpointSwitchDepth] resolves through
  /// `PlanEngineConfig.setpointSwitchDepthFor`, which also honours
  /// [setpointSwitchOff] and the diver's Settings (issue #3793).
  static const double specSetpointLow = 0.7;
  static const double specSetpointHigh = 1.3;
  static const double specSetpointSwitchDepth = 10.0;

  /// Bottom SAC: explicit value, otherwise the 15 L/min spec default - the
  /// last resort for a caller with no diver Settings to hand (same reason
  /// as [specSetpointLow] above). A caller with a [PlanEngineConfig]
  /// resolved for this plan reads `config.sacBottom` instead, which already
  /// carries the diver's Settings default (issue #3552).
  double get sacBottomEffective => sacBottom ?? 15.0;

  /// Deco SAC: explicit value, otherwise the 15 L/min spec default - same
  /// last-resort caveat as [sacBottomEffective]; a config-aware caller
  /// reads `config.sacDeco` instead (issue #3552).
  double get sacDecoEffective => sacDeco ?? 15.0;

  /// Stressed (bailout/rock-bottom) SAC: explicit, otherwise 2.5x
  /// [sacBottomEffective] - same last-resort caveat; a config-aware caller
  /// reads `config.sacStressedFor(plan)` instead, which uses the diver's
  /// Settings stressed-SAC factor rather than the hardcoded 2.5 (issue
  /// #3552).
  double get sacStressedEffective => sacStressed ?? sacBottomEffective * 2.5;

  /// Deepest point across the user-authored segments (0 if none).
  ///
  /// Only targets need checking: every leg starts where the previous one
  /// finished, so a start depth is always some earlier segment's target.
  double get maxDepth {
    double deepest = 0;
    for (final segment in segments) {
      if (segment.targetDepth > deepest) deepest = segment.targetDepth;
    }
    return deepest;
  }

  DivePlan copyWith({
    String? id,
    String? name,
    String? notes,
    String? siteId,
    bool clearSiteId = false,
    String? diverId,
    bool clearDiverId = false,
    DateTime? createdAt,
    DateTime? updatedAt,
    PlanMode? mode,
    double? altitude,
    bool clearAltitude = false,
    WaterType? waterType,
    double? salinityPpt,
    DateTime? startDateTime,
    bool clearStartDateTime = false,
    bool clearWaterType = false,
    bool clearSalinityPpt = false,
    int? gfLow,
    bool clearGfLow = false,
    int? gfHigh,
    bool clearGfHigh = false,
    int? bailoutGfLow,
    bool clearBailoutGfLow = false,
    int? bailoutGfHigh,
    bool clearBailoutGfHigh = false,
    double? descentRate,
    bool clearDescentRate = false,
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
    int? gasSwitchStopSeconds,
    bool clearGasSwitchStopSeconds = false,
    AirBreakPolicy? airBreaks,
    bool clearAirBreaks = false,
    bool? airBreaksExplicitlyOff,
    Map<int, int>? stopMinimums,
    List<PlanAnnotation>? annotations,
    double? sacBottom,
    bool clearSacBottom = false,
    double? sacDeco,
    bool clearSacDeco = false,
    double? sacStressed,
    bool clearSacStressed = false,
    double? reservePressure,
    bool clearReservePressure = false,
    double? bailoutResidualPressure,
    bool clearBailoutResidualPressure = false,
    double? bailoutDemandMarginPercent,
    bool clearBailoutDemandMarginPercent = false,
    double? sacFactor,
    bool clearSacFactor = false,
    int? problemSolvingMinutes,
    bool clearProblemSolvingMinutes = false,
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
    Duration? surfaceInterval,
    bool clearSurfaceInterval = false,
    String? sourceDiveId,
    bool clearSourceDiveId = false,
    String? linkedDiveId,
    bool clearLinkedDiveId = false,
    double? startCns,
    double? startOtu,
    int? startOtuRunDays,
    double? startOtuRunPrior,
    double? startOtuEarlierDays,
    EsotDose? startEsot,
    EsotRun? startEsotRun,
    bool clearStartEsotRun = false,
    double? setpointLow,
    bool clearSetpointLow = false,
    double? setpointHigh,
    bool clearSetpointHigh = false,
    double? setpointSwitchDepth,
    bool clearSetpointSwitchDepth = false,
    bool? setpointSwitchOff,
    List<SetpointStage>? ascentSetpointStages,
    bool clearAscentSetpointStages = false,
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
    bool clearTurnPressureRule = false,
    double? turnPressureFraction,
    bool clearTurnPressureFraction = false,
    List<PlanSegment>? segments,
    List<DiveTank>? tanks,
    List<String>? equipmentIds,
    List<GearProvenance>? gearProvenance,
    double? plannedWeightKg,
    bool clearPlannedWeight = false,
    Map<String, double>? plannedWeightPlacement,
    DpvMission? mission,
    bool clearMission = false,
    PlanOverhead? overhead,
    bool clearOverhead = false,
  }) {
    return DivePlan(
      id: id ?? this.id,
      name: name ?? this.name,
      notes: notes ?? this.notes,
      siteId: clearSiteId ? null : (siteId ?? this.siteId),
      diverId: clearDiverId ? null : (diverId ?? this.diverId),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      mode: mode ?? this.mode,
      altitude: clearAltitude ? null : (altitude ?? this.altitude),
      startDateTime: clearStartDateTime
          ? null
          : (startDateTime ?? this.startDateTime),
      waterType: clearWaterType ? null : (waterType ?? this.waterType),
      salinityPpt: clearSalinityPpt ? null : (salinityPpt ?? this.salinityPpt),
      gfLow: clearGfLow ? null : (gfLow ?? this.gfLow),
      gfHigh: clearGfHigh ? null : (gfHigh ?? this.gfHigh),
      bailoutGfLow: clearBailoutGfLow
          ? null
          : (bailoutGfLow ?? this.bailoutGfLow),
      bailoutGfHigh: clearBailoutGfHigh
          ? null
          : (bailoutGfHigh ?? this.bailoutGfHigh),
      descentRate: clearDescentRate ? null : (descentRate ?? this.descentRate),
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
      gasSwitchStopSeconds: clearGasSwitchStopSeconds
          ? null
          : (gasSwitchStopSeconds ?? this.gasSwitchStopSeconds),
      airBreaks: clearAirBreaks ? null : (airBreaks ?? this.airBreaks),
      airBreaksExplicitlyOff:
          airBreaksExplicitlyOff ?? this.airBreaksExplicitlyOff,
      stopMinimums: stopMinimums ?? this.stopMinimums,
      annotations: annotations ?? this.annotations,
      sacBottom: clearSacBottom ? null : (sacBottom ?? this.sacBottom),
      sacDeco: clearSacDeco ? null : (sacDeco ?? this.sacDeco),
      sacStressed: clearSacStressed ? null : (sacStressed ?? this.sacStressed),
      reservePressure: clearReservePressure
          ? null
          : (reservePressure ?? this.reservePressure),
      bailoutResidualPressure: clearBailoutResidualPressure
          ? null
          : (bailoutResidualPressure ?? this.bailoutResidualPressure),
      bailoutDemandMarginPercent: clearBailoutDemandMarginPercent
          ? null
          : (bailoutDemandMarginPercent ?? this.bailoutDemandMarginPercent),
      sacFactor: clearSacFactor ? null : (sacFactor ?? this.sacFactor),
      problemSolvingMinutes: clearProblemSolvingMinutes
          ? null
          : (problemSolvingMinutes ?? this.problemSolvingMinutes),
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
      surfaceInterval: clearSurfaceInterval
          ? null
          : (surfaceInterval ?? this.surfaceInterval),
      sourceDiveId: clearSourceDiveId
          ? null
          : (sourceDiveId ?? this.sourceDiveId),
      linkedDiveId: clearLinkedDiveId
          ? null
          : (linkedDiveId ?? this.linkedDiveId),
      startCns: startCns ?? this.startCns,
      startOtu: startOtu ?? this.startOtu,
      startOtuRunDays: startOtuRunDays ?? this.startOtuRunDays,
      startOtuRunPrior: startOtuRunPrior ?? this.startOtuRunPrior,
      startOtuEarlierDays: startOtuEarlierDays ?? this.startOtuEarlierDays,
      startEsot: startEsot ?? this.startEsot,
      startEsotRun: clearStartEsotRun
          ? null
          : (startEsotRun ?? this.startEsotRun),
      setpointLow: clearSetpointLow ? null : (setpointLow ?? this.setpointLow),
      setpointHigh: clearSetpointHigh
          ? null
          : (setpointHigh ?? this.setpointHigh),
      setpointSwitchDepth: clearSetpointSwitchDepth
          ? null
          : (setpointSwitchDepth ?? this.setpointSwitchDepth),
      setpointSwitchOff: setpointSwitchOff ?? this.setpointSwitchOff,
      ascentSetpointStages: clearAscentSetpointStages
          ? null
          : (ascentSetpointStages ?? this.ascentSetpointStages),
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
      turnPressureFraction: clearTurnPressureFraction
          ? null
          : (turnPressureFraction ?? this.turnPressureFraction),
      segments: segments ?? this.segments,
      tanks: tanks ?? this.tanks,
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
    );
  }

  @override
  List<Object?> get props => [
    id,
    name,
    notes,
    siteId,
    diverId,
    createdAt,
    updatedAt,
    mode,
    altitude,
    waterType,
    salinityPpt,
    startDateTime,
    gfLow,
    gfHigh,
    bailoutGfLow,
    bailoutGfHigh,
    descentRate,
    ascentRate,
    intermediateAscentRate,
    shallowAscentRate,
    finalAscentRate,
    lastStopDepth,
    gasSwitchStopSeconds,
    airBreaks?.o2Seconds,
    airBreaks?.breakSeconds,
    airBreaksExplicitlyOff,
    stopMinimums,
    annotations,
    sacBottom,
    sacDeco,
    sacStressed,
    reservePressure,
    bailoutResidualPressure,
    bailoutDemandMarginPercent,
    sacFactor,
    problemSolvingMinutes,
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
    surfaceInterval,
    sourceDiveId,
    linkedDiveId,
    startCns,
    startOtu,
    startOtuRunDays,
    startOtuRunPrior,
    startOtuEarlierDays,
    startEsot,
    startEsotRun,
    setpointLow,
    setpointHigh,
    setpointSwitchDepth,
    setpointSwitchOff,
    ascentSetpointStages,
    scrInjectionRate,
    scrVo2,
    pscrVo2,
    deviationDepthDelta,
    deviationTimeMinutes,
    turnPressureRule,
    turnPressureFraction,
    segments,
    tanks,
    equipmentIds,
    gearProvenance,
    plannedWeightKg,
    plannedWeightPlacement,
    mission,
    overhead,
  ];
}

/// Lightweight row for the saved-plans list (denormalized summary columns —
/// no engine run per row).
class DivePlanSummary extends Equatable {
  final String id;
  final String name;
  final DateTime updatedAt;
  final double? maxDepth;
  final int? runtimeSeconds;
  final int? ttsSeconds;

  /// The runtime its own table prints, in minutes (#5240); null if saved
  /// before v411. Show [listedRuntimeMinutes].
  final int? printedRuntimeMinutes;
  final PlanMode mode;

  /// The dive this plan is linked to (issue #4003), and what the saved plans
  /// list needs to say so without loading it.
  final String? linkedDiveId;
  final int? linkedDiveNumber;
  final bool linkedDiveIsPlanned;
  final DateTime? linkedDiveDate;

  /// False when [linkedDiveId] names a dive no longer in the log, deleted on
  /// another device since: a link to nothing, neither planned nor dived.
  final bool linkedDiveExists;

  /// The saved series this dive is in (issue #3565), its place there and its
  /// own name; null for an ordinary plan.
  final String? seriesId;
  final int? seriesIndex;
  final String? diveName;

  const DivePlanSummary({
    required this.id,
    required this.name,
    required this.updatedAt,
    this.maxDepth,
    this.runtimeSeconds,
    this.ttsSeconds,
    this.printedRuntimeMinutes,
    this.mode = PlanMode.oc,
    this.linkedDiveId,
    this.linkedDiveNumber,
    this.linkedDiveIsPlanned = false,
    this.linkedDiveDate,
    this.linkedDiveExists = true,
    this.seriesId,
    this.seriesIndex,
    this.diveName,
  });

  /// The runtime a list shows, in minutes: [printedRuntimeMinutes], else the
  /// total as one line from the surface; null with no summary.
  int? get listedRuntimeMinutes =>
      printedRuntimeMinutes ??
      switch (runtimeSeconds) {
        final seconds? => printedPlanRuntimeMinutes(seconds),
        null => null,
      };

  @override
  List<Object?> get props => [
    id,
    name,
    updatedAt,
    maxDepth,
    runtimeSeconds,
    ttsSeconds,
    printedRuntimeMinutes,
    mode,
    linkedDiveId,
    linkedDiveNumber,
    linkedDiveIsPlanned,
    linkedDiveDate,
    linkedDiveExists,
    seriesId,
    seriesIndex,
    diveName,
  ];
}
