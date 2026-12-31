import 'dart:math' as math;

import 'package:submersion/core/constants/gas_consumption_display.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/deco_zone_entry.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/role_consumption.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';
import 'package:submersion/features/planner/data/services/plan_engine_settings.dart';
import 'package:submersion/features/planner/domain/entities/contingency_selection.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/bailout_solver.dart';
import 'package:submersion/features/planner/domain/services/contingency_service.dart';
import 'package:submersion/features/planner/domain/services/diluent_switch_time.dart';
import 'package:submersion/features/planner/domain/services/dive_plan_state_mapper.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_plan_segments.dart';
import 'package:submersion/features/planner/domain/services/plan_best_mix.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/domain/services/plan_gas_switches.dart';
import 'package:submersion/features/planner/domain/services/plan_state_outcome.dart';
import 'package:submersion/features/planner/domain/services/schedule_lines.dart';
import 'package:submersion/features/planner/domain/services/schedule_minutes.dart';
import 'package:submersion/features/planner/domain/services/segment_chain.dart';
import 'package:submersion/features/planner/domain/services/segment_rate_split.dart';
import 'package:submersion/features/planner/domain/services/tank_role_resolver.dart';
import 'package:submersion/features/planner/presentation/providers/plan_results_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_rmv_bands.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// PlanEngine thresholds sourced from the diver's deco settings.
/// Selected by value, so a change to a setting the planner does not read
/// leaves its dependents alone.
final planEngineConfigProvider = Provider<PlanEngineConfig>((ref) {
  return ref.watch(settingsProvider.select(planEngineConfigFromSettings));
});

/// [planEngineConfigProvider] resolved against the plan being edited: each
/// Setup field's own value where the plan sets one, else the diver's
/// Settings default (issue #3552). The one place a widget reads a resolved
/// Setup value for display, so a label always shows what the engine used.
final resolvedPlanEngineConfigProvider = Provider<PlanEngineConfig>((ref) {
  return ref
      .watch(planEngineConfigProvider)
      .resolvedFor(divePlanFromState(ref.watch(divePlanNotifierProvider)));
});

/// The best bottom mix for the plan's deepest point, judged against the
/// plan's Gas options (best-mix END, O2 narcotic, bottom ppO2) over the
/// diver's Settings. The tank dialog offers it as a one-tap fill, which is
/// the only place the best-mix END takes effect (issue #3093).
///
/// A CCR plan also carries the best diluent, gated on the diver's diluent
/// MOD ppO2 instead of the bottom ceiling: the same split the PlanEngine
/// makes when it checks a CCR diluent against that limit. Other modes leave
/// [diluent] null.
///
/// Null while the plan has no depth to suggest a mix for. Auto-dispose: it
/// is only read when the dialog opens, so nothing should keep it recomputing
/// on every later plan edit.
final planBestMixProvider =
    Provider.autoDispose<
      ({double depthMeters, GasMix bottom, GasMix? diluent})?
    >((ref) {
      final state = ref.watch(divePlanNotifierProvider);
      final depth = state.maxDepth;
      if (depth <= 0) return null;
      final plan = divePlanFromState(state);
      final config = ref.watch(planEngineConfigProvider);
      GasMix mixFor({bool forDiluent = false}) => suggestBestMixForPlan(
        plan,
        config,
        depthMeters: depth,
        forDiluent: forDiluent,
      ).recommended.mix;
      return (
        depthMeters: depth,
        bottom: mixFor(),
        diluent: state.mode == domain.PlanMode.ccr
            ? mixFor(forDiluent: true)
            : null,
      );
    });

/// The canvas's single source of computed truth: the current editing state
/// run through the PlanEngine on every change (live recalc, no button).
final planOutcomeProvider = Provider<PlanOutcome>((ref) {
  final state = ref.watch(divePlanNotifierProvider);
  return computeOutcomeForState(
    state,
    config: ref.watch(planEngineConfigProvider),
  );
});

/// The current diver's logged average bottom gas RMV in L/min ("from your
/// log"): the bottom gas line of the consumption by cylinder role card, each
/// dive's rate over the time that gas was breathed (issue #771), averaged
/// over dives. Back gas, twin set and sidemount count as one (issue #3374).
/// Null when no logged dive has a bottom gas rate; a stage or deco rate is
/// not a bottom-gas rate.
final loggedAverageSacProvider = FutureProvider<double?>((ref) async {
  final repository = ref.watch(insightsRepositoryProvider);
  final diverId = ref.watch(currentDiverIdProvider);
  // Not autoDispose, so without this the logged SAC was computed once and
  // cached for the whole process lifetime (issue #974).
  ref.invalidateSelfWhen(repository.watchInsightsChanges());
  final trend = await repository.getRoleConsumptionPerDive(diverId: diverId);
  return trend.average(GasConsumptionLane.rmv, ConsumptionRoleGroup.bottomGas);
});

/// Scrub cursor position along the plan, in seconds (null = not scrubbing).
final scrubTimeProvider = StateProvider<double?>((_) => null);

/// One vertex of a canvas polyline (raw metric values; widgets convert).
class CanvasPoint {
  final double timeSeconds;
  final double depth;

  const CanvasPoint(this.timeSeconds, this.depth);
}

/// A labeled marker on the canvas (gas switch, stop annotation).
class CanvasMarker {
  final double timeSeconds;
  final double depth;
  final String label;
  final int durationSeconds;

  /// A stop held only for the gas switch made there (see
  /// [PlanStop.isGasSwitchOnly]), so stop tags compare it with the other
  /// plan's switch stop and not with a deco stop at the same depth.
  final bool isGasSwitchOnly;

  /// A stop's whole minutes as the runtime table prints its line (#5038).
  /// The stop tags print this, so a stop held for any time must carry it: the
  /// table prints such a line as at least one minute.
  final int minutes;

  /// The gas a gas-switch flag names, so the chart can name it in the app
  /// language (issue #5744); [label] is its English name. Null on stops.
  final GasMix? gas;

  /// The setpoint a setpoint-change flag names (#6017); null on every other
  /// marker.
  final double? setpointBar;

  const CanvasMarker(
    this.timeSeconds,
    this.depth,
    this.label, {
    this.durationSeconds = 0,
    this.isGasSwitchOnly = false,
    this.minutes = 0,
    this.gas,
    this.setpointBar,
  }) : assert(
         durationSeconds == 0 || minutes > 0,
         'A stop held for any time needs the minutes its table line prints',
       );
}

/// A flag where the plan switches to [change]'s gas.
CanvasMarker _gasSwitchMarker(PlanBreathingStretch change) {
  final gas = GasMix(o2: change.fO2 * 100.0, he: change.fHe * 100.0);
  return CanvasMarker(
    change.startSeconds.toDouble(),
    change.startDepthMeters,
    gas.name,
    gas: gas,
  );
}

/// Everything the chart draws, precomputed from state + outcome.
class PlanCanvasSeries {
  final List<CanvasPoint> profile;
  final List<CanvasPoint> ceiling;

  /// The deco zone, clamped at the surface (issue #5275). Empty without deco.
  final List<CanvasPoint> decoZone;

  /// Where the ascent enters the deco zone.
  final CanvasPoint? decoZoneEntry;
  final List<CanvasMarker> gasSwitches;

  /// Where the CCR loop changes setpoint (#6017), flagged like [gasSwitches].
  /// Empty off the loop and on the bailout picture.
  final List<CanvasMarker> setpointChanges;
  final List<CanvasMarker> stopLabels;
  final double maxTimeSeconds;
  final double maxDepth;

  /// The bailout's breathing-rate phases along the time axis (issue #5646).
  /// Empty on every series but the bailout's.
  final List<CanvasRmvBand> rmvBands;

  const PlanCanvasSeries({
    required this.profile,
    required this.ceiling,
    this.decoZone = const [],
    this.decoZoneEntry,
    required this.gasSwitches,
    this.setpointChanges = const [],
    required this.stopLabels,
    required this.maxTimeSeconds,
    required this.maxDepth,
    this.rmvBands = const [],
  });

  bool get isEmpty => profile.length < 2;

  /// Depth on the profile at [timeSeconds], linearly interpolated.
  double depthAt(double timeSeconds) {
    if (profile.isEmpty) return 0;
    if (timeSeconds <= profile.first.timeSeconds) return profile.first.depth;
    for (var i = 1; i < profile.length; i++) {
      final a = profile[i - 1];
      final b = profile[i];
      if (timeSeconds <= b.timeSeconds) {
        final span = b.timeSeconds - a.timeSeconds;
        if (span <= 0) return b.depth;
        final t = (timeSeconds - a.timeSeconds) / span;
        return a.depth + (b.depth - a.depth) * t;
      }
    }
    return profile.last.depth;
  }
}

List<CanvasPoint> _decoZonePoints(List<DecoZoneSample> trace) => [
  for (final sample in trace)
    CanvasPoint(sample.seconds.toDouble(), math.max(0, sample.zoneMeters)),
];

CanvasPoint? _decoZoneEntryPoint(DecoZoneEntry? entry) =>
    entry == null ? null : CanvasPoint(entry.seconds, entry.depthMeters);

enum ChartDisplayMode { ccr, bailout }

/// Which picture the chart draws: the live CCR plan, or -- toggled by the
/// chart's Bailout chip -- the worst-case bailout picture (CCR up to
/// the worst-case instant, then the OC ascent it was sized from).
///
/// The selection belongs to the plan it was made on: watching the plan's id
/// and mode rebuilds this provider, back to [ChartDisplayMode.ccr], whenever
/// either changes. That holds with no chart mounted too, so a diver who
/// leaves the canvas, opens another CCR plan with bailout and comes back
/// never lands on a Bailout view they did not choose for it. Ordinary edits
/// to the same plan keep the selection.
final chartDisplayModeProvider = StateProvider<ChartDisplayMode>((ref) {
  ref.watch(divePlanNotifierProvider.select((s) => (s.id, s.mode)));
  return ChartDisplayMode.ccr;
});

/// Chart series for the live plan whatever the chart is showing: user
/// segments plus the computed ascent tail (travel legs + stops), ceiling
/// approximation, and markers. Converting to a dive logs this, because the
/// dive is the plan, never the bailout picture beside it.
final planLiveCanvasSeriesProvider = Provider<PlanCanvasSeries>((ref) {
  final state = ref.watch(divePlanNotifierProvider);
  final outcome = ref.watch(planOutcomeProvider);
  return buildCanvasSeries(
    plan: divePlanFromState(state),
    outcome: outcome,
    config: ref.watch(planEngineConfigProvider),
  );
});

/// [stop]'s printed minutes from [tableMinutes], else its own time to the
/// nearest minute, at least one.
int _stopMinutes(Map<int, int> tableMinutes, PlanStop stop) =>
    tableMinutes[stop.arrivalRuntimeSeconds + stop.durationSeconds] ??
    math.max(1, ScheduleLine.minutesOf(stop.durationSeconds));

/// The worst-case bailout picture as chart series: CCR up to the worst-case
/// instant ([BailoutOutcome.ccrRows]), then the OC ascent it was sized from
/// ([BailoutOutcome.worstCase].schedule.stops) -- built from the same two
/// unfolded sources [BailoutOutcome.ceilingTrace] continues from, not from
/// [BailoutOutcome.worstCaseRows]: a stop after the first folds its own
/// travel time into one table line (#3138's printing convention for the
/// text table), which has no separate arrival point to draw and would
/// render as a smooth diagonal between stops instead of the flat-hold-
/// then-climb steps the CCR profile itself shows for every stop.
PlanCanvasSeries buildBailoutCanvasSeries(BailoutOutcome bailout) {
  final profile = <CanvasPoint>[const CanvasPoint(0, 0)];
  final stopLabels = <CanvasMarker>[];
  var maxDepth = 0.0;
  // Each stretch of the picture on one gas, from where it starts, for the
  // switch markers (issue #4078).
  final stretches = <PlanBreathingStretch>[];
  PlanBreathingStretch stretchOf(PlanScheduleRow row, double startDepth) => (
    startSeconds: row.startRuntimeSeconds,
    startDepthMeters: startDepth,
    tankId: row.tankId,
    fO2: row.gasFO2,
    fHe: row.gasFHe,
  );

  final ccrRows = bailout.ccrRows;
  var legStartDepth = 0.0;
  for (final row in ccrRows) {
    profile.add(CanvasPoint(row.runtimeSeconds.toDouble(), row.depthMeters));
    if (row.depthMeters > maxDepth) maxDepth = row.depthMeters;
    // From the row's own START (time and depth): depthMeters is its END
    // depth, which for a depth-changing leg (a descent or ascent, not a flat
    // hold) is not where the leg, and so the switch into its gas, begins.
    // Marking it there would land the flag off the drawn line entirely.
    stretches.add(stretchOf(row, legStartDepth));
    legStartDepth = row.depthMeters;
  }

  // The OC ascent's travel, to each stop and the surface, carries a bailout
  // gas picked up between them, where it is crossed. The table folds the
  // travel between stops into the stop (#3138), so it is not read from there.
  stretches.addAll(bailout.ocTravel);

  // The problem-solving hold at the failure depth (#5628): flat until the
  // ascent starts, not a diagonal from the failure to the first stop.
  final worst = bailout.worstCase;
  if (worst.holdSeconds > 0) {
    profile.add(
      CanvasPoint(
        worst.ascentStartRuntimeSeconds.toDouble(),
        worst.depthMeters,
      ),
    );
  }

  final tableMinutes = scheduleMinutes(
    bailout.worstCaseRows,
    ascentStartSeconds: bailout.worstCase.runtimeSeconds,
  ).stopMinutes;
  for (final stop in bailout.ocStops) {
    profile.add(
      CanvasPoint(stop.arrivalRuntimeSeconds.toDouble(), stop.depthMeters),
    );
    profile.add(
      CanvasPoint(
        (stop.arrivalRuntimeSeconds + stop.durationSeconds).toDouble(),
        stop.depthMeters,
      ),
    );
    if (stop.depthMeters > maxDepth) maxDepth = stop.depthMeters;
    stopLabels.add(
      CanvasMarker(
        stop.arrivalRuntimeSeconds.toDouble(),
        stop.depthMeters,
        '',
        durationSeconds: stop.durationSeconds,
        isGasSwitchOnly: stop.isGasSwitchOnly,
        minutes: _stopMinutes(tableMinutes, stop),
      ),
    );
    stretches.add((
      startSeconds: stop.arrivalRuntimeSeconds,
      startDepthMeters: stop.depthMeters,
      tankId: stop.tankId,
      fO2: stop.gasFO2,
      fHe: stop.gasFHe,
    ));
  }

  // In dive order, the deeper first where two start together. The first
  // stretch's gas is the one the dive starts on, not a switch into it.
  stretches.sort(
    (a, b) => a.startSeconds != b.startSeconds
        ? a.startSeconds.compareTo(b.startSeconds)
        : b.startDepthMeters.compareTo(a.startDepthMeters),
  );
  final gasSwitches = <CanvasMarker>[
    for (final change in planGasChanges(stretches)) _gasSwitchMarker(change),
  ];
  if (profile.isNotEmpty && profile.last.depth > 0) {
    // ttsSeconds is relative to the worst-case instant, not an absolute
    // runtime -- it is [BailoutPoint.ttsSeconds]'s own definition, the
    // time to surface FROM that point, so it has to be added onto where
    // that point already sits on the timeline.
    profile.add(
      CanvasPoint((worst.runtimeSeconds + worst.ttsSeconds).toDouble(), 0),
    );
  }

  return PlanCanvasSeries(
    profile: profile,
    ceiling: [
      for (final point in bailout.ceilingTrace)
        CanvasPoint(point.$1.toDouble(), point.$2),
    ],
    decoZone: _decoZonePoints(bailout.decoZoneTrace),
    decoZoneEntry: _decoZoneEntryPoint(bailout.decoZoneEntry),
    gasSwitches: gasSwitches,
    stopLabels: stopLabels,
    maxTimeSeconds: profile.isEmpty ? 0.0 : profile.last.timeSeconds,
    maxDepth: maxDepth,
    rmvBands: bailoutRmvBands(worst),
  );
}

/// Builds the chart series for any (plan, outcome) pair — the live plan or a
/// contingency variant (ghost overlay). [outcome] is [plan]'s own computed
/// schedule -- the same instance a caller like [PlanEngine.compute] already
/// has at hand -- recomputing it here would be redundant.
PlanCanvasSeries buildCanvasSeries({
  required domain.DivePlan plan,
  required PlanOutcome outcome,
  required PlanEngineConfig config,
}) {
  // Cylinder roles feed [withDiluentSwitchTime]'s diluent-switch detection,
  // same as PlanEngine.compute and BailoutSolver.solve; a caller passing a
  // plan with raw, unresolved roles must not read a different authored
  // profile here than the engine computed [outcome] from.
  final resolvedPlan = const TankRoleResolver().apply(plan);
  // Resolved against this plan (issue #3552), the same as PlanEngine.compute
  // and BailoutSolver.solve, so an unset Deco/Rates field expands the same
  // segments here as it did for [outcome].
  final resolvedConfig = config.resolvedFor(resolvedPlan);
  // An overhead plan's returns and exit as the engine flew them (issue
  // #5534): at its rates, which the diver's settings can set, and with the
  // exit's final climb followed up to the floor it used. The plan's own
  // generated segments are a cache at the plan's rates that ends at the
  // foot of that climb.
  final flownPlan = withOverheadSegments(
    resolvedPlan,
    descentRate: resolvedConfig.descentRate,
    ascentRate: resolvedConfig.ascentRate,
    climbFloorMeters: outcome.overhead?.climbFloorMeters ?? double.infinity,
  );
  final sorted = withDiluentSwitchTime(
    expandRateSplitSegments(
      List<PlanSegment>.from(flownPlan.segments)
        ..sort((a, b) => a.order.compareTo(b.order)),
      resolvedPlan,
      descentRate: resolvedConfig.descentRate,
      ascentRate: resolvedConfig.ascentRate,
    ),
    resolvedPlan,
    gasSwitchStopSeconds: resolvedConfig.gasSwitchStopSeconds,
  );

  final profile = <CanvasPoint>[];
  var t = 0.0;
  // Legs are contiguous by construction now, so the old guard against a
  // depth discontinuity (which used to emit an extra point for a jump the
  // engine integrated as an instant depth change) has nothing to catch: only
  // the very first leg needs its start boundary.
  for (final leg in const SegmentChain().resolve(sorted)) {
    if (profile.isEmpty) profile.add(CanvasPoint(t, leg.startDepth));
    t += leg.durationSeconds;
    profile.add(CanvasPoint(t, leg.endDepth));
  }

  // Computed ascent tail: travel to each stop, hold, then surface.
  final stopLabels = <CanvasMarker>[];
  final tableMinutes = scheduleMinutes(
    outcome.schedule,
    ascentStartSeconds: outcome.runtimeSeconds - outcome.ttsAtBottom,
  ).stopMinutes;
  for (final stop in outcome.stops) {
    profile.add(
      CanvasPoint(stop.arrivalRuntimeSeconds.toDouble(), stop.depthMeters),
    );
    profile.add(
      CanvasPoint(
        (stop.arrivalRuntimeSeconds + stop.durationSeconds).toDouble(),
        stop.depthMeters,
      ),
    );
    stopLabels.add(
      CanvasMarker(
        stop.arrivalRuntimeSeconds.toDouble(),
        stop.depthMeters,
        '',
        durationSeconds: stop.durationSeconds,
        isGasSwitchOnly: stop.isGasSwitchOnly,
        minutes: _stopMinutes(tableMinutes, stop),
      ),
    );
  }
  if (profile.isNotEmpty && profile.last.depth > 0) {
    profile.add(CanvasPoint(outcome.runtimeSeconds.toDouble(), 0));
  }

  // Every switch the table lists, where it happens (issue #4078): in the
  // authored legs, on the leg up to the first stop, partway up travel folded
  // into a stop, and at a stop. Read from the schedule the log's switches
  // are written from, rather than from the stops, which miss a gas breathed
  // only on the way between them.
  //
  // A loop's computed ascent reads its supply gas on every line, never the
  // fraction drifting with depth that the deco engine keeps (#3131), so it
  // shows no switch the diver does not make.
  final gasSwitches = <CanvasMarker>[
    for (final change in planGasChanges(
      planBreathingStretches(outcome.schedule, planTanks: resolvedPlan.tanks),
    ))
      _gasSwitchMarker(change),
  ];

  // The finely-sampled ceiling curve (see PlanEngine._ceilingTrace): a
  // continuous rise as tissues load and fall as each stop clears, rather
  // than a staircase pinned to the stops' own depths.
  final ceiling = <CanvasPoint>[
    for (final point in outcome.ceilingTrace)
      CanvasPoint(point.$1.toDouble(), point.$2),
  ];

  return PlanCanvasSeries(
    profile: profile,
    ceiling: ceiling,
    decoZone: _decoZonePoints(outcome.decoZoneTrace),
    decoZoneEntry: _decoZoneEntryPoint(outcome.decoZoneEntry),
    gasSwitches: gasSwitches,
    setpointChanges: [
      for (final change in outcome.setpointChanges)
        CanvasMarker(
          change.seconds,
          change.depthMeters,
          'SP ${change.setpointBar}',
          setpointBar: change.setpointBar,
        ),
    ],
    stopLabels: stopLabels,
    maxTimeSeconds: outcome.runtimeSeconds.toDouble(),
    maxDepth: outcome.maxDepth,
  );
}

/// Whether the results sheet's contingency section is expanded. The full
/// deviation + lost-gas tables (3 engine runs + one per deco/stage tank) are
/// only computed while this is true, so a collapsed sheet costs nothing.
final contingenciesExpandedProvider = StateProvider<bool>((_) => false);

/// Which per-contingency mini tables (keyed by deviation key or tank id) are
/// collapsed within the Contingencies section; everything starts expanded.
final collapsedContingencyKeysProvider = StateProvider<Set<String>>(
  (_) => const {},
);

/// Whether the current plan has a bottom a time delta can lengthen. When it
/// has none, the '+time' and '+depth +time' contingencies are not offered
/// (see [ContingencyService.canLengthen]).
final planCanLengthenProvider = Provider<bool>((ref) {
  final config = ref.watch(planEngineConfigProvider);
  final plan = divePlanFromState(ref.watch(divePlanNotifierProvider));
  return ContingencyService(config: config).canLengthen(plan);
});

/// Which contingency toggles are on; see [selectedContingencyProvider].
final contingencySelectionProvider =
    NotifierProvider<ContingencySelectionNotifier, ContingencySelection>(
      ContingencySelectionNotifier.new,
    );

/// Holds [contingencySelectionProvider]'s toggles.
class ContingencySelectionNotifier extends Notifier<ContingencySelection> {
  (String, domain.PlanMode, int)? _planKey;

  @override
  ContingencySelection build() {
    // Rebuilt rather than written from a listener, so it is safe when the
    // first read comes from a widget mid-build. Another plan, a reopened one
    // (same id, new load) or another mode starts clean; +time goes with the
    // bottom so it cannot return on its own once a bottom is added again
    // (#4849).
    final plan = ref.watch(divePlanNotifierProvider);
    final planKey = (
      plan.id,
      plan.mode,
      ref.read(divePlanNotifierProvider.notifier).loadCount,
    );
    final canLengthen = ref.watch(planCanLengthenProvider);
    final samePlan = _planKey == null || _planKey == planKey;
    _planKey = planKey;
    final previous = samePlan
        ? stateOrNull ?? ContingencySelection.none
        : ContingencySelection.none;
    return !canLengthen && previous.longer
        ? previous.copyWith(longer: false)
        : previous;
  }

  void toggleDeeper() => state = state.copyWith(deeper: !state.deeper);

  void toggleLonger() => state = state.copyWith(longer: !state.longer);

  /// Whether [tankId] can be toggled: always off again, and on only while
  /// a cylinder would still be left to breathe.
  bool canToggleLostGas(String tankId) {
    if (state.lostTankIds.contains(tankId)) return true;
    final losable = {for (final t in ref.read(planLosableTanksProvider)) t.id};
    if (!losable.contains(tankId)) return false;
    final lost = state.lostTankIds.where(losable.contains).length;
    return ref.read(divePlanNotifierProvider).tanks.length - lost > 1;
  }

  void toggleLostGas(String tankId) {
    if (!canToggleLostGas(tankId)) return;
    final ids = Set<String>.from(state.lostTankIds);
    if (!ids.add(tankId)) ids.remove(tankId);
    state = state.copyWith(lostTankIds: ids);
  }

  /// Sets +depth / +time to the slate deviation [key] ('deeper' | 'longer'
  /// | 'both'), or turns both off for null, leaving the lost gases as they
  /// are.
  void selectDeviation(String? key) => state = state.copyWith(
    deeper: key == 'deeper' || key == 'both',
    longer: key == 'longer' || key == 'both',
  );

  void clear() => state = ContingencySelection.none;
}

/// The carried cylinders that can be toggled lost, in plan order: empty for
/// loop plans and plans without segments (see [ContingencyService.isLosable]).
final planLosableTanksProvider = Provider<List<DiveTank>>((ref) {
  final plan = divePlanFromState(ref.watch(divePlanNotifierProvider));
  if (plan.mode != domain.PlanMode.oc || plan.segments.isEmpty) {
    return const [];
  }
  final service = ContingencyService(
    config: ref.watch(planEngineConfigProvider),
  );
  return [
    for (final tank in const TankRoleResolver().apply(plan).tanks)
      if (service.isLosable(tank)) tank,
  ];
});

/// The toggled contingencies combined, the one source the ghost series and
/// the headline stats read. Null when nothing applicable is toggled (stale
/// ids included), so consumers gate on this, not on the raw selection.
final selectedContingencyProvider = Provider<CombinedContingencyOutcome?>((
  ref,
) {
  final selection = ref.watch(contingencySelectionProvider);
  if (selection.isEmpty || ref.watch(planBailoutViewProvider)) return null;

  final state = ref.watch(divePlanNotifierProvider);
  final config = ref.watch(planEngineConfigProvider);
  return ContingencyService(config: config).contingencyFor(
    divePlanFromState(state),
    deeper: selection.deeper,
    longer: selection.longer,
    lostTankIds: selection.lostTankIds,
    startState: startStateForPlan(state, config: config),
  );
});

/// Chart series for the selected contingency, drawn as a ghost overlay.
final contingencyGhostSeriesProvider = Provider<PlanCanvasSeries?>((ref) {
  // In Bailout view the preview is the deviated dive's bailout (#5020).
  if (ref.watch(planBailoutViewProvider)) {
    // Drawn over the plan's bailout only, never over the loop plan.
    final base = ref.watch(
      planChartBailoutProvider.select((c) => c.picture != null),
    );
    if (!base) return null;
    final picture = ref.watch(
      planChartBailoutPreviewProvider.select((c) => c.picture),
    );
    return picture == null ? null : buildBailoutCanvasSeries(picture);
  }
  final preview = ref.watch(selectedContingencyProvider);
  if (preview == null) return null;
  return buildCanvasSeries(
    plan: preview.plan,
    outcome: preview.outcome,
    config: ref.watch(planEngineConfigProvider),
  );
});

/// The outcome to display everywhere the headline stats (runtime, TTS/NDL,
/// deco time, CNS, issues) are shown: the selected contingency's outcome when
/// one is being previewed, else the live plan's outcome.
final activePlanOutcomeProvider = Provider<PlanOutcome>((ref) {
  // What the series raises about the dive (its interval, the tissues it
  // starts with) holds for a previewed contingency of it too.
  final seriesIssues = ref.watch(selectedSeriesIssuesProvider);
  final preview = ref.watch(selectedContingencyProvider)?.outcome;
  final outcome = preview ?? ref.watch<PlanOutcome>(planOutcomeProvider);
  // The worst-case bailout's own gas issues (#5425): computed apart from the
  // plan, so they join its list here, from the bailout of the dive on screen.
  // Only a current result: one for an earlier revision would list a warning
  // the plan as it stands may no longer have.
  final shownBailout = ref.watch(planShownBailoutProvider);
  final bailoutIssues = shownBailout.isMarked
      ? const <PlanIssue>[]
      : shownBailout.value?.issues ?? const <PlanIssue>[];
  return outcome.withIssues([...seriesIssues, ...bailoutIssues]);
});

/// The logged dive a "What if..." plan was converted from, plus its profile:
/// what the "vs. original dive" compare strip and chart overlay need. Null
/// when the plan has no `sourceDiveId` (an ordinary plan, not opened from a
/// dive) or the dive could not be loaded.
final sourceDiveForPlanProvider = FutureProvider<Dive?>((ref) async {
  final sourceDiveId = ref.watch(
    divePlanNotifierProvider.select((s) => s.sourceDiveId),
  );
  if (sourceDiveId == null) return null;
  return ref.watch(diveProvider(sourceDiveId).future);
});

/// Profile samples for [sourceDiveForPlanProvider]'s dive, for the chart
/// overlay. Empty when there is no source dive.
final sourceDiveProfileForPlanProvider = FutureProvider<List<DiveProfilePoint>>(
  (ref) async {
    final dive = await ref.watch(sourceDiveForPlanProvider.future);
    if (dive == null) return const [];
    return ref.watch(diveProfileProvider(dive.id).future);
  },
);

/// Whether the source dive's actual profile is drawn over the plan chart.
/// Only meaningful while the plan has a `sourceDiveId`.
final showSourceDiveOverlayProvider = StateProvider<bool>((ref) => true);

/// The source dive's logged profile as a chart series, for the dashed
/// "actual" overlay on the plan chart. Null when there is no source dive,
/// the profile has not loaded yet, or the diver hid the overlay.
final sourceDiveOverlaySeriesProvider = Provider<PlanCanvasSeries?>((ref) {
  if (!ref.watch(showSourceDiveOverlayProvider)) return null;
  final points = ref.watch(sourceDiveProfileForPlanProvider).valueOrNull;
  if (points == null || points.length < 2) return null;
  final sorted = [...points]
    ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
  var maxDepth = 0.0;
  for (final p in sorted) {
    if (p.depth > maxDepth) maxDepth = p.depth;
  }
  return PlanCanvasSeries(
    profile: [
      for (final p in sorted) CanvasPoint(p.timestamp.toDouble(), p.depth),
    ],
    ceiling: const [],
    gasSwitches: const [],
    stopLabels: const [],
    maxTimeSeconds: sorted.last.timestamp.toDouble(),
    maxDepth: maxDepth,
  );
});
