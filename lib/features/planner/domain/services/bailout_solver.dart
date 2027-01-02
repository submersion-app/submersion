import 'dart:math' as math;

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/deco/ascent/ascent_gas_plan.dart';
import 'package:submersion/core/deco/ascent/ascent_travel_spans.dart';
import 'package:submersion/core/deco/deco_model.dart';
import 'package:submersion/core/deco/entities/breathing_config.dart';
import 'package:submersion/core/deco/o2_toxicity_calculator.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/core/deco/schedule_policy.dart';
import 'package:submersion/core/utils/gas_compressibility.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/deco_zone_entry.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/entities/plan_tissue_profile.dart';
import 'package:submersion/features/planner/domain/entities/segment_phase.dart';
import 'package:submersion/features/planner/domain/services/air_break_runs.dart';
import 'package:submersion/features/planner/domain/services/bailout_cns.dart';
import 'package:submersion/features/planner/domain/services/bailout_reserve.dart';
import 'package:submersion/features/planner/domain/services/bailout_rmv_phases.dart';
import 'package:submersion/features/planner/domain/services/bailout_chart_support.dart';
import 'package:submersion/features/planner/domain/services/diluent_switch_time.dart';
import 'package:submersion/features/planner/domain/services/plan_ascent_start.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/domain/services/plan_gas_switches.dart';
import 'package:submersion/features/planner/domain/services/plan_setpoint_changes.dart';
import 'package:submersion/features/planner/domain/services/same_mix_share.dart';
import 'package:submersion/features/planner/domain/services/segment_rate_split.dart';
import 'package:submersion/features/planner/domain/services/segment_chain.dart';
import 'package:submersion/features/planner/domain/services/setpoint_switch_split.dart';
import 'package:submersion/features/planner/domain/services/tank_role_resolver.dart';
import 'package:submersion/features/planner/domain/services/tank_usage_order.dart';
import 'package:submersion/features/planner/domain/services/tissue_seed.dart';

/// The open-circuit bailout picture at one instant of a CCR plan.
class BailoutPoint {
  final int runtimeSeconds;
  final double depthMeters;

  /// Time to surface from the loop failure: the problem-solving hold
  /// ([holdSeconds]) plus [schedule]'s own ascent.
  final int ttsSeconds;
  final double litersRequired;

  /// The problem-solving time held at [depthMeters] on [holdGas], within
  /// the working ppO2, before the ascent starts (issue #5628). [schedule] starts
  /// after it.
  final int holdSeconds;

  /// The breathing rates [litersRequired] was charged at, over time since
  /// the loop failed. Null only on a point built outside the solver.
  final BailoutRmvPhases? rmvPhases;

  /// The gas the problem-solving hold is breathed on ([bailoutHoldGas]).
  /// Null only on a point built outside the solver; see [holdGasOn].
  final AscentGas? holdGas;

  /// The full OC schedule this point was sized from -- retained so the
  /// worst-case point can show its stops and gas switches, not just the
  /// totals (#3137).
  final DecoSchedule schedule;

  const BailoutPoint({
    required this.runtimeSeconds,
    required this.depthMeters,
    required this.ttsSeconds,
    required this.litersRequired,
    required this.schedule,
    this.holdSeconds = 0,
    this.rmvPhases,
    this.holdGas,
  });

  /// Runtime the ascent itself starts at: after the problem-solving hold.
  int get ascentStartRuntimeSeconds => runtimeSeconds + holdSeconds;

  /// The gas the hold is breathed on: [holdGas], else what [plan] takes at
  /// the failure depth.
  AscentGas holdGasOn(AscentGasPlan plan) =>
      holdGas ?? plan.gasForDepth(depthMeters);
}

/// The gas the problem-solving hold at [depthMeters] is breathed on (issue
/// #5628): the richest of [plan]'s gases eligible there whose ppO2 stays
/// within [maxPpO2], the working limit. The diver is working through a
/// problem, stressed and perhaps hypercapnic, not resting at a stop, so the
/// deco limit the ascent may switch at does not apply. Where no gas stays
/// within it, the gas the ascent takes there.
AscentGas bailoutHoldGas(
  OptimalOcAscentGas plan,
  double depthMeters, {
  required double maxPpO2,
  required DiveEnvironment environment,
}) {
  final ambient = environment.pressureAtDepth(depthMeters);
  AvailableGas? best;
  for (final gas in plan.gases) {
    if (!gas.eligibleAt(depthMeters)) continue;
    if (ambient * gas.fO2 > maxPpO2 + 1e-9) continue;
    if (best == null ||
        gas.fO2 > best.fO2 ||
        (gas.fO2 == best.fO2 && gas.fHe > best.fHe)) {
      best = gas;
    }
  }
  return best == null
      ? plan.gasForDepth(depthMeters)
      : AscentGas(fN2: best.fN2, fHe: best.fHe);
}

/// Open-circuit breathing of [gas], as the bailout ascent breathes it.
BreathingConfig bailoutBreathing(AscentGas gas) =>
    OpenCircuit(fO2: gas.fO2, fHe: gas.fHe);

/// Where a plan's carried bailout gases stop reaching it (issue #3961): the
/// deepest instant the loop could die at, past the MOD of every one of them.
/// Nothing is eligible there, so no ascent from it can be sized, and more of
/// the same gases cannot change that.
class BailoutGasGap {
  /// The deepest failure depth, which no carried bailout gas reaches.
  final double depthMeters;

  /// The deepest MOD among the carried bailout gases.
  final double deepestModMeters;

  const BailoutGasGap({
    required this.depthMeters,
    required this.deepestModMeters,
  });
}

/// One cylinder's limiting bailout sample. These limits are independent;
/// cylinders reaching their minima at different samples must not be summed
/// into a scenario that never occurred.
class BailoutTankLimit {
  final PlanTankUsage usage;
  final String tankName;
  final int runtimeSeconds;
  final double depthMeters;

  const BailoutTankLimit({
    required this.usage,
    required this.tankName,
    required this.runtimeSeconds,
    required this.depthMeters,
  });
}

class _BailoutDraw {
  const _BailoutDraw({
    required this.tankId,
    required this.liters,
    required this.eligibleTankIds,
  });

  final String? tankId;
  final double liters;
  final List<String> eligibleTankIds;
}

/// Bailout demand sampled along a CCR plan, with the worst-case instant.
class BailoutOutcome {
  final List<BailoutPoint> points;
  final BailoutPoint worstCase;

  /// Surface liters left in bailout-role tanks at the worst-case instant
  /// (compressibility-corrected): what they carried, less what an authored
  /// off-loop segment, with any problem-solving time the plan charges it, had
  /// already breathed from them by then (#3898).
  final double availableLiters;

  /// [availableLiters] less the gas the plan's reserve holds in each bailout
  /// cylinder (#5425): what the diver may breathe before touching it.
  /// Defaults to [availableLiters] where no reserve was applied.
  final double? _usableLiters;
  double get usableLiters => _usableLiters ?? availableLiters;

  /// One issue per bailout cylinder the worst case leaves below the reserve
  /// or breathes dry (#5425); the warnings list shows them beside the plan's.
  final List<PlanIssue> issues;

  /// The reserve, in bar, [usableLiters] and [issues] were worked out with.
  final double reservePressure;

  /// The worst-case point's OC schedule, as printable table lines: every
  /// stop on whichever bailout gas is eligible there, the travel leg to the
  /// first stop its own line, later stops folding their travel time in
  /// (#3138's convention, kept consistent here).
  final List<PlanScheduleRow> worstCaseRows;

  /// The CCR portion of [worstCaseRows] alone (one row per authored leg up
  /// to the worst-case instant, unfolded) -- the chart's Bailout toggle
  /// draws its profile from this plus [worstCase].schedule.stops, not from
  /// [worstCaseRows]: a stop after the first folds its own travel time into
  /// one table line (#3138's printing convention), which has no separate
  /// arrival point to draw and would render as a smooth diagonal instead of
  /// the flat-hold-then-climb steps every other stop shows.
  final List<PlanScheduleRow> ccrRows;

  /// The bailout-role cylinders [availableLiters] was summed from. They show
  /// here because they carry no normal-loop consumption; the main per-tank
  /// gas list includes a bailout cylinder only when an authored off-loop
  /// segment actually breathes it.
  final List<DiveTank> bailoutTanks;

  /// Per-cylinder consumption for the worst-case bailout schedule, read the
  /// same way the main per-tank gas list reads: used/end liters and
  /// pressure, one row per [bailoutTanks] entry. Sums to the same total as
  /// [BailoutPoint.litersRequired] for [worstCase], plus whatever an authored
  /// off-loop segment had already breathed from them by then, the same gas
  /// [availableLiters] leaves out.
  final List<PlanTankUsage> bailoutTankUsages;

  /// Each bailout cylinder's worst remaining pressure across all sampled
  /// failure points, with the sample where that limit occurs.
  final List<BailoutTankLimit> bailoutTankLimits;

  /// The worst-case point's own ceiling, sampled the same way
  /// [PlanOutcome.ceilingTrace] is: CCR up to the worst-case instant, then
  /// the OC ascent it was sized from -- the chart's Bailout toggle
  /// (#3130) draws this instead of the CCR ceiling, which tracks a
  /// different gas plan past the switch and would show a no-go band that
  /// disagrees with the bailout profile crossing it.
  final List<(int runtimeSeconds, double ceilingMeters)> ceilingTrace;

  /// The deco zone at the moments of [ceilingTrace] (issue #5275). Empty when
  /// the bailout never owes deco.
  final List<DecoZoneSample> decoZoneTrace;

  /// The chart's loop samples through failure and its open-circuit replay.
  final PlanTissueProfile? tissueProfile;

  /// When the final ascent starts: at the worst case, or before it when that
  /// falls on the way up. Null when that is not known.
  final int? ascentStartSeconds;

  /// The worst-case point's OC ascent stops, unfolded -- one entry per
  /// actual stop, each with its own arrival time and gas, unlike
  /// [worstCaseRows] where a stop after the first folds its own travel
  /// time into one printed table line (#3138's convention). The chart's
  /// Bailout toggle draws its profile from [ccrRows] plus this, not from
  /// [worstCaseRows]: a folded row has no separate arrival point to draw
  /// and would render as a smooth diagonal between stops instead of the
  /// flat-hold-then-climb steps every other stop shows.
  final List<PlanStop> ocStops;

  /// The worst-case point's OC ascent travel, stretch by stretch, from where
  /// each starts: to the first stop, between stops and to the surface, split
  /// wherever the gas changes. [worstCaseRows] folds the travel between
  /// stops into the stop it leads to, so the chart reads its gas switches
  /// from this and [ocStops] instead (issue #4078).
  final List<PlanBreathingStretch> ocTravel;

  /// Null when a carried bailout gas is eligible at every sampled instant.
  /// When set, the figures above were worked out on a gas past its MOD: they
  /// have to answer something, but none of them may be shown as a bailout
  /// plan. It can be set with [worstCase] itself in range, since that instant
  /// is the one that needs the most liters, not the deepest.
  final BailoutGasGap? gasGap;

  /// CNS % on surfacing from [worstCase] (issue #4983): the plan's starting
  /// CNS, the loop up to that instant, then its open-circuit ascent.
  final double worstCaseCnsEnd;

  /// The gradient factors (0-100) the ascent was computed at (issue #5924),
  /// shown with its figures. Null where a caller built the outcome itself.
  final ({int low, int high})? gradientFactors;

  const BailoutOutcome({
    required this.points,
    required this.worstCase,
    required this.availableLiters,
    double? usableLiters,
    this.issues = const [],
    this.reservePressure = 0,
    required this.worstCaseRows,
    required this.ccrRows,
    required this.bailoutTanks,
    required this.bailoutTankUsages,
    this.bailoutTankLimits = const [],
    required this.ceilingTrace,
    this.decoZoneTrace = const [],
    this.tissueProfile,
    this.ascentStartSeconds,
    required this.ocStops,
    this.ocTravel = const [],
    this.gasGap,
    required this.worstCaseCnsEnd,
    this.gradientFactors,
  }) : _usableLiters = usableLiters;

  /// Where the bailout ascent enters the deco zone, or null without deco.
  DecoZoneEntry? get decoZoneEntry =>
      decoZoneEntryOf(decoZoneTrace, ascentStartSeconds: ascentStartSeconds);

  double? get decoZoneEntryMeters => decoZoneEntry?.depthMeters;

  /// Whether the carried bailout gas gets the diver out: every failure depth
  /// has an eligible gas, there is enough of it, and every cylinder breathed
  /// keeps the plan's reserve (#5425).
  bool get sufficient =>
      gasGap == null &&
      worstCase.litersRequired <= availableLiters &&
      !bailoutTankLimits.any((limit) => limit.usage.reserveViolation);

  /// The sampled point closest in runtime to [runtimeSeconds].
  BailoutPoint nearest(double runtimeSeconds) {
    var best = points.first;
    var bestDelta = (best.runtimeSeconds - runtimeSeconds).abs();
    for (final point in points) {
      final delta = (point.runtimeSeconds - runtimeSeconds).abs();
      if (delta < bestDelta) {
        best = point;
        bestDelta = delta;
      }
    }
    return best;
  }
}

/// Whether [plan] may have a bailout picture, cheaply enough to ask on every
/// edit: a section header or chart toggle can hold its place from this while
/// [BailoutSolver] computes the answer.
///
/// It is one way. False means [BailoutSolver.solve] returns null, but true
/// does not promise a result: a loop plan that never leaves the surface
/// passes here and solves to null, and predicting that takes the walk itself.
bool planMayHaveBailout(domain.DivePlan plan) {
  // Every loop mode (CCR, SCR, pSCR) gets the same bailout picture (issue
  // #3743): the bottom-phase tissue walk is already mode-aware (breathingFor)
  // and TankRoleResolver already derives bailout-role tanks generically for
  // any non-OC plan, so only this gate needs to widen.
  if (plan.mode == domain.PlanMode.oc) return false;
  if (plan.segments.isEmpty) return false;
  // Diluent is the diver's one explicit per-tank choice on a loop plan
  // (TankRoleResolver); every other open-circuit cylinder carried defaults to
  // bailout, so this is simply whatever the resolver left over, never a
  // separate derivation of its own.
  // A diluent the diver marked as also the bailout (issue #5499) counts too.
  return const TankRoleResolver()
      .apply(plan)
      .tanks
      .any((t) => _isBailoutCylinder(plan, t));
}

/// Whether the solver sizes [tank] as a bailout cylinder: a resolved bailout,
/// or a diluent that is also the bailout (issue #5499).
bool _isBailoutCylinder(domain.DivePlan plan, DiveTank tank) =>
    tank.role == TankRole.bailout || isBailoutDiluentOn(plan, tank);

/// Answers "what if the loop dies HERE": walks the CCR plan's bottom phase,
/// and at bounded sample intervals computes the full open-circuit bailout
/// from that instant: the problem-solving hold at the failure depth, then
/// the schedule on the bailout gases, charged in [BailoutRmvPhases]
/// (hypercapnia, stressed, deco; issue #5628). The
/// worst case, the instant the cylinders fall shortest once gas an authored
/// off-loop segment already spent counts, sizes the bailout cylinders.
class BailoutSolver {
  final PlanEngineConfig config;

  const BailoutSolver({this.config = const PlanEngineConfig()});

  /// Resolves this solver's [config] against [inputPlan]'s own gas-option
  /// overrides (ppO2Deco, o2Narcotic, bestMixEndMeters, sacFactor) before
  /// solving, the same way [PlanEngine.compute] does -- so a plan-specific
  /// override actually reaches the bailout picture instead of silently
  /// falling back to the diver's global settings every time (a diver
  /// confirmed this directly: the plan's own O2-narcotic choice changed
  /// the main table but never the bailout one).
  ///
  /// [startState] is the live plan's seeded tissues (a repetitive dive's
  /// residual loading); the loop walk starts from it, as the live plan does.
  BailoutOutcome? solve(domain.DivePlan inputPlan, {TissueState? startState}) {
    return BailoutSolver(
      config: config.resolvedFor(inputPlan),
    )._solveInternal(inputPlan, startState);
  }

  BailoutOutcome? _solveInternal(
    domain.DivePlan inputPlan,
    TissueState? startState,
  ) {
    // Same contract as PlanEngine.compute: the walk below runs on BuhlmannGf,
    // so a foreign seed fails here rather than on a cast mid-walk.
    if (startState != null && startState is! BuhlmannState) {
      throw ArgumentError.value(
        startState,
        'startState',
        'BailoutSolver only accepts a BuhlmannState tissue seed',
      );
    }
    if (!planMayHaveBailout(inputPlan)) return null;
    final plan = const TankRoleResolver().apply(inputPlan);
    final bailoutTanks = plan.tanks
        .where((t) => _isBailoutCylinder(plan, t))
        .toList();
    final segments = withDiluentSwitchTime(
      expandRateSplitSegments(
        List<PlanSegment>.from(plan.segments)
          ..sort((a, b) => a.order.compareTo(b.order)),
        plan,
        descentRate: config.descentRate,
        ascentRate: config.ascentRate,
      ),
      plan,
      gasSwitchStopSeconds: config.gasSwitchStopSeconds,
    );
    final legs = const SegmentChain().resolve(segments);

    // The live plan's own water: an altitude of 0 is unset there (1.0 bar
    // surface), not barometric sea level (issue #3566).
    final environment = PlanEngine.environmentFor(plan);
    // Same policy PlanEngine._policyFor builds: a bailout schedule computed
    // with a plainer policy than the plan it bails out of would size and
    // print stops the plan's own configured minimums and whole-minute
    // snapping never agreed to (caught by a Copilot review).
    //
    // Reads the Deco/Rates fields from [config] (issue #3552), not [plan]
    // directly: by this point [config] is already resolvedFor this plan
    // (see [solve]), so an unset plan field already carries the diver's
    // Settings default.
    final policy = SchedulePolicy(
      lastStopDepth: config.lastStopDepth,
      ascentRate: config.ascentRate,
      intermediateAscentRate: config.intermediateAscentRate,
      shallowAscentRate: config.shallowAscentRate,
      finalAscentRate: config.finalAscentRate,
      descentRate: config.descentRate,
      gasSwitchStopSeconds: config.gasSwitchStopSeconds,
      snapStopsToWholeMinutes: true,
      airBreaks: config.airBreaksFor(plan),
      minStopSecondsByDepth: plan.stopMinimums,
    );
    // The bailout's own gradient factors, the plan's unless the diver set
    // others (issue #5924). The loop walk below runs on them too: tissue
    // loading does not depend on them, and the ceiling and GF-low anchor the
    // ascent continues from have to belong to the same pair.
    final gf = config.bailoutGf;
    final gfLow = gf.low / 100.0;
    final gfHigh = gf.high / 100.0;
    final model = BuhlmannGf(
      gfLow: gfLow,
      gfHigh: gfHigh,
      environment: environment,
      policy: policy,
    );
    final bailoutPlan = config.bailoutAscentGas(bailoutTanks, environment);

    double capacityOf(DiveTank tank) =>
        fillCapacityLiters(tank, config.gasModel);
    final carriedLiters = bailoutTanks.fold<double>(
      0,
      (sum, tank) => sum + capacityOf(tank),
    );

    final totalSeconds = segments.fold<int>(
      0,
      (sum, s) => sum + s.durationSeconds,
    );
    final sampleInterval = totalSeconds > 60 * 40 ? totalSeconds ~/ 40 : 60;

    // Resolved once per solve, not per sample: the hypercapnia phase (issue
    // #3743) is a plan-level choice, not something that varies by which
    // instant the loop is assumed to die at.
    final stressedAmv = config.sacStressedFor(plan);
    final hypercapniaAmv = config.bailoutHypercapniaAmvFor(plan);
    final hypercapniaSeconds = config.hypercapniaSecondsFor(plan) ?? 0;
    // The end of the first deco stop is set per failure point below: it
    // depends on that point's own schedule (issue #5628).
    final basePhases = BailoutRmvPhases(
      hypercapniaAmv: hypercapniaAmv,
      hypercapniaSeconds: hypercapniaSeconds,
      stressedAmv: stressedAmv,
      decoAmv: config.sacDeco,
    );
    // Problem-solving time at the failure depth before the ascent starts
    // (issue #5628): breathed on the richest bailout gas within the working
    // ppO2 there ([bailoutHoldGas]).
    final holdSeconds = math.max(0, config.problemSolvingMinutes) * 60;

    // Built and charged as PlanEngine.compute does. The walk charges each
    // sample chunk at its own mean depth, a leg at a time there, so the two
    // differ slightly on a depth-changing leg.
    final o2 = O2ToxicityCalculator(
      ppO2WarningThreshold: config.ppO2Working,
      ppO2CriticalThreshold: config.ppO2Deco,
      cnsWarningThreshold: config.cnsWarningThreshold,
      cnsMethod: config.cnsMethod,
    );
    var cns = plan.startCns;
    final cnsAtPoints = <double>[];

    // The seed is anchored at the plan's gradient factors.
    final seed = switch (startState) {
      final BuhlmannState planSeed
          when gf.low != config.gfLow || gf.high != config.gfHigh =>
        reanchoredSeed(
          planSeed,
          gfLow: gfLow,
          gfHigh: gfHigh,
          environment: environment,
        ),
      _ => startState ?? model.initial(),
    };
    var state = seed;
    var elapsed = 0;
    final points = <BailoutPoint>[];
    // Tissue state at each point, same index -- retained so the worst
    // case's own ceiling trace can continue from exactly where its bottom
    // phase left off instead of re-simulating it a second time.
    final states = <TissueState>[];
    // Every chunk walked. [points] leaves out time at the surface, where a
    // failed loop needs no bailout but the tissues still load.
    final walked = <PlanTissueSample>[
      (seconds: 0, depth: 0.0, state: seed as BuhlmannState),
    ];
    // Gas authored off-loop segments have breathed from each bailout cylinder
    // so far, and its snapshot at each point, same index. It is gone by the
    // time the loop dies at that point, charged as PlanEngine charges those
    // segments in the main plan (#3898), so the two rows for a cylinder
    // agree. Problem-solving time is held apart there, not spent (#4475), so
    // it is not spent here either.
    final spent = <String, double>{};
    final spentAtPoints = <Map<String, double>>[];
    double totalSpentAt(int index) =>
        spentAtPoints[index].values.fold(0.0, (sum, liters) => sum + liters);
    final bailoutTankIds = {for (final tank in bailoutTanks) tank.id};
    // Diluents that are also the bailout (issue #5499): the loop fill
    // PlanEngine charges them on every descent is gone before the failure.
    final bailoutDiluentIds = {
      for (final tank in bailoutTanks)
        if (isBailoutDiluentOn(plan, tank)) tank.id,
    };
    final planTankIds = {for (final tank in plan.tanks) tank.id};
    // PlanEngine's fallback for a leg naming a cylinder no longer on the plan.
    String chargedTankId(ResolvedLeg leg) =>
        planTankIds.contains(leg.tankId) ? leg.tankId : plan.tanks.first.id;
    bool isOffLoop(ResolvedLeg leg) => modeFor(plan, leg.segment) != plan.mode;

    for (final leg in legs) {
      final segment = leg.segment;
      final tankId = chargedTankId(leg);
      final offLoop = isOffLoop(leg) && bailoutTankIds.contains(tankId);
      // The same fill PlanEngine._computeCcrTankUsages charges a descending
      // loop leg's diluent, taken chunk by chunk so a failure partway down
      // has lost only the part above it.
      final fillsBailoutDiluent =
          !isOffLoop(leg) &&
          modeFor(plan, segment) == domain.PlanMode.ccr &&
          leg.endDepth > leg.startDepth &&
          bailoutDiluentIds.contains(leg.tankId);
      var covered = 0;
      while (covered < segment.durationSeconds) {
        final chunk = (segment.durationSeconds - covered) < sampleInterval
            ? segment.durationSeconds - covered
            : sampleInterval;
        double depthAt(int secondsIntoSegment) =>
            leg.startDepth +
            (leg.endDepth - leg.startDepth) *
                (secondsIntoSegment / segment.durationSeconds);
        final chunkEndDepth = depthAt(covered + chunk);
        final stretch = DecoSegment(
          startDepth: depthAt(covered),
          endDepth: chunkEndDepth,
          durationSeconds: chunk,
        );

        for (final piece in splitAtSetpointSwitch(
          plan,
          segment,
          stretch,
          switchDepth: config.setpointSwitchDepthFor(plan),
          ascentStages: leg.onFinalAscent
              ? config.ascentSetpointStagesFor(plan)
              : const [],
        )) {
          // Same mode-aware breathing PlanEngine.compute replays authored
          // legs with: a segment can override to PlanMode.oc for a
          // mid-plan bailout leg, which must load open-circuit tissues
          // here too, not the loop's constant-ppO2 setpoint regardless of
          // the segment's own mode (caught by a Copilot review).
          final breathing = breathingFor(
            plan,
            segment.gasMix,
            piece.avgDepth,
            config: config,
            segment: segment,
            onFinalAscent: leg.onFinalAscent,
          );
          state = model.applySegment(state, piece, breathing);
          final ambient = environment.pressureAtDepth(piece.avgDepth);
          cns += o2.calculateCnsForSegment(
            modeFor(plan, segment) == domain.PlanMode.oc
                ? ambient * segment.gasMix.o2 / 100.0
                : breathing.inspiredAt(ambient).pO2,
            piece.durationSeconds,
          );
        }
        covered += chunk;
        elapsed += chunk;
        walked.add((
          seconds: elapsed,
          depth: chunkEndDepth,
          state: state as BuhlmannState,
        ));
        if (offLoop) {
          spent[tankId] =
              (spent[tankId] ?? 0) +
              config.cylinderLiters(
                modeFor(plan, segment),
                sac: config.sacForPhase(leg.phase),
                minutes: chunk / 60.0,
                ambientBar: environment.pressureAtDepth(stretch.avgDepth),
              );
        }
        if (fillsBailoutDiluent && chunkEndDepth > stretch.startDepth) {
          spent[leg.tankId] =
              (spent[leg.tankId] ?? 0) +
              config.loopVolumeLiters *
                  (environment.pressureAtDepth(chunkEndDepth) -
                      environment.pressureAtDepth(stretch.startDepth));
        }

        if (chunkEndDepth > 0) {
          final holdGas = bailoutHoldGas(
            bailoutPlan,
            chunkEndDepth,
            maxPpO2: config.ppO2Working,
            environment: environment,
          );
          final ascentState = holdSeconds > 0
              ? model.applySegment(
                  state,
                  DecoSegment(
                    startDepth: chunkEndDepth,
                    endDepth: chunkEndDepth,
                    durationSeconds: holdSeconds,
                  ),
                  bailoutBreathing(holdGas),
                )
              : state;
          final schedule = model.schedule(
            ascentState,
            currentDepth: chunkEndDepth,
            gases: bailoutPlan,
            runtimeSeconds: elapsed + holdSeconds,
          );
          final phases = basePhases.withFirstDecoStopEnd(
            schedule.stops,
            fromDepth: chunkEndDepth,
            holdSeconds: holdSeconds,
            policy: policy,
          );
          points.add(
            BailoutPoint(
              runtimeSeconds: elapsed,
              depthMeters: chunkEndDepth,
              ttsSeconds: holdSeconds + schedule.ttsSeconds,
              litersRequired: bailoutAscentLiters(
                schedule,
                fromDepth: chunkEndDepth,
                holdSeconds: holdSeconds,
                phases: phases,
                policy: policy,
                environment: environment,
              ),
              schedule: schedule,
              holdSeconds: holdSeconds,
              rmvPhases: phases,
              holdGas: holdGas,
            ),
          );
          states.add(state);
          spentAtPoints.add(Map.of(spent));
          cnsAtPoints.add(cns);
        }
      }
    }

    if (points.isEmpty) return null;
    var worstIndex = 0;
    var worstDemand = points.first.litersRequired + totalSpentAt(0);
    for (var i = 1; i < points.length; i++) {
      final demand = points[i].litersRequired + totalSpentAt(i);
      // A tie goes to the later point, with the more loaded tissues (#5269).
      if (demand >= worstDemand) {
        worstIndex = i;
        worstDemand = demand;
      }
    }
    final worst = points[worstIndex];
    final spentAtWorst = spentAtPoints[worstIndex];
    // Every point, not just the worst: that one needs the most liters, which
    // a long shallow hold can claim from a brief trip past every MOD. Legs
    // end on a sample, so the plan's deepest point is always among these.
    final deepestPoint = points
        .map((point) => point.depthMeters)
        .reduce(math.max);
    final ccrRows = _legRowsUpTo(worst, legs, plan, environment);
    final pointSchedules = [
      for (var i = 0; i < points.length; i++)
        _scheduleRowsFor(
          points[i],
          bailoutTanks: bailoutTanks,
          bailoutPlan: bailoutPlan,
          policy: policy,
          environment: environment,
          phases: points[i].rmvPhases ?? basePhases,
        ),
    ];
    final pointAllocations = [
      for (var i = 0; i < points.length; i++)
        _allocateDraws(
          draws: pointSchedules[i].draws,
          bailoutTanks: bailoutTanks,
          spent: spentAtPoints[i],
          capacityOf: capacityOf,
        ),
    ];
    final ocSchedule = pointSchedules[worstIndex];
    final ocLitersByTank = pointAllocations[worstIndex];
    // Reuse the solver's actual seed, failure state and OC replay. The
    // nominal loop can have different stops and even a different runtime.
    final samples = [
      ...walked.takeWhile((s) => s.seconds <= worst.runtimeSeconds),
    ];
    final failure = samples.last;
    final traces = worstCaseCeilingTrace(
      onAscentSample: (seconds, depth, tissue) => samples.add((
        seconds: seconds,
        depth: depth,
        state: tissue as BuhlmannState,
      )),
      model: model,
      points: points,
      states: states,
      worstIndex: worstIndex,
      bailoutPlan: bailoutPlan,
      policy: policy,
    );
    final availableLiters = math.max(
      0.0,
      carriedLiters - totalSpentAt(worstIndex),
    );
    final usages = _bailoutTankUsages(
      bailoutTanks: bailoutTanks,
      ocLitersByTank: ocLitersByTank,
      spentAtWorst: spentAtWorst,
      scheduleRows: ocSchedule.rows,
    );
    final pointUsages = [
      for (var i = 0; i < points.length; i++)
        _bailoutTankUsages(
          bailoutTanks: bailoutTanks,
          ocLitersByTank: pointAllocations[i],
          spentAtWorst: spentAtPoints[i],
          scheduleRows: pointSchedules[i].rows,
        ),
    ];
    final limits = [
      for (final tank in bailoutTanks)
        () {
          BailoutTankLimit? limit;
          for (var i = 0; i < points.length; i++) {
            final usage = pointUsages[i].firstWhere(
              (usage) => usage.tankId == tank.id,
            );
            if (usage.remainingPressure == null) continue;
            if (limit == null ||
                usage.remainingPressure! < limit.usage.remainingPressure!) {
              limit = BailoutTankLimit(
                usage: usage,
                tankName: tank.name ?? tank.id,
                runtimeSeconds: points[i].runtimeSeconds,
                depthMeters: points[i].depthMeters,
              );
            }
          }
          return limit;
        }(),
    ].whereType<BailoutTankLimit>().toList();
    return BailoutOutcome(
      gradientFactors: gf,
      gasGap: bailoutPlan.coversDepth(deepestPoint)
          ? null
          : BailoutGasGap(
              depthMeters: deepestPoint,
              deepestModMeters: bailoutPlan.deepestMod,
            ),
      points: points,
      worstCase: worst,
      availableLiters: availableLiters,
      usableLiters: bailoutUsableLiters(
        tanks: bailoutTanks,
        spentByTank: spentAtWorst,
        reservePressure: config.reservePressure,
        model: config.gasModel,
      ),
      reservePressure: config.reservePressure,
      issues: _bailoutIssuesForLimits(limits),
      ccrRows: ccrRows,
      worstCaseRows: [...ccrRows, ...ocSchedule.rows],
      ocStops: unfoldedOcStops(
        worst,
        bailoutPlan: bailoutPlan,
        policy: policy,
        bailoutTanks: bailoutTanks,
      ),
      ocTravel: ocTravelStretches(
        worst,
        bailoutPlan: bailoutPlan,
        policy: policy,
        bailoutTanks: bailoutTanks,
      ),
      ceilingTrace: traces.ceiling,
      decoZoneTrace: traces.decoZone,
      tissueProfile: PlanTissueProfile(
        samples: List.unmodifiable(samples),
        bottom: failure,
        environment: environment,
        gfLow: gfLow,
        gfHigh: gfHigh,
      ),
      ascentStartSeconds: math.min(
        worst.runtimeSeconds,
        planAscentStartSeconds(legs) ?? worst.runtimeSeconds,
      ),
      worstCaseCnsEnd:
          cnsAtPoints[worstIndex] +
          bailoutAscentCns(
            worst,
            bailoutPlan: bailoutPlan,
            policy: policy,
            environment: environment,
            o2: o2,
          ),
      bailoutTanks: bailoutTanks,
      bailoutTankUsages: usages,
      bailoutTankLimits: limits,
    );
  }

  /// Per-cylinder use of the worst-case bailout, listed in the order the
  /// worst-case table breathes them, not the order the diver added them.
  List<PlanTankUsage> _bailoutTankUsages({
    required List<DiveTank> bailoutTanks,
    required Map<String, double> ocLitersByTank,
    required Map<String, double> spentAtWorst,
    required List<PlanScheduleRow> scheduleRows,
  }) {
    return orderUsagesByFirstUse([
      for (final tank in bailoutTanks)
        () {
          final used =
              (ocLitersByTank[tank.id] ?? 0.0) + (spentAtWorst[tank.id] ?? 0.0);
          final start = tank.startPressure;
          final total = start != null
              ? gasVolume(
                  tankSizeLiters: tank.volume ?? 11.0,
                  pressureBar: start,
                  o2Percent: tank.gasMix.o2,
                  hePercent: tank.gasMix.he,
                  model: config.gasModel,
                )
              : null;
          // Negative once used exceeds total: the shortfall, priced as a
          // pressure the same way the surplus on an ordinary line is, not
          // floored to 0 as if the cylinder had exactly covered it (#3190).
          final remaining = start == null
              ? null
              : (total != null && used > total)
              ? -pressureHoldingVolume(
                  tankSizeLiters: tank.volume ?? 11.0,
                  litersRequired: used - total,
                  o2Percent: tank.gasMix.o2,
                  hePercent: tank.gasMix.he,
                  model: config.gasModel,
                )
              : pressureAfterConsuming(
                  tankSizeLiters: tank.volume ?? 11.0,
                  startPressureBar: start,
                  litersConsumed: used,
                  o2Percent: tank.gasMix.o2,
                  hePercent: tank.gasMix.he,
                  model: config.gasModel,
                );
          return PlanTankUsage(
            tankId: tank.id,
            litersUsed: used,
            totalLiters: total,
            remainingPressure: remaining,
            startPressure: start,
            percentUsed: start != null && start > 0
                ? (start - (remaining ?? 0)) / start * 100.0
                : 0.0,
            // Over its own capacity (#3190) or below the plan's reserve
            // (#5425): both take the red-highlight treatment.
            reserveViolation: bailoutBreaksReserve(
              litersUsed: used,
              totalLiters: total,
              remainingPressure: remaining,
              reservePressure: config.reservePressure,
            ),
          );
        }(),
    ], scheduleRows);
  }

  /// Applies each physical draw in ascent order. A draw is shared only by
  /// cylinders eligible at that depth; later interchangeable draws then use
  /// the running fill fractions. This preserves sharing without allowing a
  /// cylinder with a deeper manual switch depth to supply gas early.
  Map<String, double> _allocateDraws({
    required List<_BailoutDraw> draws,
    required List<DiveTank> bailoutTanks,
    required Map<String, double> spent,
    required double Function(DiveTank tank) capacityOf,
  }) {
    final used = Map<String, double>.of(spent);
    final allocated = <String, double>{};
    for (final draw in draws) {
      final group = [
        for (final tank in bailoutTanks)
          if (draw.eligibleTankIds.contains(tank.id)) tank,
      ];
      if (group.isEmpty || draw.liters <= 0) continue;
      final share = balancedShare(draw.liters, [
        for (final tank in group)
          (
            id: tank.id,
            capacityLiters: capacityOf(tank),
            usedLiters: used[tank.id] ?? 0,
          ),
      ]);
      for (final MapEntry(key: id, value: liters) in share.entries) {
        allocated[id] = (allocated[id] ?? 0) + liters;
        used[id] = (used[id] ?? 0) + liters;
      }
    }
    return allocated;
  }

  List<PlanIssue> _bailoutIssuesForLimits(List<BailoutTankLimit> limits) => [
    for (final limit in limits)
      if (limit.usage.remainingPressure case final remaining?)
        if (limit.usage.litersUsed > 0 &&
            (limit.usage.litersUsed >
                    (limit.usage.totalLiters ?? double.infinity) ||
                remaining <= 0))
          PlanIssue(
            type: PlanIssueType.bailoutGasOut,
            severity: PlanIssueSeverity.critical,
            message: 'Bailout cylinder runs out of gas',
            atRuntime: limit.runtimeSeconds,
            atDepth: limit.depthMeters,
            tankId: limit.usage.tankId,
            tankName: limit.tankName,
            value: remaining,
            threshold: 0,
          )
        else if (limit.usage.reserveViolation)
          PlanIssue(
            type: PlanIssueType.bailoutReserveViolation,
            severity: PlanIssueSeverity.alert,
            message:
                'Bailout cylinder ends below the '
                '${config.reservePressure.toStringAsFixed(0)} bar reserve',
            atRuntime: limit.runtimeSeconds,
            atDepth: limit.depthMeters,
            tankId: limit.usage.tankId,
            tankName: limit.tankName,
            value: remaining,
            threshold: config.reservePressure,
          ),
  ];

  /// The authored descent/bottom-phase lines up to (and including, cut off
  /// mid-leg if needed) [point] -- so the bailout schedule reads as the
  /// whole dive, not just the OC tail, matching how the main CCR table
  /// always shows the authored legs first.
  List<PlanScheduleRow> _legRowsUpTo(
    BailoutPoint point,
    List<ResolvedLeg> legs,
    domain.DivePlan plan,
    DiveEnvironment environment,
  ) {
    final rows = <PlanScheduleRow>[];
    double? previousFO2;
    double? previousFHe;

    void add(ResolvedLeg leg, {required int duration, required double depth}) {
      final fO2 = leg.segment.gasMix.o2 / 100.0;
      final fHe = leg.segment.gasMix.he / 100.0;
      final switched =
          previousFO2 == null ||
          previousFHe == null ||
          (fO2 - previousFO2!).abs() > 0.0005 ||
          (fHe - previousFHe!).abs() > 0.0005;
      // A loop leg's real inspired ppO2 comes from its own mode's breathing
      // model (the CCR setpoint, or the SCR/pSCR loop fraction), not
      // ambient x the supply gas's own fraction; an OC leg is ambient x
      // fO2. Same as PlanEngine's PO2 column (plan_engine.dart,
      // _buildSchedule's ppO2Override), so SCR/pSCR (issue #3743) read as
      // their own loop rather than as a CCR setpoint.
      final ambient = environment.pressureAtDepth(depth);
      final ppO2 = modeFor(plan, leg.segment) == domain.PlanMode.oc
          ? ambient * fO2
          : breathingFor(
              plan,
              leg.segment.gasMix,
              legEndSetpointDepth(plan, leg, depth, config: config),
              config: config,
              segment: leg.segment,
              onFinalAscent: leg.onFinalAscent,
            ).inspiredAt(ambient).pO2;
      rows.add(
        PlanScheduleRow(
          kind: switch (leg.phase) {
            SegmentPhase.descent => PlanScheduleRowKind.descent,
            SegmentPhase.level => PlanScheduleRowKind.level,
            SegmentPhase.ascent => PlanScheduleRowKind.ascent,
            SegmentPhase.stop => PlanScheduleRowKind.stop,
          },
          depthMeters: depth,
          durationSeconds: duration,
          runtimeSeconds: leg.runtimeSeconds < point.runtimeSeconds
              ? leg.runtimeSeconds
              : point.runtimeSeconds,
          gasFO2: fO2,
          gasFHe: fHe,
          tankId: leg.tankId,
          gasSwitch: switched,
          ppO2: ppO2,
          // Floored at 0 m, same as PlanEngine's END column: GasMix.end()
          // goes negative for a helium-rich mix at shallow depth.
          endMeters: math.max(
            0.0,
            GasMix(o2: fO2 * 100, he: fHe * 100).end(
              depth,
              o2Narcotic: config.o2Narcotic,
              environment: environment,
            ),
          ),
        ),
      );
      previousFO2 = fO2;
      previousFHe = fHe;
    }

    for (final leg in legs) {
      final legStart = leg.runtimeSeconds - leg.durationSeconds;
      if (legStart >= point.runtimeSeconds) break;
      if (leg.runtimeSeconds <= point.runtimeSeconds) {
        add(leg, duration: leg.durationSeconds, depth: leg.endDepth);
      } else {
        // This leg straddles the bailout instant: cut it off exactly there,
        // at the point's own depth (constant through a hold, the only
        // realistic case for the worst case -- see BailoutSolver's own
        // doc comment on why it walks the bottom phase).
        add(
          leg,
          duration: point.runtimeSeconds - legStart,
          depth: point.depthMeters,
        );
      }
    }
    // Marked as PlanEngine marks its own table (#5923), up to the failure.
    return withSetpointChanges(rows, [
      for (final change in setpointChangesAlong(
        legSetpointPieces(plan, legs, config),
        cutDepths: setpointChangeDepthsFor(plan, config),
      ))
        if (change.seconds < point.runtimeSeconds) change,
    ]);
  }

  /// The worst-case point's schedule as printable table lines: every stop
  /// on whichever bailout gas is eligible there (switching at its own MOD,
  /// same as [AscentGasPlan] anywhere else), travel to the first stop its
  /// own line, later stops folding their travel time in -- mirrors
  /// PlanEngine's own schedule-building (`_buildSchedule`) closely enough
  /// to read the same way, but is self-contained: a bailout point starts
  /// mid-dive with no authored legs or PlanEngine instance of its own.
  ({
    List<PlanScheduleRow> rows,
    Map<String, double> litersByTank,
    List<_BailoutDraw> draws,
  })
  _scheduleRowsFor(
    BailoutPoint point, {
    required List<DiveTank> bailoutTanks,
    required OptimalOcAscentGas bailoutPlan,
    required SchedulePolicy policy,
    required DiveEnvironment environment,
    required BailoutRmvPhases phases,
  }) {
    final rows = <PlanScheduleRow>[];
    final litersByTank = <String, double>{};
    final draws = <_BailoutDraw>[];
    double? previousFO2;
    double? previousFHe;

    List<DiveTank> eligibleTanksFor(double fO2, double fHe, double depth) => [
      for (var i = 0; i < bailoutTanks.length; i++)
        if (i < bailoutPlan.gases.length &&
            (bailoutTanks[i].gasMix.o2 / 100.0 - fO2).abs() <
                sameMixTolerance &&
            (bailoutTanks[i].gasMix.he / 100.0 - fHe).abs() <
                sameMixTolerance &&
            bailoutPlan.gases[i].eligibleAt(depth))
          bailoutTanks[i],
    ];

    List<String> eligibleIdsForGasAt(double fO2, double fHe, double depth) =>
        eligibleTanksFor(fO2, fHe, depth).map((tank) => tank.id).toList();

    String? tankForGas(double fO2, double fHe, double depth) =>
        eligibleTanksFor(fO2, fHe, depth).firstOrNull?.id ??
        sameMixTanks(bailoutTanks, fO2: fO2, fHe: fHe).firstOrNull?.id;

    // Same per-leg liters formula as bailoutAscentLiters (a travel leg's linear
    // depth range, the stop's own depth across a stop, split wherever the
    // breathing rate changes, issues #3743 and #5628), just split by which tank
    // supplied it instead of summed into one total, so this adds up to the
    // worst-case total shown next to it, to within the whole-second rounding
    // of a leg split at a gas switch.
    void charge(
      String? tankId,
      double secondsSinceBailoutStart,
      double seconds,
      double fromDepth,
      double toDepth,
    ) {
      final liters = bailoutSpanLiters(
        startSecondsSinceBailout: secondsSinceBailoutStart,
        durationSeconds: seconds,
        fromDepth: fromDepth,
        toDepth: toDepth,
        phases: phases,
        environment: environment,
      );
      final id = tankId ?? '';
      litersByTank[id] = (litersByTank[id] ?? 0) + liters;
      if (liters > 0) {
        draws.add(
          _BailoutDraw(
            tankId: tankId,
            liters: liters,
            eligibleTankIds: eligibleIdsForGasAt(
              tankId == null
                  ? 0
                  : bailoutTanks
                            .firstWhere((tank) => tank.id == tankId)
                            .gasMix
                            .o2 /
                        100.0,
              tankId == null
                  ? 0
                  : bailoutTanks
                            .firstWhere((tank) => tank.id == tankId)
                            .gasMix
                            .he /
                        100.0,
              fromDepth,
            ),
          ),
        );
      }
    }

    void add({
      required PlanScheduleRowKind kind,
      required double depth,
      required int duration,
      required int runtime,
      required double fO2,
      required double fHe,
      int airBreakSeconds = 0,
      String? airBreakTankId,
      // Same convention as PlanEngine._buildSchedule: a travel row picks
      // its gas at the leg's deeper end but displays the arrival depth, so
      // ppO2/END are computed where the gas was chosen -- the leg's maximum
      // on that gas -- and the two tables read alike.
      double? physicsDepth,
      // Overrides physicsDepth for END alone, used only for the final
      // surfacing leg: its ppO2 still reads the deeper end it leaves (the
      // row above's own ppO2), but its END must read the depth it actually
      // displays (0 m) -- there is no further stop downstream whose safety
      // margin the deeper-end reading would protect, and reading it at the
      // deeper end reintroduced the un-floored negative END this column
      // exists to avoid (#3137).
      double? endPhysicsDepth,
    }) {
      final lastFO2 = previousFO2;
      final lastFHe = previousFHe;
      final switched =
          lastFO2 == null ||
          lastFHe == null ||
          (fO2 - lastFO2).abs() > 0.0005 ||
          (fHe - lastFHe).abs() > 0.0005;
      final pDepth = physicsDepth ?? depth;
      final endDepth = endPhysicsDepth ?? pDepth;
      rows.add(
        PlanScheduleRow(
          kind: kind,
          depthMeters: depth,
          durationSeconds: duration,
          runtimeSeconds: runtime,
          gasFO2: fO2,
          gasFHe: fHe,
          tankId: tankForGas(fO2, fHe, pDepth),
          gasSwitch: switched,
          airBreakSeconds: airBreakSeconds,
          airBreakTankId: airBreakTankId,
          ppO2: environment.pressureAtDepth(pDepth) * fO2,
          // Floored at 0 m, same as PlanEngine's END column.
          endMeters: math.max(
            0.0,
            GasMix(o2: fO2 * 100, he: fHe * 100).end(
              endDepth,
              o2Narcotic: config.o2Narcotic,
              environment: environment,
            ),
          ),
        ),
      );
      previousFO2 = fO2;
      previousFHe = fHe;
    }

    List<AscentLeg> splitAtCylinderEligibility(AscentLeg leg) {
      final gas = bailoutPlan.gasForDepth(leg.fromDepth);
      final boundaries = <double>[
        leg.fromDepth,
        for (var i = 0; i < bailoutTanks.length; i++)
          if (i < bailoutPlan.gases.length &&
              (bailoutTanks[i].gasMix.o2 / 100.0 - gas.fO2).abs() <
                  sameMixTolerance &&
              (bailoutTanks[i].gasMix.he / 100.0 - gas.fHe).abs() <
                  sameMixTolerance)
            if (bailoutPlan.gases[i].maxPpO2Mod < leg.fromDepth - 1e-9 &&
                bailoutPlan.gases[i].maxPpO2Mod > leg.toDepth + 1e-9)
              bailoutPlan.gases[i].maxPpO2Mod,
        leg.toDepth,
      ]..sort((a, b) => b.compareTo(a));
      final unique = <double>[];
      for (final boundary in boundaries) {
        if (unique.isEmpty || (unique.last - boundary).abs() > 1e-9) {
          unique.add(boundary);
        }
      }
      final spans = <AscentLeg>[];
      var elapsed = 0;
      for (var i = 1; i < unique.length; i++) {
        final spanTo = unique[i];
        final spanEnd = i == unique.length - 1
            ? leg.seconds
            : (leg.seconds *
                      (leg.fromDepth - spanTo) /
                      (leg.fromDepth - leg.toDepth))
                  .round();
        spans.add((
          fromDepth: unique[i - 1],
          toDepth: spanTo,
          seconds: spanEnd - elapsed,
        ));
        elapsed = spanEnd;
      }
      return spans;
    }

    // Split at every gas-switch depth crossed, same as PlanEngine's own travel
    // legs (#3225): a carried gas whose MOD falls strictly between a leg's
    // ends would otherwise never appear, its whole usable window sitting
    // inside a leg charged entirely to the gas valid at the deepest point.
    // Each stretch is charged at its own average depth, same as bailoutAscentLiters:
    // charging it at a stop's shallower depth alone undercounted every
    // between-stops leg, so the per-tank total fell short of the worst case's
    // own litersRequired on every plan with more than one stop. A leg into a
    // later stop prints no rows of its own: its time folds into the stop's
    // line (#3138), though it is still breathed on the gas it left.
    void addTravelLeg(
      double from,
      double to,
      int seconds,
      int startRuntime, {
      required bool printed,
    }) {
      var legStartRuntime = startRuntime;
      for (final gasSpan in splitAscentLeg(
        bailoutPlan,
        fromDepth: from,
        toDepth: to,
        seconds: seconds,
      )) {
        for (final span in splitAtCylinderEligibility(gasSpan)) {
          final gas = bailoutPlan.gasForDepth(span.fromDepth);
          if (printed) {
            add(
              kind: PlanScheduleRowKind.ascent,
              depth: span.toDepth,
              duration: span.seconds,
              runtime: legStartRuntime + span.seconds,
              fO2: gas.fO2,
              fHe: gas.fHe,
              physicsDepth: span.fromDepth,
              endPhysicsDepth: span.toDepth == 0 ? 0 : null,
            );
          }
          charge(
            tankForGas(gas.fO2, gas.fHe, span.fromDepth),
            (legStartRuntime - point.runtimeSeconds).toDouble(),
            span.seconds.toDouble(),
            span.fromDepth,
            span.toDepth,
          );
          legStartRuntime += span.seconds;
        }
      }
    }

    var depth = point.depthMeters;
    // Absolute dive time, continuing from the authored legs printed before
    // this (_legRowsUpTo) rather than restarting at 0, so RT reads
    // continuously across the whole table.
    var end = point.runtimeSeconds;
    // The problem-solving hold at the failure depth, before the ascent
    // (issue #5628): a level line on the gas it is breathed on.
    if (point.holdSeconds > 0) {
      final holdGas = point.holdGasOn(bailoutPlan);
      end += point.holdSeconds;
      add(
        kind: PlanScheduleRowKind.level,
        depth: depth,
        duration: point.holdSeconds,
        runtime: end,
        fO2: holdGas.fO2,
        fHe: holdGas.fHe,
      );
      charge(
        tankForGas(holdGas.fO2, holdGas.fHe, depth),
        0,
        point.holdSeconds.toDouble(),
        depth,
        depth,
      );
    }
    var phase = AscentPhase.toFirstStop;
    final stops = point.schedule.stops;
    for (var i = 0; i < stops.length; i++) {
      final stop = stops[i];
      final travelSeconds = policy.ascentSeconds(
        fromDepth: depth,
        toDepth: stop.depthMeters,
        phase: phase,
      );
      // This iteration's own absolute start, captured before `end` moves
      // past it below -- the base every charge() call in this iteration
      // measures its own secondsSinceBailoutStart from (issue #3743).
      final iterStartRuntime = end;
      if (travelSeconds > 0) {
        addTravelLeg(
          depth,
          stop.depthMeters,
          travelSeconds,
          iterStartRuntime,
          printed: i == 0,
        );
      }
      end += travelSeconds + stop.durationSeconds;
      final stopGas = bailoutPlan.gasForDepth(stop.depthMeters);
      final stopTankId = tankForGas(stopGas.fO2, stopGas.fHe, stop.depthMeters);
      final breakTankId = airBreakTankIdFor(
        stop,
        plan: bailoutPlan,
        stopTankId: stopTankId,
        tankForGas: (fO2, fHe) => tankForGas(fO2, fHe, stop.depthMeters),
      );
      add(
        kind: PlanScheduleRowKind.stop,
        depth: stop.depthMeters,
        duration: i == 0
            ? stop.durationSeconds
            : stop.durationSeconds + travelSeconds,
        runtime: end,
        fO2: stopGas.fO2,
        fHe: stopGas.fHe,
        airBreakSeconds: stop.airBreakSeconds,
        airBreakTankId: breakTankId,
      );
      // Run by run, in the scheduler's own order, because the hypercapnia
      // phase can end part way through a stop and the rate changes there.
      var runStart = (iterStartRuntime + travelSeconds - point.runtimeSeconds)
          .toDouble();
      final airBreaks = policy.airBreaks;
      final runs = breakTankId != null && airBreaks != null
          ? airBreakRuns(stop.durationSeconds, airBreaks)
          : [(onBreak: false, seconds: stop.durationSeconds)];
      for (final run in runs) {
        charge(
          run.onBreak ? breakTankId : stopTankId,
          runStart,
          run.seconds.toDouble(),
          stop.depthMeters,
          stop.depthMeters,
        );
        runStart += run.seconds;
      }
      depth = stop.depthMeters;
      phase = phase.afterStop(gasSwitchOnly: stop.isGasSwitchOnly);
    }
    if (depth > 0) {
      final travelSeconds = policy.ascentSeconds(
        fromDepth: depth,
        toDepth: 0,
        phase: AscentPhase.surfacingAfter(phase),
      );
      addTravelLeg(depth, 0, travelSeconds, end, printed: true);
    }
    return (rows: rows, litersByTank: litersByTank, draws: draws);
  }
}
