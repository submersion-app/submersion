import 'package:equatable/equatable.dart';

import 'package:submersion/core/deco/deco_model.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_tank.dart'
    show GasMix;
import 'package:submersion/features/dive_log/domain/services/deco_zone_entry.dart';
import 'package:submersion/features/planner/domain/entities/plan_tissue_profile.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_calculator.dart';

/// Severity of a computed plan issue, ordered least to most severe.
enum PlanIssueSeverity { info, warning, alert, critical }

/// What went wrong (or deserves attention) in a computed plan.
enum PlanIssueType {
  ppO2High,
  ppO2Critical,
  hypoxicGas,
  endExceeded,
  gasDensityHigh,
  gasDensityCritical,
  cnsWarning,
  cnsCritical,
  otuHigh,

  /// ESOT (DMAC 35) since the last 12 h rest over the cap for the dive's day
  /// in its run of diving days (#5254).
  esotHigh,

  /// The run of diving days past what DMAC 35 Table 2 allows: over the days
  /// its highest daily ESOT allows (a warning), or past the 7 days the table
  /// covers (an info note) (#5254).
  esotRun,
  gasReserveViolation,
  gasOut,

  /// A bailout cylinder the worst-case bailout leaves below the plan's
  /// reserve (#5425). [PlanIssue.value] is the pressure left and
  /// [PlanIssue.threshold] the reserve, both in bar; [PlanIssue.atRuntime]
  /// the worst-case instant the loop is assumed to fail at.
  bailoutReserveViolation,

  /// A bailout cylinder the worst-case bailout breathes dry (#5425).
  /// [PlanIssue.value] is the shortfall as a negative pressure, in bar.
  bailoutGasOut,
  ndlExceededNoDecoGas,
  noBailoutCarried,

  /// A loop plan goes deeper than the MOD of every bailout gas it carries
  /// (#3961). [PlanIssue.value] is the plan's deepest point and
  /// [PlanIssue.threshold] the deepest MOD carried, both in meters.
  noEligibleBailoutGas,

  /// A loop plan's bailout gases stop being breathable on the way up (#4008).
  /// [PlanIssue.atDepth] is where, and [PlanIssue.value] the inspired ppO2
  /// there, in bar.
  bailoutGasHypoxic,

  /// A constant mass flow SCR loop whose injection rate cannot sustain it at
  /// the plan's VO2 on a supply (#4660): at or below VO2, or carrying less O2
  /// than the diver uses. [PlanIssue.value] is the injection rate and
  /// [PlanIssue.threshold] the least flow with a steady state on that supply,
  /// both surface L/min; [PlanIssue.tankId] is the supply.
  scrFlowTooLow,

  /// A back gas leaves the bottom with enough for an emergency ascent but
  /// not for the problem-solving time as well (#4475). [PlanIssue.value] is
  /// the pressure as the diver leaves the bottom and [PlanIssue.threshold]
  /// the full rock-bottom minimum, both in bar.
  minGasViolation,

  /// A back gas leaves the bottom with less than an emergency ascent needs,
  /// even with no problem-solving time (#4475). [PlanIssue.value] is the
  /// pressure as the diver leaves the bottom and [PlanIssue.threshold] the
  /// ascent-only minimum, both in bar.
  minGasAscentViolation,

  /// A back gas whose rock-bottom minimum is at or above its fill, so no
  /// gas is usable before the turn (#3741). [PlanIssue.value] is the
  /// minimum gas and [PlanIssue.threshold] the start pressure, both in bar.
  noUsableGas,
  diluentModExceeded,

  /// Advisory only: a CCR bailout transition breaks the shared rule-of-fifths
  /// check.
  icdRuleOfFifths,

  /// A CCR ascent setpoint stage the loop cannot hold where it is breathed
  /// (#5923): above the most the loop reaches there (pure O2 at that depth,
  /// less water vapour), or below what the diluent alone gives. A warning
  /// at the deepest point the stage is in force; a note when it is held
  /// there but not up to the next stage or the last stop. [PlanIssue.
  /// atDepth] is the depth checked, [PlanIssue.value] the setpoint and
  /// [PlanIssue.threshold] the bound it passes, in bar.
  setpointStageUnreachable,

  /// An authored segment takes the diver shallower than the deco ceiling,
  /// skipping stops the plan still owes (#3354). Unlike the limit-exceeded
  /// types, [PlanIssue.value] is the ceiling (the depth the diver had to
  /// stay at) and [PlanIssue.threshold] the depth they were actually at, so
  /// grouping by the highest value keeps the deepest ceiling.
  ceilingViolated,

  /// A dive of a series after too short a surface interval (issue #3565).
  /// [PlanIssue.value] is the interval and [PlanIssue.threshold] the limit,
  /// both in minutes.
  shortSurfaceInterval,

  /// A dive of a series whose start falls before the dive before it ends.
  /// [PlanIssue.value] is the overlap in minutes.
  startsBeforePreviousEnds,

  /// A dive of a series that starts with a deco obligation left from the dive
  /// before it.
  startsOwingDeco,

  /// A dive of a series deeper than the one before it. [PlanIssue.value] is
  /// its depth and [PlanIssue.threshold] the previous dive's, in meters.
  reverseProfile,

  /// An overhead plan's worst case (issue #5534): at some point up to the
  /// turn a diver cannot get themselves and a partner out at the stressed
  /// rate. [PlanIssue.value] is the gas above the floor there and
  /// [PlanIssue.threshold] the gas needed, both surface litres.
  overheadShortfall,

  /// An overhead plan whose way in goes on past the point the team turns by
  /// rule. [PlanIssue.value] is the way in and [PlanIssue.threshold] the
  /// turn, both in minutes.
  overheadPastTurn,

  /// An overhead plan with a current as fast as the team pace or faster, so
  /// the team cannot make way.
  overheadBlockedByCurrent,

  /// An overhead plan whose worst case leaves the active diver too little
  /// back gas for the ascent after the exit (D10). [PlanIssue.value] is the
  /// gas left and [PlanIssue.threshold] the ascent's need, surface litres.
  overheadAscentNotCovered;

  /// Whether a lower [PlanIssue.value] is the worse one: a pressure left in
  /// a cylinder, a hypoxic ppO2 or a short surface interval. Every other
  /// value is a limit passed, worse the higher it is.
  bool get lowerValueIsWorse => switch (this) {
    hypoxicGas ||
    bailoutGasHypoxic ||
    gasReserveViolation ||
    gasOut ||
    bailoutReserveViolation ||
    bailoutGasOut ||
    minGasViolation ||
    minGasAscentViolation ||
    overheadShortfall ||
    overheadAscentNotCovered ||
    shortSurfaceInterval => true,
    _ => false,
  };

  /// Whether the issue's grouped row is the one with the highest
  /// [PlanIssue.threshold] rather than the worst [PlanIssue.value]: every SCR
  /// flow issue carries the plan's one injection rate as its value, and the
  /// row must name the supply needing the most flow (issue #4660).
  bool get ranksByThreshold => this == scrFlowTooLow;

  /// Critical, yet the plan as computed still reaches the surface: a margin
  /// held back for an emergency is short, not the dive itself (#4475).
  bool get isMarginShortfall => this == minGasAscentViolation;
}

/// Someone a [PlanIssue] names (issue #5534): the diver the plan is for, or
/// a buddy on an overhead plan's team, by [name], or by [number] when they
/// have none, as the plan's other views name them.
class PlanIssuePerson extends Equatable {
  /// The diver the plan is for.
  const PlanIssuePerson.planDiver() : name = '', number = 0;

  /// A buddy, [name] as entered (it may be empty) and [number] their place
  /// on the team, from 1.
  const PlanIssuePerson.buddy({required this.name, required this.number});

  final String name;

  /// 0 for the diver the plan is for.
  final int number;

  bool get isPlanDiver => number == 0;

  @override
  List<Object?> get props => [name, number];
}

/// One issue found while computing a plan.
class PlanIssue extends Equatable {
  final PlanIssueType type;
  final PlanIssueSeverity severity;
  final String message;

  /// Elapsed dive time, in seconds, at which the issue first starts: where
  /// a limit is first passed, a running total first reaches its threshold or
  /// a cylinder first drops below its limit. The chart marks the issue here
  /// (#3738). 0 when the dive starts with it, as a repetitive dive can; null
  /// for an issue with no single moment, such as a missing deco gas.
  final int? atRuntime;

  /// The depth the issue's message names, such as the deepest point of the
  /// leg a limit is passed on. Not necessarily the depth at [atRuntime].
  final double? atDepth;
  final String? segmentId;

  /// The cylinder a gas issue is about.
  final String? tankId;

  /// The gas in [tankId], where the warning must name it to be acted on:
  /// the supply an SCR flow issue is about (#4660).
  final GasMix? gasMix;

  /// The gas breathed immediately before an ICD switch, when the issue is
  /// about a transition rather than one tank.
  final GasMix? fromGasMix;

  /// The helium percentage decrease across an ICD switch.
  final double? icdHeliumDecreasePercent;

  /// Whether this advisory describes the separate worst-case bailout schedule.
  final bool isBailout;
  final double? value;
  final double? threshold;

  /// The people the issue is about, where the message must name them to be
  /// acted on: the donor and partner of an overhead shortfall.
  final List<PlanIssuePerson> people;

  const PlanIssue({
    required this.type,
    required this.severity,
    required this.message,
    this.atRuntime,
    this.atDepth,
    this.segmentId,
    this.tankId,
    this.gasMix,
    this.fromGasMix,
    this.icdHeliumDecreasePercent,
    this.isBailout = false,
    this.value,
    this.threshold,
    this.people = const [],
  });

  @override
  List<Object?> get props => [
    type,
    severity,
    message,
    atRuntime,
    atDepth,
    segmentId,
    tankId,
    gasMix,
    fromGasMix,
    icdHeliumDecreasePercent,
    isBailout,
    value,
    threshold,
    people,
  ];
}

/// A computed decompression stop with its gas and arrival time.
class PlanStop extends Equatable {
  final double depthMeters;
  final int durationSeconds;
  final int airBreakSeconds;

  /// The stop's cylinder mix, O2 fraction. On a loop this is the diluent or
  /// supply gas, not what the diver inspires.
  final double gasFO2;

  /// The stop's cylinder mix, He fraction. On a loop this is the diluent or
  /// supply gas, not what the diver inspires.
  final double gasFHe;
  final String? tankId;

  /// The cylinder [airBreakSeconds] are breathed from, or null on a stop with
  /// no air break.
  final String? airBreakTankId;
  final int arrivalRuntimeSeconds;

  /// Whether the stop is held only for the gas switch made here, with no
  /// decompression owed at its depth (issue #4160). See
  /// `DecoStop.isGasSwitchOnly`.
  final bool isGasSwitchOnly;

  const PlanStop({
    required this.depthMeters,
    required this.durationSeconds,
    this.airBreakSeconds = 0,
    required this.gasFO2,
    required this.gasFHe,
    this.tankId,
    this.airBreakTankId,
    required this.arrivalRuntimeSeconds,
    this.isGasSwitchOnly = false,
  });

  @override
  List<Object?> get props => [
    depthMeters,
    durationSeconds,
    airBreakSeconds,
    gasFO2,
    gasFHe,
    tankId,
    airBreakTankId,
    arrivalRuntimeSeconds,
    isGasSwitchOnly,
  ];
}

/// Deco/exposure state at the end of one user-authored segment.
class SegmentOutcome extends Equatable {
  final String segmentId;
  final int startRuntime;
  final int endRuntime;
  final int ndlAtEnd;
  final double ceilingAtEnd;
  final int ttsAtEnd;
  final double cns;
  final double otu;
  final double maxPpO2;

  const SegmentOutcome({
    required this.segmentId,
    required this.startRuntime,
    required this.endRuntime,
    required this.ndlAtEnd,
    required this.ceilingAtEnd,
    required this.ttsAtEnd,
    required this.cns,
    required this.otu,
    required this.maxPpO2,
  });

  bool get inDeco => ndlAtEnd < 0;

  @override
  List<Object?> get props => [
    segmentId,
    startRuntime,
    endRuntime,
    ndlAtEnd,
    ceilingAtEnd,
    ttsAtEnd,
    cns,
    otu,
    maxPpO2,
  ];
}

/// Why a back-gas cylinder's turn pressure or minimum gas could not be
/// worked out, so the results can name the missing input instead of
/// leaving the figure blank (#3603).
enum PlanGasLimitGap {
  /// The cylinder has no start pressure to measure from.
  noStartPressure,

  /// The cylinder has no size, so a volume of gas cannot be read as bar.
  noVolume,

  /// No turn-pressure rule applies: the plan's rule and the diver's default
  /// are both unset, or the rule is None.
  noTurnRule,
}

/// Per-tank consumption result.
class PlanTankUsage extends Equatable {
  final String tankId;
  final double litersUsed;

  /// Surface liters in the cylinder at the start of the plan; null when the
  /// tank has no size or start pressure.
  final double? totalLiters;
  final double? remainingPressure;

  /// Fill pressure at the start of the plan, in bar.
  final double? startPressure;
  final double percentUsed;
  final bool reserveViolation;

  /// Turn pressure per the plan's turn-pressure rule (bottom tanks only).
  final double? turnPressureBar;

  /// Rock-bottom minimum gas for a stressed shared ascent (bottom tanks):
  /// the problem-solving time at depth plus the ascent.
  final double? minGasBar;

  /// The ascent share of [minGasBar] alone, with no problem-solving time
  /// (#4475): leaving the bottom under it is critical, between it and
  /// [minGasBar] a warning.
  final double? minGasAscentBar;

  /// Pressure in the cylinder as the diver last leaves the plan's deepest
  /// point, which is what minimum gas is checked against (#4475); null
  /// without a start pressure or on a closed-circuit plan. A semi-closed
  /// plan breathes its cylinders directly, so it has one.
  final double? bottomEndPressure;

  /// Surface liters the problem-solving time at the deepest point would
  /// draw from this cylinder (#4475), at the stressed SAC, shared with a
  /// buddy on an open-circuit plan only (#5628).
  /// Not part of [litersUsed]: the dive does not always spend it. 0 on
  /// every cylinder but the one the bottom is breathed from.
  final double problemSolvingLiters;

  /// [problemSolvingLiters] as bar in this cylinder; null when there is
  /// none.
  final double? problemSolvingPressure;

  /// Why [turnPressureBar] is null on a cylinder it applies to; null when
  /// it was computed or when the cylinder is not one turn pressure is for.
  final PlanGasLimitGap? turnPressureGap;

  /// Why [minGasBar] is null on a cylinder it applies to; null when it was
  /// computed or when the cylinder is not one minimum gas is for.
  final PlanGasLimitGap? minGasGap;

  const PlanTankUsage({
    required this.tankId,
    required this.litersUsed,
    this.totalLiters,
    this.remainingPressure,
    this.startPressure,
    required this.percentUsed,
    this.reserveViolation = false,
    this.turnPressureBar,
    this.minGasBar,
    this.turnPressureGap,
    this.minGasGap,
    this.minGasAscentBar,
    this.bottomEndPressure,
    this.problemSolvingLiters = 0,
    this.problemSolvingPressure,
  });

  /// Pressure consumed, in bar; null when start or remaining is unknown.
  double? get usedPressure {
    final start = startPressure;
    final remaining = remainingPressure;
    if (start == null || remaining == null) return null;
    final used = start - remaining;
    if (used < 0) return 0;
    if (used > start) return start;
    return used;
  }

  /// This usage on an overhead plan's back gas (issue #5534): [turnBar] is
  /// the team turn pressure, which replaces the single-diver value (D12),
  /// and minimum gas, which assumes a direct ascent, does not apply (D5). A
  /// null [turnBar] keeps the reason the turn is missing.
  PlanTankUsage withOverheadTurn(double? turnBar) => PlanTankUsage(
    tankId: tankId,
    litersUsed: litersUsed,
    totalLiters: totalLiters,
    remainingPressure: remainingPressure,
    startPressure: startPressure,
    percentUsed: percentUsed,
    reserveViolation: reserveViolation,
    turnPressureBar: turnBar,
    turnPressureGap: turnBar == null ? turnPressureGap : null,
    bottomEndPressure: bottomEndPressure,
    problemSolvingLiters: problemSolvingLiters,
    problemSolvingPressure: problemSolvingPressure,
  );

  /// Surface liters left at the end of the plan. Negative when [litersUsed]
  /// exceeds [totalLiters] -- the cylinder is asked for more than it holds,
  /// and the shortfall is exactly as informative as the surplus a diver
  /// reads on an ordinary line (#3190).
  double? get remainingLiters {
    final total = totalLiters;
    if (total == null) return null;
    return total - litersUsed;
  }

  @override
  List<Object?> get props => [
    tankId,
    litersUsed,
    totalLiters,
    remainingPressure,
    startPressure,
    percentUsed,
    reserveViolation,
    turnPressureBar,
    minGasBar,
    turnPressureGap,
    minGasGap,
    minGasAscentBar,
    bottomEndPressure,
    problemSolvingLiters,
    problemSolvingPressure,
  ];
}

/// What a line of the dive plan table describes.
enum PlanScheduleRowKind {
  /// Going deeper: an authored descent.
  descent,

  /// Holding depth while the dive is still working: the bottom.
  level,

  /// Going shallower: an authored ascent, the computed leg to the first stop,
  /// or the final leg to the surface. Travel between two computed stops has
  /// no line of its own (see [PlanScheduleRow.foldedTravel]).
  ascent,

  /// Holding depth on the way up: an authored or computed stop.
  stop,
}

/// A stretch of ascent travel with no line of its own in the plan table: the
/// time is still breathed, so whatever charges gas per row reads it from here
/// (see [PlanScheduleRow.foldedTravel]).
class PlanFoldedTravel extends Equatable {
  final double fromDepthMeters;
  final double toDepthMeters;
  final int seconds;

  /// The cylinder breathed across this stretch, which is not always the one
  /// on the row: a leg into a switch stop is still on the gas it left.
  final String? tankId;

  const PlanFoldedTravel({
    required this.fromDepthMeters,
    required this.toDepthMeters,
    required this.seconds,
    required this.tankId,
  });

  @override
  List<Object?> get props => [fromDepthMeters, toDepthMeters, seconds, tankId];
}

/// One line of the dive plan table, the way a slate reads it, so a diver can
/// follow the plan against a watch: leave the bottom, reach 21 m by minute
/// 38, hold until 39, and so on. Authored legs come first, then the computed
/// ascent: the leg to the first stop, every stop, and the leg to the surface.
///
/// The lines are what a diver reads, not the whole dive: travel between stops
/// folds into the stop it leads to, so anything measuring the dive from them
/// has to read [foldedTravel] too (#3927).
class PlanScheduleRow extends Equatable {
  final PlanScheduleRowKind kind;

  /// Depth at the END of the line: where a travel leg arrives, or the depth
  /// a stop or level holds.
  final double depthMeters;
  final int durationSeconds;

  /// Elapsed dive time at the END of the line, in seconds.
  final int runtimeSeconds;
  final double gasFO2;
  final double gasFHe;
  final String? tankId;

  /// True on the first line and wherever the breathed gas differs from the
  /// line before, which is what the table highlights: a diver scans for the
  /// switches, not for the gas repeated on every line.
  final bool gasSwitch;

  /// True on a line where a CCR loop changes setpoint (the switch by depth,
  /// or an ascent setpoint stage, #5923), which the table highlights the way
  /// it does a gas switch.
  final bool setpointChange;
  final int airBreakSeconds;

  /// The cylinder [airBreakSeconds] are breathed from, or null on a line with
  /// no air break. The rest of the line's time is on [tankId].
  final String? airBreakTankId;

  /// Partial pressure of O2 actually inspired on this line, bar. For a loop
  /// mode (CCR/SCR/PSCR) this is the loop's real inspired ppO2 -- the
  /// setpoint for CCR -- not ambient x the carried gas's own O2 fraction,
  /// which on a loop is a different (usually lower) number.
  final double ppO2;

  /// The highest inspired ppO2 anywhere on this line, its [foldedTravel]
  /// included, bar. [ppO2] is read at one depth, and a loop whose setpoint an
  /// ascent stage raises on the way up peaks above it (#5923).
  ///
  /// Filled on the plan engine's schedule. A bailout table's rows leave it at
  /// their [ppO2].
  final double peakPpO2;

  /// Equivalent Narcotic Depth at this line's depth, metres, from [gasFO2]/
  /// [gasFHe] via [GasMix.end] -- the same calculation and convention the
  /// endExceeded plan issue already uses.
  final double endMeters;

  /// The travel between stops leading into this line, deepest stretch first
  /// and split wherever the gas changes. The table folds it into this line's
  /// runtime rather than printing it (#3138), so [durationSeconds] leaves it
  /// out: [durationSeconds] alone does not add up to the dive's runtime.
  ///
  /// Filled on the plan engine's schedule. A bailout table folds its travel
  /// the same way but charges it as it builds the table, so its rows leave
  /// this empty.
  final List<PlanFoldedTravel> foldedTravel;

  const PlanScheduleRow({
    required this.kind,
    required this.depthMeters,
    required this.durationSeconds,
    required this.runtimeSeconds,
    required this.gasFO2,
    required this.gasFHe,
    this.tankId,
    this.gasSwitch = false,
    this.setpointChange = false,
    this.airBreakSeconds = 0,
    this.airBreakTankId,
    this.ppO2 = 0.0,
    double? peakPpO2,
    this.endMeters = 0.0,
    this.foldedTravel = const [],
  }) : peakPpO2 = peakPpO2 ?? ppO2;

  /// Elapsed dive time when this line BEGINS, in seconds.
  int get startRuntimeSeconds => runtimeSeconds - durationSeconds;

  @override
  List<Object?> get props => [
    kind,
    depthMeters,
    durationSeconds,
    runtimeSeconds,
    gasFO2,
    gasFHe,
    tankId,
    gasSwitch,
    setpointChange,
    airBreakSeconds,
    airBreakTankId,
    ppO2,
    peakPpO2,
    endMeters,
    foldedTravel,
  ];
}

/// A moment a CCR plan's loop changes setpoint (#6017): at [seconds] of run
/// time and [depthMeters], from then on [setpointBar]. [leg] is the index of
/// the authored leg it is on, inserted stops counted, and null on the
/// computed ascent: a leg of zero minutes shares its moment with the next
/// one, so the time alone cannot tell them apart.
typedef PlanSetpointChange = ({
  double seconds,
  double depthMeters,
  double setpointBar,
  int? leg,
});

/// Everything the PlanEngine computes from a DivePlan.
class PlanOutcome {
  /// Total runtime: user segments + travel + stops.
  final int runtimeSeconds;
  final double maxDepth;

  /// NDL (seconds, -1 = in deco) at the deepest authored leg.
  final int ndlAtBottom;

  /// Time to surface in seconds from the end of the last authored segment:
  /// travel to the first stop, every stop, the travel between them and the
  /// final ascent. Always equals [runtimeSeconds] minus the authored
  /// runtime, so it can never disagree with the printed schedule.
  final int ttsAtBottom;

  final List<PlanStop> stops;

  /// The whole dive as table lines: authored legs, then every computed
  /// travel leg and stop, ending with the leg to the surface. Empty when the
  /// plan has no segments.
  final List<PlanScheduleRow> schedule;
  final List<SegmentOutcome> segmentOutcomes;
  final List<PlanTankUsage> tankUsages;
  final double cnsEnd;
  final double otuTotal;

  /// ESOT (DMAC 35) at the surface: the dose carried in plus this dive's.
  final double esotTotal;

  /// Severity-sorted, most severe first.
  final List<PlanIssue> issues;

  /// Tissue state at the end of the user-authored segments (before the
  /// computed ascent), plus the per-segment timeline for scrubbing.
  final BuhlmannState endTissue;
  final List<(int runtimeSeconds, BuhlmannState state)> tissueTimeline;

  /// Tissue state on reaching the surface: [endTissue] carried through the
  /// computed ascent, its stops and their air breaks. What a later dive of a
  /// series starts from.
  final BuhlmannState surfacedTissue;
  final PlanTissueProfile? tissueProfile;

  /// The deco ceiling sampled at a fixed 30-second interval (see
  /// `PlanEngine.ceilingSampleSeconds`) across the whole dive (user segments
  /// plus the computed ascent and stops), so the chart can draw it as the
  /// continuous rise-then-fall curve it actually is instead of jumping
  /// straight from one stop's own depth to the next.
  ///
  /// The trace always ends clear of the surface: the last sample is below
  /// the chart's clear-ceiling epsilon, so the shaded no-go band closes
  /// instead of trailing along the surface for the rest of the dive.
  final List<(int runtimeSeconds, double ceilingMeters)> ceilingTrace;

  /// The deco zone at the moments of [ceilingTrace] (issue #5275). Empty when
  /// the plan never owes deco.
  final List<DecoZoneSample> decoZoneTrace;

  /// When the final ascent starts; null when that is not known.
  final int? ascentStartSeconds;

  /// Every change of the CCR setpoint, in dive order (#6017): at the switch
  /// depth, going down and coming up, and where a leg sets its own. Empty
  /// off the loop and with the switch off.
  final List<PlanSetpointChange> setpointChanges;

  const PlanOutcome({
    required this.runtimeSeconds,
    required this.maxDepth,
    required this.ndlAtBottom,
    required this.ttsAtBottom,
    required this.stops,
    this.schedule = const [],
    required this.segmentOutcomes,
    required this.tankUsages,
    required this.cnsEnd,
    required this.otuTotal,
    this.esotTotal = 0,
    required this.issues,
    required this.endTissue,
    required this.tissueTimeline,
    required this.surfacedTissue,
    this.tissueProfile,
    required this.ceilingTrace,
    this.decoZoneTrace = const [],
    this.ascentStartSeconds,
    this.authoredDecoSeconds = 0,
    this.overhead,
    this.setpointChanges = const [],
  });

  /// The overhead calculation of an overhead plan (issue #5534); null for
  /// any other plan.
  final OverheadOutcome? overhead;

  /// Where the ascent enters the deco zone, or null without deco.
  DecoZoneEntry? get decoZoneEntry =>
      decoZoneEntryOf(decoZoneTrace, ascentStartSeconds: ascentStartSeconds);

  double? get decoZoneEntryMeters => decoZoneEntry?.depthMeters;

  /// This outcome with [extra] issues joined to its own, most severe first.
  PlanOutcome withIssues(List<PlanIssue> extra) {
    if (extra.isEmpty) return this;
    final merged = [...issues, ...extra]
      ..sort((a, b) => b.severity.index.compareTo(a.severity.index));
    return copyWith(issues: merged);
  }

  /// This outcome with the given parts replaced. [issues] is taken as given:
  /// keep it sorted most severe first.
  PlanOutcome copyWith({
    List<PlanScheduleRow>? schedule,
    List<PlanTankUsage>? tankUsages,
    List<PlanIssue>? issues,
    OverheadOutcome? overhead,
  }) => PlanOutcome(
    runtimeSeconds: runtimeSeconds,
    maxDepth: maxDepth,
    ndlAtBottom: ndlAtBottom,
    ttsAtBottom: ttsAtBottom,
    stops: stops,
    schedule: schedule ?? this.schedule,
    segmentOutcomes: segmentOutcomes,
    tankUsages: tankUsages ?? this.tankUsages,
    cnsEnd: cnsEnd,
    otuTotal: otuTotal,
    esotTotal: esotTotal,
    issues: issues ?? this.issues,
    endTissue: endTissue,
    tissueTimeline: tissueTimeline,
    surfacedTissue: surfacedTissue,
    tissueProfile: tissueProfile,
    ceilingTrace: ceilingTrace,
    decoZoneTrace: decoZoneTrace,
    ascentStartSeconds: ascentStartSeconds,
    authoredDecoSeconds: authoredDecoSeconds,
    overhead: overhead ?? this.overhead,
    setpointChanges: setpointChanges,
  );

  /// Time spent on stops the diver authored as segments (a stop leg in the
  /// resolved chain), as opposed to the [stops] the engine scheduled after
  /// the last segment.
  final int authoredDecoSeconds;

  /// No critical issue present.
  bool get isDiveable =>
      !issues.any((i) => i.severity == PlanIssueSeverity.critical);

  /// Whether the computed ascent owes any decompression. A stop held only to
  /// switch gas ([PlanStop.isGasSwitchOnly], issue #4160) is not one, so a
  /// no-deco dive that pauses at its gas switches still reads as no-deco.
  bool get owesDecompression => stops.any((s) => !s.isGasSwitchOnly);

  /// Time on decompression stops, authored and computed. Switch-only stops
  /// are left out: nothing is owed while they are held.
  int get totalDecoSeconds =>
      authoredDecoSeconds +
      stops
          .where((s) => !s.isGasSwitchOnly)
          .fold(0, (sum, s) => sum + s.durationSeconds);
}
